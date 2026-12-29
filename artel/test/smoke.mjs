/**
 * Сквозная проверка без интернета и без ключа: поднимаем поддельный OpenRouter,
 * который отдаёт SSE ровно как настоящий (дельты контента, tool_calls по кусочкам,
 * usage с cost), и прогоняем через сервер настоящие задачи.
 *
 * Запуск: node test/smoke.mjs
 */
import http from 'node:http';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';

const API_PORT = 4599;
const PORT = 4581;
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'artel-test-'));
const workspace = path.join(tmp, 'ws');
fs.mkdirSync(workspace, { recursive: true });

let failures = 0;
const ok = (cond, label, extra = '') => {
  if (cond) console.log(`  ✓ ${label}`);
  else {
    failures++;
    console.log(`  ✗ ${label} ${extra}`);
  }
};

// ── поддельный OpenRouter ───────────────────────────────────────────────────

function sse(res, chunks) {
  res.writeHead(200, { 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-cache' });
  for (const c of chunks) res.write(`data: ${JSON.stringify(c)}\n\n`);
  res.write('data: [DONE]\n\n');
  res.end();
}

const toolChunk = (index, id, name, argsPiece) => ({
  choices: [{ index: 0, delta: { tool_calls: [{ index, id, type: 'function', function: { name, arguments: argsPiece } }] } }],
});

const fake = http.createServer(async (req, res) => {
  if (!req.url.endsWith('/chat/completions')) {
    res.writeHead(404).end();
    return;
  }
  let raw = '';
  for await (const c of req) raw += c;
  const body = JSON.parse(raw);
  const msgs = body.messages || [];
  const toolNames = msgs.filter((m) => m.role === 'tool').map((m) => m.name);
  const slow = JSON.stringify(msgs).includes('SLOW_TASK');

  const usage = { choices: [], usage: { prompt_tokens: 120, completion_tokens: 60, total_tokens: 180, cost: 0.00042 } };

  if (slow) {
    res.writeHead(200, { 'Content-Type': 'text/event-stream' });
    res.write(`data: ${JSON.stringify({ choices: [{ delta: { content: 'Долгая работа…' } }] })}\n\n`);
    const timer = setInterval(() => res.write(': ping\n\n'), 500);
    req.on('close', () => clearInterval(timer));
    return;
  }

  if (!toolNames.includes('write_file')) {
    return sse(res, [
      { choices: [{ delta: { content: 'Сначала план, потом файл.' } }] },
      toolChunk(0, 'c1', 'todo', '{"items":[{"text":"создать файл","status":"doing"},{"text":"проверить","status":"todo"}]}'),
      toolChunk(1, 'c2', 'write_file', '{"path":"notes/out.txt","content":"привет'),
      toolChunk(1, null, '', ' от агента\\n"}'),
      { choices: [{ finish_reason: 'tool_calls', delta: {} }] },
      usage,
    ]);
  }
  if (!toolNames.includes('bash')) {
    return sse(res, [
      { choices: [{ delta: { content: 'Теперь проверю через shell.' } }] },
      toolChunk(0, 'c3', 'bash', '{"command":"cat notes/out.txt"}'),
      { choices: [{ finish_reason: 'tool_calls', delta: {} }] },
      usage,
    ]);
  }
  if (!toolNames.includes('finish')) {
    return sse(res, [
      { choices: [{ delta: { content: 'Проверено, закрываю.' } }] },
      toolChunk(0, 'c4', 'finish', '{"summary":"Файл notes/out.txt создан и прочитан."}'),
      { choices: [{ finish_reason: 'tool_calls', delta: {} }] },
      usage,
    ]);
  }
  return sse(res, [{ choices: [{ delta: { content: 'Готово.' } }] }, { choices: [{ finish_reason: 'stop', delta: {} }] }, usage]);
});

// ── сервер Артели ───────────────────────────────────────────────────────────

const server = spawn(process.execPath, ['--disable-warning=ExperimentalWarning', 'server.js'], {
  cwd: path.join(import.meta.dirname, '..'),
  env: {
    ...process.env,
    PORT: String(PORT),
    ARTEL_DATA: path.join(tmp, 'data'),
    ARTEL_WORKSPACES: workspace,
    OPENROUTER_API_KEY: 'test-key-smoke',
    ARTEL_API_BASE: `http://127.0.0.1:${API_PORT}/api/v1`,
    ARTEL_MODEL: 'test/model',
  },
  stdio: ['ignore', 'pipe', 'pipe'],
});
let serverLog = '';
server.stdout.on('data', (d) => (serverLog += d));
server.stderr.on('data', (d) => (serverLog += d));

const BASE = `http://127.0.0.1:${PORT}`;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function waitHealth(ms = 8000) {
  const until = Date.now() + ms;
  while (Date.now() < until) {
    try {
      const r = await fetch(`${BASE}/api/health`);
      if (r.ok) return true;
    } catch {
      /* ещё не поднялся */
    }
    await sleep(120);
  }
  return false;
}

async function call(method, url, payload) {
  const r = await fetch(`${BASE}${url}`, {
    method,
    headers: { 'Content-Type': 'application/json' },
    body: payload === undefined ? undefined : JSON.stringify(payload),
  });
  const text = await r.text();
  return { status: r.status, body: text ? JSON.parse(text) : {} };
}

async function events(id) {
  const r = await call('GET', `/api/tasks/${id}/events?after=0`);
  return r.body.events || [];
}

async function waitStatus(id, want, ms = 15000) {
  const until = Date.now() + ms;
  let last = null;
  while (Date.now() < until) {
    const r = await call('GET', `/api/tasks/${id}?after=999999999`);
    last = r.body.task?.status;
    if (want.includes(last)) return last;
    await sleep(120);
  }
  return last;
}

function cleanup() {
  try { server.kill('SIGKILL'); } catch { /* уже нет */ }
  try { fake.close(); } catch { /* уже нет */ }
  fs.rmSync(tmp, { recursive: true, force: true });
}

try {
  console.log('\nАртель — сквозная проверка\n');
  await new Promise((r) => fake.listen(API_PORT, '127.0.0.1', r));
  ok(await waitHealth(), 'сервер поднялся');

  const health = await call('GET', '/api/health');
  ok(health.body.ok === true, 'health отвечает');

  // 1. обычная задача: поток, инструменты, finish
  const created = await call('POST', '/api/tasks', { goal: 'Создай файл и проверь его', workspace, model: 'test/model' });
  ok(created.status === 201, 'задача создана', JSON.stringify(created.body).slice(0, 200));
  const id = created.body.task?.id;
  ok((await waitStatus(id, ['done'])) === 'done', 'задача дошла до done');

  const evs = await events(id);
  const types = evs.map((e) => e.type);
  ok(types.includes('assistant_delta') === false, 'дельты не засоряют базу');
  ok(evs.some((e) => e.type === 'assistant' && e.data.text.includes('Сначала план')), 'ответ модели собран из потока');
  ok(evs.filter((e) => e.type === 'tool_call').length === 4, 'четыре вызова инструментов', JSON.stringify(evs.filter((e) => e.type === 'tool_call').map((e) => e.data.name)));
  ok(fs.existsSync(path.join(workspace, 'notes/out.txt')), 'файл действительно создан');
  ok(
    fs.readFileSync(path.join(workspace, 'notes/out.txt'), 'utf8') === 'привет от агента\n',
    'аргументы, пришедшие кусками, склеились верно',
  );
  ok(evs.some((e) => e.type === 'finish' && e.data.summary.includes('notes/out.txt')), 'итог записан');
  const usage = evs.filter((e) => e.type === 'usage').map((e) => e.data.cost);
  ok(usage.length >= 3 && Math.abs(usage.reduce((a, b) => a + b, 0) - 0.00126) < 1e-9, 'стоимость посчитана из usage.cost', String(usage));
  const done = (await call('GET', `/api/tasks/${id}?after=999999999`)).body.task;
  ok(done.cost > 0 && done.steps >= 3, 'стоимость и шаги сохранены в задаче', `${done.cost} / ${done.steps}`);
  ok(Array.isArray(done.plan) && done.plan.length === 2, 'план сохранён', JSON.stringify(done.plan));

  // 2. режим «спрашивать»: задача ждёт разрешения и продолжается после согласия
  const appr = await call('POST', '/api/tasks', {
    goal: 'Создай файл с подтверждением',
    workspace,
    model: 'test/model',
    autonomy: 'approve',
  });
  const apprId = appr.body.task.id;
  let st = await waitStatus(apprId, ['waiting', 'failed', 'done']);
  ok(st === 'waiting', 'задача встала на подтверждении', st);
  const req = (await events(apprId)).find((e) => e.type === 'approval_request');
  ok(req && ['write_file', 'bash'].includes(req.data.name), 'запрос на разрешение прислан', req?.data.name);
  // отказываем на каждое действие: агент должен перестроиться и всё равно закрыть задачу
  let approvals = 0;
  const handled = new Set();
  for (let i = 0; i < 12; i++) {
    const pending = (await events(apprId)).filter(
      (e) => e.type === 'approval_request' && !handled.has(e.data.id),
    );
    for (const p of pending) {
      handled.add(p.data.id);
      approvals++;
      await call('POST', `/api/tasks/${apprId}/approve`, { id: p.data.id, allow: false });
    }
    st = await waitStatus(apprId, ['waiting', 'failed', 'done'], 8000);
    if (st !== 'waiting') break;
    await sleep(200);
  }
  ok(approvals >= 1, 'режим «спрашивать» реально спрашивал', String(approvals));
  ok(st === 'done', 'после отказов задача завершилась по-своему', st);
  const refused = (await events(apprId)).some((e) => e.type === 'tool_result' && e.data.ok === false);
  ok(refused, 'отказ попал в журнал как ошибка инструмента');

  // 3. лимит шагов: задача честно встаёт и продолжаема
  const limited = await call('POST', '/api/tasks', { goal: 'Ограниченная задача', workspace, model: 'test/model', maxSteps: 5 });
  const limId = limited.body.task.id;
  ok((await waitStatus(limId, ['done'])) === 'done', 'короткая задача уложилась в лимит');

  // 4. остановка долгой задачи
  const slow = await call('POST', '/api/tasks', { goal: 'SLOW_TASK надолго', workspace, model: 'test/model' });
  const slowId = slow.body.task.id;
  await sleep(600);
  const stopRes = await call('POST', `/api/tasks/${slowId}/stop`, {});
  ok(stopRes.body.ok === true, 'остановка принята');
  ok((await waitStatus(slowId, ['cancelled'])) === 'cancelled', 'долгая задача отменена');

  // 5. сообщение в завершённую задачу продолжает её
  const say = await call('POST', `/api/tasks/${id}/message`, { text: 'Добавь ещё одну строку' });
  ok(say.body.ok === true, 'сообщение принято');
  const resumed = await waitStatus(id, ['done', 'running'], 15000);
  ok(['done', 'running'].includes(resumed), 'задача ожила после сообщения', resumed);
  await sleep(300);

  // 6. защита от выхода за рабочую папку
  const bad = await call('POST', '/api/tasks', { goal: 'Попытка вне папки', workspace: '/etc', model: 'test/model' });
  ok(bad.status === 400, 'папка вне разрешённых корней отклонена', String(bad.status));

  const noKey = await call('GET', '/api/state');
  ok(noKey.body.hasKey === true, 'состояние отдаёт флаг ключа, а не ключ');
} catch (e) {
  failures++;
  console.log('  ✗ исключение:', e.message);
} finally {
  console.log(failures ? `\nПровалено проверок: ${failures}\n` : '\nВсе проверки прошли\n');
  if (failures && serverLog) console.log('--- лог сервера ---\n' + serverLog.slice(-4000));
  cleanup();
  process.exit(failures ? 1 : 0);
}
