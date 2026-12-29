import * as db from './db.js';
import { config } from './config.js';
import { streamChat, computeCost, modelMeta, ModelError } from './openrouter.js';
import { mockChat } from './mock.js';
import { toolDefs, runTool, workspaceBrief, projectRules, ToolError, clip } from './tools.js';
import { systemPrompt, initialUserMessage, compactionPrompt, continuationNote } from './prompt.js';

const LIMIT_TEXT = {
  steps: 'Достигнут лимит шагов. Работа сохранена — можно продолжить с увеличенным лимитом.',
  cost: 'Достигнут лимит стоимости. Работа сохранена — можно продолжить с увеличенным лимитом.',
  time: 'Вышло время, отведённое на задачу. Работа сохранена — можно продолжить.',
};

function len(m) {
  return String(m.content || '').length + JSON.stringify(m.tool_calls || '').length;
}

function apiMessages(task, messages, rules) {
  return [
    { role: 'system', content: systemPrompt(task, rules) },
    ...messages.map((m) => {
      const out = { role: m.role };
      if (m.role === 'assistant') {
        out.content = m.content && m.content.length ? m.content : null;
        if (m.tool_calls) out.tool_calls = m.tool_calls;
      } else {
        out.content = m.content ?? '';
      }
      if (m.tool_call_id) out.tool_call_id = m.tool_call_id;
      if (m.role === 'tool' && m.name) out.name = m.name;
      return out;
    }),
  ];
}

function needsApproval(name, args) {
  if (name === 'bash' || name === 'write_file' || name === 'edit_file') return true;
  if (name === 'git') {
    const sub = Array.isArray(args?.args) ? args.args[0] : '';
    return ['push', 'commit', 'reset', 'restore'].includes(sub);
  }
  return false;
}

export class Runner {
  constructor() {
    this.active = new Map();
    this.queue = [];
    this.subs = new Map();
    this.anySubs = new Set();
  }

  emit(taskId, type, data = {}, { persist = true } = {}) {
    const ev = persist ? db.addEvent(taskId, type, data) : { id: 0, ts: Date.now(), type, data, transient: true };
    for (const fn of this.subs.get(taskId) || []) {
      try {
        fn(ev);
      } catch {
        /* подписчик отвалился */
      }
    }
    for (const fn of this.anySubs) {
      try {
        fn({ taskId, type, data });
      } catch {
        /* ignore */
      }
    }
    return ev;
  }

  subscribe(taskId, fn) {
    if (!this.subs.has(taskId)) this.subs.set(taskId, new Set());
    this.subs.get(taskId).add(fn);
    return () => this.subs.get(taskId)?.delete(fn);
  }

  subscribeAny(fn) {
    this.anySubs.add(fn);
    return () => this.anySubs.delete(fn);
  }

  state() {
    return { active: [...this.active.keys()], queue: [...this.queue], maxParallel: config.maxParallel };
  }

  isActive(taskId) {
    return this.active.has(taskId);
  }

  enqueue(taskId, opts = {}) {
    if (this.active.has(taskId)) return;
    if (!this.queue.includes(taskId) && this.active.size >= config.maxParallel) {
      this.queue.push(taskId);
      db.setStatus(taskId, 'queued');
      this.emit(taskId, 'status', { status: 'queued' });
      this.emit(taskId, 'notice', { text: 'В очереди: свободных исполнителей нет, задача стартует сама.' });
      return;
    }
    if (this.queue.includes(taskId)) return;
    this.execute(taskId, opts).catch((e) => {
      console.error('execute failed', e);
    });
  }

  pump() {
    while (this.queue.length && this.active.size < config.maxParallel) {
      const id = this.queue.shift();
      this.execute(id, { note: 'resume' }).catch((e) => console.error('execute failed', e));
    }
  }

  async execute(taskId, { note } = {}) {
    const task = db.getTask(taskId);
    if (!task || this.active.has(taskId)) return;
    const ctl = { abort: new AbortController(), cancelled: false, approvals: new Map(), interject: [] };
    this.active.set(taskId, ctl);
    db.setStatus(taskId, 'running', {
      started_at: task.started_at || Date.now(),
      finished_at: null,
      error: null,
      stop_reason: null,
    });
    this.emit(taskId, 'status', { status: 'running', model: task.model });
    try {
      await this.loop(db.getTask(taskId), ctl, note);
    } catch (e) {
      if (e?.name === 'AbortError' || ctl.cancelled) {
        db.setStatus(taskId, 'cancelled', { finished_at: Date.now(), stop_reason: 'cancelled' });
        this.emit(taskId, 'status', { status: 'cancelled' });
      } else {
        const message = e?.message || String(e);
        db.setStatus(taskId, 'failed', {
          finished_at: Date.now(),
          error: message,
          stop_reason: 'error',
        });
        this.emit(taskId, 'error', { message, code: e?.code || '', status: e?.status || 0 });
        this.emit(taskId, 'status', { status: 'failed' });
      }
    } finally {
      this.active.delete(taskId);
      this.pump();
    }
  }

