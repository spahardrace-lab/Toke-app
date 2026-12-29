/* АРТЕЛЬ — клиент. Без сборки и зависимостей: один файл, живые события через SSE. */

const $ = (sel) => document.querySelector(sel);
const TOKEN = new URLSearchParams(location.search).get('token');
const tokenQS = () => (TOKEN ? `&token=${encodeURIComponent(TOKEN)}` : '');

const S = {
  cfg: null,
  tasks: [],
  currentId: null,
  es: null,
  seen: new Set(),
  streaming: null,
  reasoningEl: null,
  tools: new Map(),
  filter: 'all',
  plan: [],
};

const STATUS = {
  queued: 'в очереди',
  running: 'работает',
  waiting: 'ждёт решения',
  paused: 'упёрлась в лимит',
  interrupted: 'прервана перезапуском',
  done: 'готово',
  failed: 'ошибка',
  cancelled: 'остановлена',
};

// ── мелкие утилиты ──────────────────────────────────────────────────────────

async function api(path, opts = {}) {
  const res = await fetch(path, {
    ...opts,
    headers: { 'Content-Type': 'application/json', ...(TOKEN ? { Authorization: `Bearer ${TOKEN}` } : {}), ...(opts.headers || {}) },
  });
  const text = await res.text();
  let data = {};
  try {
    data = text ? JSON.parse(text) : {};
  } catch {
    data = { error: text.slice(0, 400) };
  }
  if (!res.ok) throw new Error(data.error || `Ошибка ${res.status}`);
  return data;
}

const esc = (s) =>
  String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);

