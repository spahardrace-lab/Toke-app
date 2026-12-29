const API = process.env.ARTEL_API_BASE || 'https://openrouter.ai/api/v1';
const HEADERS_BASE = {
  'HTTP-Referer': 'https://artel.local',
  'X-Title': 'Artel',
};

export class ModelError extends Error {
  constructor(message, { status = 0, code = '', retryable = false } = {}) {
    super(message);
    this.status = status;
    this.code = code;
    this.retryable = retryable;
  }
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function readError(res) {
  let text = '';
  try {
    text = await res.text();
  } catch {
    /* ignore */
  }
  let msg = text;
  let code = '';
  try {
    const j = JSON.parse(text);
    msg = j?.error?.message || j?.message || text;
    code = j?.error?.code || j?.error?.type || '';
  } catch {
    /* текст как есть */
  }
  const lower = String(msg).toLowerCase();
  const contextLength = /context length|context_length|too many tokens|maximum context/.test(lower);
  return { msg: String(msg).slice(0, 1200), code: contextLength ? 'context_length' : code };
}

/**
 * Один шаг модели с потоковой выдачей. Возвращает собранный ответ.
 * Ретраи — на 429/5xx/сеть; context_length отдаётся наверх, агент ужмёт историю.
 */
export async function streamChat({
  apiKey,
  model,
  messages,
  tools,
  signal,
  reasoning,
  temperature,
  onDelta,
  onReasoning,
  onNotice,
  onToolCallDelta,
  maxAttempts = 4,
}) {
  if (!apiKey) throw new ModelError('Не задан ключ OpenRouter. Вставьте его в настройках.', { code: 'no_key' });

  const body = { model, messages, stream: true, stream_options: { include_usage: true } };
  if (tools?.length) {
    body.tools = tools;
    body.tool_choice = 'auto';
  }
  if (typeof temperature === 'number') body.temperature = temperature;
  if (reasoning && reasoning !== 'auto' && reasoning !== 'off') body.reasoning = { effort: reasoning };

  let lastErr = null;
  for (let attempt = 1; attempt <= maxAttempts; attempt++) {
    try {
      return await once({ apiKey, body, signal, onDelta, onReasoning, onToolCallDelta });
    } catch (e) {
      lastErr = e;
      if (e?.name === 'AbortError') throw e;
      if (!e.retryable || attempt === maxAttempts) throw e;
      const wait = Math.min(20000, 1200 * 2 ** (attempt - 1)) + Math.random() * 400;
      onNotice?.(`Сбой модели (${e.status || 'сеть'}), повтор через ${(wait / 1000).toFixed(1)} с`);
      await sleep(wait);
    }
  }
  throw lastErr;
}

async function once({ apiKey, body, signal, onDelta, onReasoning, onToolCallDelta }) {
  let res;
  try {
    res = await fetch(`${API}/chat/completions`, {
      method: 'POST',
      headers: {
        ...HEADERS_BASE,
        Authorization: `Bearer ${apiKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(body),
      signal,
    });
  } catch (e) {
    if (e?.name === 'AbortError') throw e;
    throw new ModelError(`Сеть недоступна: ${e.message}`, { retryable: true });
  }

  if (!res.ok) {
    const { msg, code } = await readError(res);
    const retryable = res.status === 429 || res.status >= 500;
    throw new ModelError(`OpenRouter ${res.status}: ${msg}`, { status: res.status, code, retryable });
  }

  const reader = res.body.getReader();
  const decoder = new TextDecoder();
  let buf = '';
  let content = '';
  let reasoningText = '';
  let usage = null;
  let finishReason = null;
  const calls = [];

  const handleChunk = (json) => {
    if (json.usage) usage = json.usage;
    if (json.error) throw new ModelError(`OpenRouter: ${json.error.message || 'ошибка потока'}`, { retryable: true });
    const choice = json.choices?.[0];
    if (!choice) return;
    const d = choice.delta || {};
    if (d.content) {
      content += d.content;
      onDelta?.(d.content);
    }
    const rtext = d.reasoning ?? d.reasoning_content;
    if (rtext) {
      reasoningText += rtext;
      onReasoning?.(rtext);
    }
    if (Array.isArray(d.tool_calls)) {
      for (const tc of d.tool_calls) {
        const i = tc.index ?? 0;
        calls[i] ||= { id: '', type: 'function', function: { name: '', arguments: '' } };
        if (tc.id) calls[i].id = tc.id;
        if (tc.function?.name) calls[i].function.name += tc.function.name;
        if (tc.function?.arguments) calls[i].function.arguments += tc.function.arguments;
        onToolCallDelta?.(i, calls[i]);
      }
    }
    if (choice.finish_reason) finishReason = choice.finish_reason;
  };

  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      buf += decoder.decode(value, { stream: true });
      let nl;
      while ((nl = buf.indexOf('\n')) >= 0) {
        const line = buf.slice(0, nl).trim();
        buf = buf.slice(nl + 1);
        if (!line || line.startsWith(':') || !line.startsWith('data:')) continue;
        const payload = line.slice(5).trim();
        if (payload === '[DONE]') continue;
        try {
          handleChunk(JSON.parse(payload));
        } catch (e) {
          if (e instanceof ModelError) throw e;
          // Обрывок JSON в потоке — не повод падать.
        }
      }
    }
  } catch (e) {
    if (e?.name === 'AbortError') throw e;
    if (e instanceof ModelError) throw e;
    throw new ModelError(`Поток прервался: ${e.message}`, { retryable: true });
  }

  return {
    content,
    reasoning: reasoningText,
    toolCalls: calls.filter(Boolean),
    usage: usage || {},
    finishReason,
  };
}

// ── каталог моделей ──────────────────────────────────────────────────────────

let modelsCache = { at: 0, list: [] };

export async function listModels(apiKey, { force = false } = {}) {
  if (!force && Date.now() - modelsCache.at < 10 * 60 * 1000 && modelsCache.list.length) return modelsCache.list;
  const res = await fetch(`${API}/models`, { headers: { ...HEADERS_BASE, ...(apiKey ? { Authorization: `Bearer ${apiKey}` } : {}) } });
  if (!res.ok) throw new ModelError(`Не удалось получить список моделей: ${res.status}`);
  const json = await res.json();
  const list = (json.data || [])
    .map((m) => ({
      id: m.id,
      name: m.name,
      context: m.context_length || 0,
      prompt: Number(m.pricing?.prompt || 0),
      completion: Number(m.pricing?.completion || 0),
      tools: Array.isArray(m.supported_parameters) ? m.supported_parameters.includes('tools') : false,
      priceIn: Number(m.pricing?.prompt || 0),
      priceOut: Number(m.pricing?.completion || 0),
    }))
    .filter((m) => m.tools)
    .sort((a, b) => a.id.localeCompare(b.id));
  modelsCache = { at: Date.now(), list };
  return list;
}

export function cachedModels() {
  return modelsCache.list;
}

const priceCache = new Map();

export function rememberPrice(model) {
  if (model?.id) priceCache.set(model.id, model);
  if (Array.isArray(model)) model.forEach((m) => m?.id && priceCache.set(m.id, m));
}

/** Стоимость в долларах: сначала из usage.cost (OpenRouter умеет), иначе по прайсу модели. */
export function modelMeta(id) {
  return priceCache.get(id) || null;
}

export function computeCost(modelId, usage) {
  if (!usage) return 0;
  if (typeof usage.cost === 'number') return usage.cost;
  const p = priceCache.get(modelId);
  if (!p) return 0;
  return (usage.prompt_tokens || 0) * p.priceIn + (usage.completion_tokens || 0) * p.priceOut;
}