  pause(taskId, reason) {
    db.setStatus(taskId, 'paused', { stop_reason: reason });
    this.emit(taskId, 'status', { status: 'paused', reason });
    this.emit(taskId, 'notice', { text: LIMIT_TEXT[reason] || 'Работа приостановлена.' });
  }

  async loop(task, ctl, note) {
    const taskId = task.id;
    const messages = db.loadMessages(taskId);
    const rules = projectRules(task.workspace);
    task.rules = rules;
    if (!messages.length) {
      const brief = await workspaceBrief(task.workspace);
      const m = { role: 'user', content: initialUserMessage(task, brief) };
      db.addMessage(taskId, m);
      messages.push(m);
    } else if (note === 'resume') {
      const m = { role: 'user', content: continuationNote('resume') };
      db.addMessage(taskId, m);
      messages.push(m);
      this.emit(taskId, 'notice', { text: 'Продолжаю с сохранённого места.' });
    }

    if (task.plan) {
      try {
        this.emit(taskId, 'plan', { items: JSON.parse(task.plan) }, { persist: false });
      } catch {
        /* старый план битый — не важно */
      }
    }

    let steps = task.steps || 0;
    let cost = task.cost || 0;
    let tokensIn = task.tokens_in || 0;
    let tokensOut = task.tokens_out || 0;
    let emptyTurns = 0;
    const deadline = Date.now() + (task.max_minutes || 240) * 60000;

    for (;;) {
      if (ctl.cancelled) throw new DOMException('Aborted', 'AbortError');

      for (const text of ctl.interject.splice(0)) {
        const m = { role: 'user', content: text };
        db.addMessage(taskId, m);
        messages.push(m);
        this.emit(taskId, 'user', { text });
      }

      const fresh = db.getTask(taskId);
      if (steps >= fresh.max_steps) return this.pause(taskId, 'steps');
      if (fresh.max_cost > 0 && cost >= fresh.max_cost) return this.pause(taskId, 'cost');
      if (Date.now() > deadline) return this.pause(taskId, 'time');

      await this.maybeCompact(task, messages, ctl);

      this.emit(taskId, 'step', { steps, cost, tokensIn, tokensOut }, { persist: false });

      const res = await this.callModel(task, messages, ctl, {
        onDelta: (text) => this.emit(taskId, 'assistant_delta', { text }, { persist: false }),
        onReasoning: (text) => this.emit(taskId, 'reasoning_delta', { text }, { persist: false }),
      });

      const usage = res.usage || {};
      tokensIn += usage.prompt_tokens || 0;
      tokensOut += usage.completion_tokens || 0;
      const stepCost = computeCost(task.model, usage);
      cost += stepCost;
      db.updateTask(taskId, { tokens_in: tokensIn, tokens_out: tokensOut, cost });
      if (usage.total_tokens || stepCost) {
        this.emit(taskId, 'usage', {
          totalTokens: usage.total_tokens || 0,
          promptTokens: usage.prompt_tokens || 0,
          completionTokens: usage.completion_tokens || 0,
          cost: stepCost,
          totalCost: cost,
        });
      }

      const assistant = { role: 'assistant', content: res.content || '' };
      if (res.toolCalls.length) assistant.tool_calls = res.toolCalls;
      db.addMessage(taskId, assistant);
      messages.push(assistant);
      if (res.content && res.content.trim()) {
        this.emit(taskId, 'assistant', { text: res.content, reasoning: res.reasoning || '' });
      }

      if (!res.toolCalls.length) {
        emptyTurns++;
        if (emptyTurns > 3) {
          const summary = (res.content || '').trim();
          db.updateTask(taskId, {
            status: 'done',
            finished_at: Date.now(),
            summary,
            stop_reason: 'model_stop',
          });
          this.emit(taskId, 'finish', { summary: summary || 'Модель завершила работу без отчёта.', followups: [] });
          this.emit(taskId, 'status', { status: 'done' });
          return;
        }
        const nudge = { role: 'user', content: continuationNote('nudge') };
        db.addMessage(taskId, nudge);
        messages.push(nudge);
        this.emit(taskId, 'notice', { text: 'Модель остановилась без итога — прошу продолжить.' });
        continue;
      }
      emptyTurns = 0;

      for (const call of res.toolCalls) {
        const name = call.function?.name || '';
        let args = {};
        let badJson = false;
        try {
          args = JSON.parse(call.function?.arguments || '{}');
        } catch {
          badJson = true;
        }
        this.emit(taskId, 'tool_call', {
          id: call.id || name,
          name,
          args,
          raw: call.function?.arguments || '',
        });

        if (name === 'finish' && !badJson) {
          const summary = String(args.summary || 'Готово');
          const followups = Array.isArray(args.followups) ? args.followups : [];
          db.addMessage(taskId, {
            role: 'tool',
            tool_call_id: call.id,
            name,
            content: summary,
          });
          db.updateTask(taskId, {
            status: 'done',
            finished_at: Date.now(),
            summary,
            stop_reason: 'finish',
            steps: steps + 1,
          });
          this.emit(taskId, 'tool_result', { id: call.id || name, name, ok: true, output: summary });
          this.emit(taskId, 'finish', { summary, followups });
          this.emit(taskId, 'status', { status: 'done' });
          return;
        }

        let ok = true;
        let output = '';
        if (badJson) {
          ok = false;
          output = 'Ошибка: аргументы инструмента — невалидный JSON. Повтори вызов с корректным JSON.';
        } else if (task.autonomy === 'approve' && needsApproval(name, args)) {
          const allowed = await this.askApproval(taskId, ctl, { name, args });
          if (!allowed) {
            ok = false;
            output = 'Человек отклонил это действие. Найди другой путь или спроси, что делать.';
          }
        }

        if (ok) {
          try {
            output = await runTool(name, args, {
              workspace: task.workspace,
              signal: ctl.abort.signal,
              onPlan: (items) => {
                db.updateTask(taskId, { plan: JSON.stringify(items) });
                this.emit(taskId, 'plan', { items });
              },
            });
          } catch (e) {
            ok = false;
            output =
              e instanceof ToolError
                ? `Ошибка: ${e.message}`
                : `Сбой инструмента ${name}: ${e.message}`;
          }
        }

        const stored = clip(String(output ?? ''), 60000);
        this.emit(taskId, 'tool_result', { id: call.id || name, name, ok, output: clip(stored, 20000) });
        const toolMsg = { role: 'tool', tool_call_id: call.id || name, name, content: stored };
        db.addMessage(taskId, toolMsg);
        messages.push(toolMsg);
        steps++;
      }
      db.updateTask(taskId, { steps });
    }
  }