function md(text) {
  const parts = String(text ?? '').split('```');
  return parts
    .map((p, i) => {
      if (i % 2) {
        const body = p.replace(/^[a-zA-Z0-9+#._-]*\n/, '');
        return `<pre class="code">${esc(body.replace(/\n$/, ''))}</pre>`;
      }
      let h = esc(p);
      h = h.replace(/`([^`\n]+)`/g, '<code>$1</code>');
      h = h.replace(/\*\*([^*\n]+)\*\*/g, '<b>$1</b>');
      h = h.replace(/^###\s+(.+)$/gm, '<div class="h3">$1</div>');
      h = h.replace(/^##\s+(.+)$/gm, '<div class="h2">$1</div>');
      h = h.replace(/^#\s+(.+)$/gm, '<div class="h2">$1</div>');
      h = h.replace(/^\s*[-*]\s+/gm, '· ');
      return h;
    })
    .join('');
}

const money = (v) => {
  const n = Number(v || 0);
  if (!n) return '$0';
  if (n < 0.01) return `$${n.toFixed(4)}`;
  return `$${n.toFixed(2)}`;
};
const num = (v) => Number(v || 0).toLocaleString('ru-RU');
const clock = (ts) => new Date(ts || Date.now()).toLocaleTimeString('ru-RU', { hour: '2-digit', minute: '2-digit', second: '2-digit' });

function ago(ts) {
  if (!ts) return '';
  const s = Math.floor((Date.now() - ts) / 1000);
  if (s < 60) return 'только что';
  if (s < 3600) return `${Math.floor(s / 60)} мин`;
  if (s < 86400) return `${Math.floor(s / 3600)} ч`;
  return `${Math.floor(s / 86400)} дн`;
}

function toast(text, bad = false) {
  const el = document.createElement('div');
  el.className = `toast${bad ? ' bad' : ''}`;
  el.textContent = text;
  document.body.appendChild(el);
  setTimeout(() => el.remove(), bad ? 6000 : 3200);
}

// ── верхняя панель ──────────────────────────────────────────────────────────

function renderChips() {
  const c = S.cfg || {};
  const chips = [];
  chips.push(
    c.hasKey
      ? `<span class="chip ok" title="Ключ OpenRouter на месте">ключ <b>…${esc(c.keyHint)}</b>${c.keyFromEnv ? ' (env)' : ''}</span>`
      : `<span class="chip bad" id="chipNoKey" title="Нажмите, чтобы вставить ключ">нет ключа OpenRouter</span>`,
  );
  chips.push(`<span class="chip">модель <b>${esc(c.model || '—')}</b></span>`);
  chips.push(`<span class="chip" title="${esc((c.workspaces || []).join('\n'))}">папки <b>${(c.workspaces || []).length}</b></span>`);
  const r = c.runner || { active: [], queue: [], maxParallel: 1 };
  chips.push(`<span class="chip">слоты <b>${r.active.length}/${r.maxParallel}</b>${r.queue.length ? ` · очередь ${r.queue.length}` : ''}</span>`);
  $('#topchips').innerHTML = chips.join('');
  const st = c.stats || {};
  $('#topstat').innerHTML = `<span>задач <b>${num(st.tasks)}</b></span><span>расход <b>${money(st.cost)}</b></span><span>токенов <b>${num(st.tokens)}</b></span>`;
  $('#chipNoKey')?.addEventListener('click', openSettings);
}

function statusPill(status) {
  return `<span class="pill ${status}"><span class="dot"></span>${STATUS[status] || status}</span>`;
}

// ── список задач ────────────────────────────────────────────────────────────

async function loadTasks() {
  try {
    const d = await api('/api/tasks');
    S.tasks = d.tasks;
    if (S.cfg) S.cfg.runner = d.runner;
    renderTasks();
    renderChips();
    if (S.currentId) {
      const t = S.tasks.find((x) => x.id === S.currentId);
      if (t) renderHead(t);
    }
  } catch (e) {
    /* сервер мог перезапускаться */
  }
}

function renderTasks() {
  const list = $('#tasklist');
  const items = S.tasks.filter((t) => {
    if (S.filter === 'live') return ['running', 'waiting', 'queued', 'paused', 'interrupted'].includes(t.status);
    if (S.filter === 'done') return t.status === 'done';
    return true;
  });
  if (!items.length) {
    list.innerHTML = `<div class="empty-hint">${S.tasks.length ? 'Ничего под фильтром' : 'Пока пусто. Поставьте первую задачу.'}</div>`;
    return;
  }
  list.innerHTML = items
    .map(
      (t) => `<button class="taskitem ${t.id === S.currentId ? 'on' : ''}" data-id="${t.id}">
        <span class="t">${esc(t.title)}</span>
        <span class="m">${statusPill(t.status)}<span>${t.steps || 0} ш.</span><span>${money(t.cost)}</span><span>${ago(t.createdAt)}</span></span>
      </button>`,
    )
    .join('');
}

// ── экран задачи ────────────────────────────────────────────────────────────

function showScreen(which) {
  $('#screenNew').classList.toggle('hidden', which !== 'new');
  $('#screenTask').classList.toggle('hidden', which !== 'task');
}

function renderHead(t) {
  $('#taskTitle').textContent = t.title;
  const meta = [
    statusPill(t.status),
    `<span class="pill" title="модель">${esc(t.model)}</span>`,
    `<span class="pill" title="${esc(t.workspace)}">📁 ${esc(t.workspace.split('/').pop() || t.workspace)}</span>`,
    `<span class="pill">шагов ${t.steps}/${t.maxSteps}</span>`,
    `<span class="pill">${money(t.cost)}${t.maxCost ? ` / ${money(t.maxCost)}` : ''}</span>`,
    `<span class="pill">${num(t.tokensIn + t.tokensOut)} ток.</span>`,
    t.autonomy === 'approve' ? '<span class="pill">спрашивает</span>' : '',
  ].filter(Boolean);
  $('#taskMeta').innerHTML = meta.join('');
  renderActions(t);
}

function renderActions(t) {
  const a = $('#taskActions');
  a.innerHTML = '';
  const add = (label, cls, fn, title) => {
    const b = document.createElement('button');
    b.className = `btn small ${cls || ''}`;
    b.textContent = label;
    if (title) b.title = title;
    b.addEventListener('click', fn);
    a.appendChild(b);
  };
  const live = ['running', 'waiting', 'queued'].includes(t.status);
  if (live) add('Стоп', 'danger', () => stopTask(t.id));
  if (['paused', 'interrupted', 'cancelled', 'failed'].includes(t.status)) {
    add('Продолжить', 'primary', () => resumeTask(t.id, { addSteps: 200, addCost: 2 }), 'Продолжить с запасом шагов и бюджета');
  }
  if (t.status === 'done') add('Продолжить', '', () => resumeTask(t.id, { addSteps: 100 }));
  add('Ещё такую', 'ghost', () => prefillNew(t));
  add('Удалить', 'ghost danger', () => deleteTask(t));
}

function renderPlan(items) {
  S.plan = items || [];
  const el = $('#taskPlan');
  if (!S.plan.length) {
    el.classList.add('hidden');
    el.innerHTML = '';
    return;
  }
  el.classList.remove('hidden');
  const done = S.plan.filter((i) => i.status === 'done').length;
  el.innerHTML =
    `<span class="item">план <b>${done}/${S.plan.length}</b></span>` +
    S.plan.map((i) => `<span class="item ${i.status}">${i.status === 'done' ? '✓' : i.status === 'doing' ? '▸' : i.status === 'failed' ? '✕' : '·'} ${esc(i.text)}</span>`).join('');
}

async function openTask(id) {
  closeStream();
  S.currentId = id;
  S.seen = new Set();
  S.streaming = null;
  S.reasoningEl = null;
  S.tools = new Map();
  $('#timeline').innerHTML = '';
  renderPlan([]);
  showScreen('task');
  history.replaceState(null, '', `#${id}`);
  renderTasks();
  const t = S.tasks.find((x) => x.id === id);
  if (t) renderHead(t);

  try {
    const d = await api(`/api/tasks/${id}?after=999999999`);
    renderHead(d.task);
    if (!S.plan.length) renderPlan(d.task.plan || []);
  } catch (e) {
    toast(e.message, true);
  }

  S.es = new EventSource(`/api/tasks/${id}/stream?after=0${tokenQS()}`);
  S.es.onmessage = (msg) => {
    let ev;
    try {
      ev = JSON.parse(msg.data);
    } catch {
      return;
    }
    onEvent(ev);
  };
  S.es.onerror = () => {
    /* EventSource сам переподключится; сервер отдаёт события с курсора */
  };
}

function closeStream() {
  if (S.es) {
    S.es.close();
    S.es = null;
  }
}

// ── отрисовка событий ───────────────────────────────────────────────────────

function atBottom(el) {
  return el.scrollTop + el.clientHeight >= el.scrollHeight - 90;
}

function scrollIfNeeded() {
  const tl = $('#timeline');
  if (atBottom(tl)) tl.scrollTop = tl.scrollHeight;
}

function sysLine(text, ts) {
  const el = document.createElement('div');
  el.className = 'sys';
  el.innerHTML = `<span class="time">${clock(ts)}</span><span>${esc(text)}</span>`;
  $('#timeline').appendChild(el);
}

function onEvent(ev) {
  if (ev.id) {
    if (S.seen.has(ev.id)) return;
    S.seen.add(ev.id);
  }
  const d = ev.data || {};
  const tl = $('#timeline');
  switch (ev.type) {
    case 'status': {
      const t = S.tasks.find((x) => x.id === S.currentId);
      if (t) {
        t.status = d.status;
        renderHead(t);
      }
      const notable = ['paused', 'interrupted', 'done', 'failed', 'cancelled', 'waiting'];
      if (notable.includes(d.status)) sysLine(`состояние: ${STATUS[d.status] || d.status}`, ev.ts);
      scheduleRefresh();
      break;
    }
    case 'notice':
      sysLine(d.text, ev.ts);
      break;
    case 'user': {
      const el = document.createElement('div');
      el.className = 'msg user';
      el.textContent = d.text || '';
      tl.appendChild(el);
      break;
    }
    case 'assistant_delta': {
      if (!S.streaming) {
        const el = document.createElement('div');
        el.className = 'msg assistant streaming';
        tl.appendChild(el);
        S.streaming = el;
      }
      S.streaming.textContent += d.text || '';
      scrollIfNeeded();
      return;
    }
    case 'reasoning_delta': {
      if (!S.reasoningEl) {
        const det = document.createElement('details');
        det.className = 'reasoning';
        det.innerHTML = '<summary>ход мысли</summary>';
        const body = document.createElement('div');
        body.className = 'rbody';
        det.appendChild(body);
        tl.appendChild(det);
        S.reasoningEl = body;
      }
      S.reasoningEl.textContent += d.text || '';
      scrollIfNeeded();
      return;
    }
    case 'assistant': {
      if (S.streaming) {
        S.streaming.classList.remove('streaming');
        S.streaming.innerHTML = md(d.text);
        S.streaming = null;
      } else {
        const el = document.createElement('div');
        el.className = 'msg assistant';
        el.innerHTML = md(d.text);
        tl.appendChild(el);
      }
      S.reasoningEl = null;
      break;
    }
    case 'tool_call': {
      S.streaming = null;
      S.reasoningEl = null;
      const det = document.createElement('details');
      det.className = 'tool';
      const argText = prettyArgs(d.name, d.args);
      det.innerHTML = `<summary><span class="name">${esc(d.name)}</span><span class="argline">${esc(argText)}</span><span class="badge" data-role="badge">идёт</span></summary>`;
      tl.appendChild(det);
      S.tools.set(String(d.id), det);
      break;
    }
    case 'tool_result': {
      S.streaming = null;
      const det = S.tools.get(String(d.id));
      const badge = det?.querySelector('[data-role=badge]');
      if (badge) {
        badge.textContent = d.ok ? 'ok' : 'ошибка';
        badge.className = `badge ${d.ok ? 'ok' : 'fail'}`;
      }
      const pre = document.createElement('pre');
      if (!d.ok) pre.className = 'err';
      pre.textContent = String(d.output || '').trim() || '(пусто)';
      if (det) det.appendChild(pre);
      else {
        const box = document.createElement('div');
        box.className = 'tool';
        box.innerHTML = `<summary><span class="name">${esc(d.name)}</span></summary>`;
        box.appendChild(pre);
        tl.appendChild(box);
      }
      if (d.output && d.output.length > 1500 && det) det.open = false;
      break;
    }
    case 'plan':
      renderPlan(d.items || []);
      break;
    case 'approval_request': {
      const box = document.createElement('div');
      box.className = 'approve';
      const cmd = d.name === 'bash' ? d.args?.command : JSON.stringify(d.args, null, 2);
      box.innerHTML = `<b>Нужно разрешение на «${esc(d.name)}»</b><div class="cmd">${esc(cmd || '')}</div><div class="row"></div>`;
      const row = box.querySelector('.row');
      const mk = (label, allow, cls) => {
        const b = document.createElement('button');
        b.className = `btn small ${cls}`;
        b.textContent = label;
        b.addEventListener('click', async () => {
          row.querySelectorAll('button').forEach((x) => (x.disabled = true));
          try {
            await api(`/api/tasks/${S.currentId}/approve`, { method: 'POST', body: JSON.stringify({ id: d.id, allow }) });
          } catch (e) {
            toast(e.message, true);
          }
        });
        row.appendChild(b);
      };
      mk('Разрешить', true, 'primary');
      mk('Отклонить', false, 'danger');
      tl.appendChild(box);
      break;
    }
    case 'approval_result':
      sysLine(d.allow ? 'действие разрешено' : 'действие отклонено', ev.ts);
      break;
    case 'usage':
      if (d.totalCost != null) {
        const t = S.tasks.find((x) => x.id === S.currentId);
        if (t) {
          t.cost = d.totalCost;
          renderHead(t);
        }
      }
      return;
    case 'finish': {
      const box = document.createElement('div');
      box.className = 'finish';
      const fu = (d.followups || []).length ? `<div class="hint" style="margin-top:6px">дальше: ${esc((d.followups || []).join(' · '))}</div>` : '';
      box.innerHTML = `<b>итог</b>${md(d.summary || '')}${fu}`;
      tl.appendChild(box);
      scheduleRefresh();
      break;
    }
    case 'error': {
      const box = document.createElement('div');
      box.className = 'errorbox';
      box.textContent = `Сбой: ${d.message}${d.status ? ` (HTTP ${d.status})` : ''}`;
      tl.appendChild(box);
      break;
    }
    case 'step':
      return;
    default:
      return;
  }
  scrollIfNeeded();
}

function prettyArgs(name, args) {
  if (!args) return '';
  if (name === 'bash') return args.command || '';
  if (name === 'write_file') return `${args.path} · ${String(args.content || '').length} символов`;
  if (name === 'read_file') return `${args.path}${args.offset ? ` · с ${args.offset}` : ''}`;
  if (name === 'edit_file') return args.path || '';
  if (name === 'grep') return `${args.query} в ${args.path || '.'}`;
  if (name === 'git') return (args.args || []).join(' ');
  if (name === 'todo') return `${(args.items || []).length} шагов`;
  if (name === 'finish') return 'итог задачи';
  return JSON.stringify(args).slice(0, 160);
}

let refreshTimer = null;
function scheduleRefresh() {
  clearTimeout(refreshTimer);
  refreshTimer = setTimeout(() => {
    loadTasks();
    refreshState();
  }, 700);
}

async function refreshState() {
  try {
    const st = await api('/api/state');
    S.cfg = { ...S.cfg, ...st };
    renderChips();
  } catch {
    /* ignore */
  }
}

// ── действия над задачей ────────────────────────────────────────────────────

async function stopTask(id) {
  try {
    await api(`/api/tasks/${id}/stop`, { method: 'POST', body: '{}' });
    toast('Останавливаю задачу');
  } catch (e) {
    toast(e.message, true);
  }
}

async function resumeTask(id, patch = {}) {
  try {
    await api(`/api/tasks/${id}/resume`, { method: 'POST', body: JSON.stringify(patch) });
    toast('Продолжаю работу');
    loadTasks();
  } catch (e) {
    toast(e.message, true);
  }
}

async function deleteTask(t) {
  if (!confirm(`Удалить задачу «${t.title}» вместе с журналом?`)) return;
  try {
    await api(`/api/tasks/${t.id}`, { method: 'DELETE' });
    if (S.currentId === t.id) {
      closeStream();
      S.currentId = null;
      history.replaceState(null, '', location.pathname);
      showScreen('new');
    }
    loadTasks();
  } catch (e) {
    toast(e.message, true);
  }
}

async function sendSay(e) {
  e?.preventDefault();
  const input = $('#sayInput');
  const text = input.value.trim();
  if (!text || !S.currentId) return;
  input.value = '';
  try {
    await api(`/api/tasks/${S.currentId}/message`, { method: 'POST', body: JSON.stringify({ text }) });
    loadTasks();
  } catch (e) {
    toast(e.message, true);
  }
}

// ── новая задача ────────────────────────────────────────────────────────────

function renderFormDefaults() {
  const c = S.cfg || {};
  const sel = $('#wsSelect');
  sel.innerHTML = (c.workspaces || [])
    .map((w) => `<option value="${esc(w)}">${esc(w)}</option>`)
    .join('') + '<option value="__custom">другая папка…</option>';
  sel.addEventListener('change', () => {
    $('#wsCustom').classList.toggle('hidden', sel.value !== '__custom');
  });
  $('#modelInput').value = c.model || '';
  $('#maxSteps').value = c.defaultLimits?.maxSteps || 300;
  $('#maxCost').value = c.defaultLimits?.maxCostUsd ?? 3;
  $('#autonomy').value = 'full';
  renderKeyBanner();
}

function renderKeyBanner() {
  const c = S.cfg || {};
  const el = $('#keyBanner');
  if (c.hasKey) {
    el.innerHTML = '';
    return;
  }
  el.innerHTML = `<div class="banner">
      <span>Ключа OpenRouter нет — задачи не запустятся. Ключ вставляется в настройках и хранится только на этом сервере.</span>
      <span style="display:flex;gap:8px">
        <button class="btn small" id="bannerKey">Вставить ключ</button>
        <button class="btn small ghost" id="bannerDemo">Демо-прогон</button>
      </span>
    </div>`;
  $('#bannerKey').addEventListener('click', openSettings);
  $('#bannerDemo').addEventListener('click', () => startTask({ model: 'artel/mock', goal: 'Демонстрация механизма: план, файл, запуск, проверка, итог.' }));
}

function currentWorkspace() {
  const sel = $('#wsSelect');
  return sel.value === '__custom' ? $('#wsCustom').value.trim() : sel.value;
}

async function startTask(overrides = {}) {
  const goal = (overrides.goal ?? $('#goal').value).trim();
  if (goal.length < 3) {
    toast('Опишите задачу', true);
    return;
  }
  const payload = {
    goal,
    title: overrides.title || goal.split('\n')[0].slice(0, 90),
    workspace: overrides.workspace || currentWorkspace(),
    model: overrides.model || $('#modelInput').value.trim() || S.cfg?.model,
    autonomy: $('#autonomy').value,
    maxSteps: Number($('#maxSteps').value) || undefined,
    maxCostUsd: Number($('#maxCost').value),
    maxMinutes: 240,
  };
  const btn = $('#btnStart');
  btn.disabled = true;
  try {
    const d = await api('/api/tasks', { method: 'POST', body: JSON.stringify(payload) });
    $('#goal').value = '';
    await loadTasks();
    await openTask(d.task.id);
    toast('Задача запущена — можно закрыть вкладку, работа идёт на сервере');
  } catch (e) {
    toast(e.message, true);
  } finally {
    btn.disabled = false;
  }
}

function prefillNew(t) {
  closeStream();
  S.currentId = null;
  history.replaceState(null, '', location.pathname);
  showScreen('new');
  renderTasks();
  $('#goal').value = '';
  $('#goal').focus();
  const sel = $('#wsSelect');
  if ([...sel.options].some((o) => o.value === t.workspace)) sel.value = t.workspace;
  else {
    sel.value = '__custom';
    $('#wsCustom').value = t.workspace;
    $('#wsCustom').classList.remove('hidden');
  }
  $('#modelInput').value = t.model;
  $('#autonomy').value = t.autonomy;
}

// ── настройки ───────────────────────────────────────────────────────────────

function openSettings() {
  const c = S.cfg || {};
  $('#setKey').value = '';
  $('#setKey').placeholder = c.hasKey ? `ключ задан (…${c.keyHint})` : 'sk-or-v1-…';
  $('#setKeyHint').innerHTML = c.keyFromEnv
    ? 'Ключ задан через переменную окружения OPENROUTER_API_KEY — введённое здесь его перекроет.'
    : 'Ключ: openrouter.ai/keys. Хранится в data/config.json на сервере.';
  $('#setModel').value = c.model || '';
  $('#setParallel').value = c.maxParallel || 2;
  $('#setWorkspaces').value = (c.workspaces || []).join('\n');
  $('#setReasoning').value = c.reasoning || 'auto';
  $('#dlgSettings').showModal();
}

async function saveSettings() {
  const patch = {
    model: $('#setModel').value.trim() || undefined,
    maxParallel: Number($('#setParallel').value) || 1,
    workspaces: $('#setWorkspaces').value.split('\n').map((s) => s.trim()).filter(Boolean),
    reasoning: $('#setReasoning').value,
  };
  const key = $('#setKey').value.trim();
  if (key) patch.apiKey = key;
  try {
    const cfg = await api('/api/config', { method: 'POST', body: JSON.stringify(patch) });
    S.cfg = { ...S.cfg, ...cfg };
    renderChips();
    renderFormDefaults();
    $('#dlgSettings').close();
    toast('Настройки сохранены');
    loadModels();
  } catch (e) {
    toast(e.message, true);
  }
}

async function loadModels() {
  try {
    const d = await api('/api/models');
    const list = d.models || [];
    if (!list.length) {
      $('#modelHint').textContent = d.warning ? `список недоступен: ${d.warning.slice(0, 90)}` : 'список пуст';
      return;
    }
    $('#modelList').innerHTML = list.map((m) => `<option value="${esc(m.id)}">${esc(m.name || '')}</option>`).join('');
    $('#modelHint').textContent = `${list.length} моделей с инструментами доступно`;
  } catch (e) {
    $('#modelHint').textContent = 'список моделей не загрузился';
  }
}

// ── запуск ──────────────────────────────────────────────────────────────────

async function boot() {
  try {
    S.cfg = await api('/api/state');
  } catch (e) {
    document.body.insertAdjacentHTML('afterbegin', `<div class="toast bad">Сервер не отвечает: ${esc(e.message)}</div>`);
    return;
  }
  renderChips();
  renderFormDefaults();
  await loadTasks();
  loadModels();

  const hash = location.hash.replace('#', '');
  if (hash && S.tasks.some((t) => t.id === hash)) openTask(hash);
  else showScreen('new');

  $('#btnNew').addEventListener('click', () => prefillNew({ workspace: S.cfg.workspaces[0], model: S.cfg.model, autonomy: 'full' }));
  $('#btnStart').addEventListener('click', () => startTask());
  $('#btnSettings').addEventListener('click', openSettings);
  $('#btnSaveSettings').addEventListener('click', saveSettings);
  $('#composer').addEventListener('submit', sendSay);
  $('#filters').addEventListener('click', (e) => {
    const b = e.target.closest('button[data-f]');
    if (!b) return;
    S.filter = b.dataset.f;
    [...$('#filters').children].forEach((x) => x.classList.toggle('on', x === b));
    renderTasks();
  });
  $('#tasklist').addEventListener('click', (e) => {
    const b = e.target.closest('.taskitem');
    if (b) openTask(b.dataset.id);
  });
  $('#goal').addEventListener('keydown', (e) => {
    if ((e.metaKey || e.ctrlKey) && e.key === 'Enter') startTask();
  });
  $('#sayInput').addEventListener('keydown', (e) => {
    if ((e.metaKey || e.ctrlKey) && e.key === 'Enter') sendSay(e);
  });
  setInterval(() => {
    if (!document.hidden) loadTasks();
  }, 5000);
  setInterval(renderTasks, 30000);
}

boot();