  async callModel(task, messages, ctl, hooks = {}, opts = {}) {
    const useMock = task.model === 'artel/mock';
    const apiKey = config.apiKey;
    if (!useMock && !apiKey) {
      throw new ModelError('Нет ключа OpenRouter. Откройте настройки и вставьте ключ.', { code: 'no_key' });
    }
    const payload = {
      apiKey,
      model: task.model,
      messages: apiMessages(task, messages, task.rules),
      tools: opts.noTools ? undefined : toolDefs,
      signal: ctl.abort.signal,
      reasoning: config.reasoning,
      onDelta: hooks.onDelta,
      onReasoning: hooks.onReasoning,
      onNotice: (text) => this.emit(task.id, 'notice', { text }),
    };
    const res = useMock
      ? await mockChat({
          messages: payload.messages,
          onDelta: hooks.onDelta,
          onReasoning: hooks.onReasoning,
          signal: ctl.abort.signal,
        })
      : await streamChat(payload);
    return res;
  }

  /** История не должна упираться в контекст: старое сжимаем в техническую сводку. */
  async maybeCompact(task, messages, ctl) {
    const chars = messages.reduce((s, m) => s + len(m), 0);
    const contextTokens = modelMeta(task.model)?.context || 128000;
    const limit = Math.min(1_200_000, Math.max(120_000, contextTokens * 4 * 0.55));
    if (chars < limit) return;

    let acc = 0;
    let k = messages.length;
    const keep = Math.floor(limit * 0.3);
    while (k > 0 && acc < keep) {
      k--;
      acc += len(messages[k]);
    }
    while (k < messages.length && messages[k].role === 'tool') k++;
    const head = messages.slice(0, k);
    const tail = messages.slice(k);
    if (head.length < 3) return;

    this.emit(task.id, 'notice', { text: `История выросла до ${Math.round(chars / 4000)} тыс. токенов — сжимаю её в сводку.` });
    const transcript = head
      .map((m) => {
        if (m.role === 'tool') return `[${m.name}] ${clip(m.content || '', 3000)}`;
        if (m.role === 'assistant') {
          const calls = (m.tool_calls || []).map((c) => `${c.function?.name}(${clip(c.function?.arguments || '', 400)})`).join('; ');
          return `АГЕНТ: ${clip(m.content || '', 3000)}${calls ? `\nВЫЗОВЫ: ${calls}` : ''}`;
        }
        return `ПОЛЬЗОВАТЕЛЬ: ${clip(m.content || '', 3000)}`;
      })
      .join('\n\n');

    const res = await this.callModel(
      task,
      [{ role: 'user', content: compactionPrompt(clip(transcript, 500000)) }],
      ctl,
      {},
      { noTools: true },
    );
    const summaryMsg = {
      role: 'user',
      content: `## Сводка предыдущей работы (история сжата, чтобы не упереться в контекст)\n${res.content || '(без сводки)'}`,
    };
    messages.length = 0;
    messages.push(summaryMsg, ...tail);
    db.replaceMessages(task.id, messages);
    const usage = res.usage || {};
    const fresh = db.getTask(task.id);
    db.updateTask(task.id, {
      tokens_in: (fresh.tokens_in || 0) + (usage.prompt_tokens || 0),
      tokens_out: (fresh.tokens_out || 0) + (usage.completion_tokens || 0),
      cost: (fresh.cost || 0) + computeCost(task.model, usage),
    });
    this.emit(task.id, 'notice', { text: 'История сжата, работа продолжается.' });
  }

  askApproval(taskId, ctl, payload) {
    const id = `a${Math.random().toString(36).slice(2, 8)}`;
    return new Promise((resolve) => {
      const done = (allow) => {
        clearTimeout(timer);
        ctl.approvals.delete(id);
        db.setStatus(taskId, 'running');
        this.emit(taskId, 'approval_result', { id, allow });
        resolve(allow);
      };
      const timer = setTimeout(() => done(false), 15 * 60 * 1000);
      ctl.approvals.set(id, done);
      db.setStatus(taskId, 'waiting');
      this.emit(taskId, 'approval_request', { id, ...payload });
    });
  }

  resolveApproval(taskId, id, allow) {
    const ctl = this.active.get(taskId);
    const fn = ctl?.approvals.get(id);
    if (!fn) return false;
    fn(Boolean(allow));
    return true;
  }

  stop(taskId) {
    const ctl = this.active.get(taskId);
    if (ctl) {
      ctl.cancelled = true;
      for (const fn of ctl.approvals.values()) fn(false);
      ctl.abort.abort();
      db.setStatus(taskId, 'cancelled', { finished_at: Date.now(), stop_reason: 'cancelled' });
      this.emit(taskId, 'status', { status: 'cancelled' });
      this.emit(taskId, 'notice', { text: 'Остановлено человеком.' });
      return true;
    }
    if (this.queue.includes(taskId)) {
      this.queue = this.queue.filter((id) => id !== taskId);
      db.setStatus(taskId, 'cancelled', { finished_at: Date.now(), stop_reason: 'cancelled' });
      this.emit(taskId, 'status', { status: 'cancelled' });
      return true;
    }
    return false;
  }

  say(taskId, text) {
    const task = db.getTask(taskId);
    if (!task) return { ok: false };
    const ctl = this.active.get(taskId);
    if (ctl) {
      ctl.interject.push(text);
      return { ok: true, queued: true };
    }
    db.addMessage(taskId, { role: 'user', content: text });
    this.emit(taskId, 'user', { text });
    // Задача не «закрыта навсегда»: новое сообщение продолжает ту же ветку работы.
    this.enqueue(taskId, { note: 'resume' });
    return { ok: true, queued: false };
  }

  resume(taskId, patch = {}) {
    const task = db.getTask(taskId);
    if (!task) return false;
    const next = {};
    if (patch.addSteps) next.max_steps = (task.max_steps || 300) + Number(patch.addSteps);
    if (patch.addCost) next.max_cost = Number(task.max_cost || 0) + Number(patch.addCost);
    if (patch.addMinutes) next.max_minutes = (task.max_minutes || 240) + Number(patch.addMinutes);
    if (patch.model) next.model = String(patch.model);
    if (Object.keys(next).length) db.updateTask(taskId, next);
    if (task.status === 'running' || task.status === 'waiting') return false;
    this.enqueue(taskId, { note: 'resume' });
    return true;
  }
}

export const runner = new Runner();
