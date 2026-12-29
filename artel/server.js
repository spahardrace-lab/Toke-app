import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import url from 'node:url';

import { config, publicConfig, saveConfig, token, dataDir, env } from './src/config.js';
import * as db from './src/db.js';
import { runner } from './src/agent.js';
import { listModels, cachedModels, rememberPrice, ModelError } from './src/openrouter.js';
import { workspaceExists } from './src/tools.js';

const HERE = path.dirname(url.fileURLToPath(import.meta.url));
const PUBLIC = path.join(HERE, 'public');
const PORT = Number(process.env.PORT || 4570);
const HOST = process.env.HOST || '0.0.0.0';

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.ico': 'image/x-icon',
  '.woff2': 'font/woff2',
  '.json': 'application/json; charset=utf-8',
};

function json(res, code, data) {
  const body = JSON.stringify(data);
  res.writeHead(code, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Headers': 'Content-Type, Authorization',
    'Access-Control-Allow-Methods': 'GET, POST, DELETE, OPTIONS',
  });
  res.end(body);
}

function authorized(req, query) {
  if (!token) return true;
  const header = req.headers.authorization || '';
  const bearer = header.startsWith('Bearer ') ? header.slice(7) : '';
  return bearer === token || query.get('token') === token;
}

async function body(req, limit = 2 * 1024 * 1024) {
  const chunks = [];
  let size = 0;
  for await (const c of req) {
    size += c.length;
    if (size > limit) throw new Error('Слишком большой запрос');
    chunks.push(c);
  }
  if (!chunks.length) return {};
  const text = Buffer.concat(chunks).toString('utf8');
  try {
    return JSON.parse(text);
  } catch {
    throw new Error('Тело запроса — не JSON');
  }
}

function taskOr404(id, res) {
  const task = db.getTask(id);
  if (!task) {
    json(res, 404, { error: 'Задача не найдена' });
    return null;
  }
  return task;
}

function publicTask(t) {
  return {
    id: t.id,
    title: t.title,
    goal: t.goal,
    workspace: t.workspace,
    model: t.model,
    autonomy: t.autonomy,
    status: t.status,
    createdAt: t.created_at,
    startedAt: t.started_at,
    finishedAt: t.finished_at,
    steps: t.steps,
    tokensIn: t.tokens_in,
    tokensOut: t.tokens_out,
    cost: t.cost,
    maxSteps: t.max_steps,
    maxCost: t.max_cost,
    maxMinutes: t.max_minutes,
    stopReason: t.stop_reason,
    summary: t.summary,
    error: t.error,
    plan: t.plan ? safeParse(t.plan) : [],
    running: runner.isActive(t.id),
  };
}

function safeParse(s) {
  try {
    return JSON.parse(s);
  } catch {
    return [];
  }
}

function isInsideAnyRoot(target) {
  const abs = path.resolve(target);
  return config.workspaces.some((root) => abs === root || abs.startsWith(root + path.sep));
}

const server = http.createServer(async (req, res) => {
  const parsed = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
  const { pathname } = parsed;
  const query = parsed.searchParams;

  if (req.method === 'OPTIONS') {
    res.writeHead(204, {
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Headers': 'Content-Type, Authorization',
      'Access-Control-Allow-Methods': 'GET, POST, DELETE, OPTIONS',
    });
    return res.end();
  }

  if (!pathname.startsWith('/api/')) {
    const rel = pathname === '/' ? 'index.html' : pathname.replace(/^\/+/, '');
    const file = path.join(PUBLIC, rel);
    if (!file.startsWith(PUBLIC) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) {
      res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
      return res.end('Не найдено');
    }
    res.writeHead(200, {
      'Content-Type': MIME[path.extname(file)] || 'application/octet-stream',
      'Cache-Control': 'no-cache',
    });
    return fs.createReadStream(file).pipe(res);
  }

  if (!authorized(req, query)) return json(res, 401, { error: 'Нужен токен доступа' });

  try {
    // ── состояние и настройки ──
    if (pathname === '/api/health') return json(res, 200, { ok: true, uptime: process.uptime(), ...runner.state() });

    if (pathname === '/api/state') {
      return json(res, 200, {
        ...publicConfig(),
        models: cachedModels().length
          ? cachedModels().map((m) => ({ id: m.id, name: m.name, context: m.context, priceIn: m.priceIn, priceOut: m.priceOut }))
          : [],
        stats: db.totalStats(),
        runner: runner.state(),
        version: '0.1.0',
      });
    }

    if (pathname === '/api/config' && req.method === 'POST') {
      const patch = await body(req);
      if (patch.workspaces) {
        const list = (patch.workspaces || []).map((p) => String(p).trim()).filter(Boolean);
        for (const p of list) {
          if (!workspaceExists(p)) throw new Error(`Папки нет: ${p}`);
        }
        patch.workspaces = list;
      }
      if ('maxParallel' in patch) patch.maxParallel = Math.min(8, Math.max(1, Number(patch.maxParallel) || 1));
      return json(res, 200, saveConfig(patch));
    }

    if (pathname === '/api/models') {
      const force = query.get('force') === '1';
      try {
        const models = await listModels(config.apiKey, { force });
        rememberPrice(models);
        return json(res, 200, {
          models: models.map((m) => ({
            id: m.id,
            name: m.name,
            context: m.context,
            priceIn: m.priceIn,
            priceOut: m.priceOut,
          })),
        });
      } catch (e) {
        if (cachedModels().length) {
          return json(res, 200, {
            models: cachedModels().map((m) => ({ id: m.id, name: m.name, context: m.context, priceIn: m.priceIn, priceOut: m.priceOut })),
            stale: true,
            warning: e.message,
          });
        }
        return json(res, 200, { models: [], warning: e.message });
      }
    }

    // ── задачи ──
    if (pathname === '/api/tasks' && req.method === 'GET') {
      return json(res, 200, { tasks: db.listTasks(200).map(publicTask), runner: runner.state() });
    }

    if (pathname === '/api/tasks' && req.method === 'POST') {
      const b = await body(req);
      const goal = String(b.goal || '').trim();
      if (goal.length < 3) throw new Error('Опишите задачу');
      const workspace = path.resolve(String(b.workspace || config.workspaces[0] || process.cwd()));
      if (!workspaceExists(workspace)) throw new Error(`Папки нет: ${workspace}`);
      if (!isInsideAnyRoot(workspace)) {
        throw new Error(`Папка вне разрешённых корней. Добавьте её в настройках: ${workspace}`);
      }
      const model = String(b.model || config.model);
      if (model !== 'artel/mock' && !config.apiKey) {
        throw new Error('Нет ключа OpenRouter — вставьте ключ в настройках или запустите демо-режим (artel/mock).');
      }
      const limits = {
        maxSteps: Math.max(5, Math.min(Number(b.maxSteps) || config.defaultLimits.maxSteps, 5000)),
        maxCostUsd: Math.max(0, Math.min(Number(b.maxCostUsd ?? config.defaultLimits.maxCostUsd), 200)),
        maxMinutes: Math.max(1, Math.min(Number(b.maxMinutes) || config.defaultLimits.maxMinutes, 2880)),
      };
      const title = String(b.title || goal).split('\n')[0].slice(0, 90);
      const task = db.createTask({
        title,
        goal,
        workspace,
        model,
        autonomy: b.autonomy === 'approve' ? 'approve' : 'full',
        limits,
        parentId: b.parentId || null,
      });
      db.addEvent(task.id, 'notice', { text: 'Задача создана.' });
      runner.enqueue(task.id);
      return json(res, 201, { task: publicTask(db.getTask(task.id)) });
    }

    const m = pathname.match(/^\/api\/tasks\/([^/]+)(\/.*)?$/);
    if (m) {
      const id = m[1];
      const rest = m[2] || '';
      const task = taskOr404(id, res);
      if (!task) return;

      if (rest === '' && req.method === 'GET') {
        return json(res, 200, {
          task: publicTask(task),
          messages: db.countMessages(id),
          events: db.eventsAfter(id, Number(query.get('after') || 0)),
        });
      }

      if (rest === '/events' && req.method === 'GET') {
        return json(res, 200, { events: db.eventsAfter(id, Number(query.get('after') || 0)) });
      }

      if (rest === '/stream') {
        return stream(res, id, Number(query.get('after') || 0));
      }

      if (rest === '/message' && req.method === 'POST') {
        const b = await body(req);
        const text = String(b.text || '').trim();
        if (!text) throw new Error('Пустое сообщение');
        runner.say(id, text);
        return json(res, 202, { ok: true });
      }

      if (rest === '/stop' && req.method === 'POST') {
        const ok = runner.stop(id);
        return json(res, 200, { ok });
      }

      if (rest === '/resume' && req.method === 'POST') {
        const b = await body(req);
        const ok = runner.resume(id, {
          addSteps: b.addSteps,
          addCost: b.addCost,
          addMinutes: b.addMinutes,
          model: b.model,
        });
        return json(res, 200, { ok });
      }

      if (rest === '/approve' && req.method === 'POST') {
        const b = await body(req);
        const ok = runner.resolveApproval(id, String(b.id || ''), Boolean(b.allow));
        return json(res, 200, { ok });
      }

      if (rest === '' && req.method === 'DELETE') {
        runner.stop(id);
        db.deleteTask(id);
        return json(res, 200, { ok: true });
      }
    }

    return json(res, 404, { error: 'Неизвестный маршрут' });
  } catch (e) {
    const code = e instanceof ModelError ? 502 : 400;
    return json(res, code, { error: e.message || 'Ошибка' });
  }
});

function stream(res, taskId, after) {
  res.writeHead(200, {
    'Content-Type': 'text/event-stream; charset=utf-8',
    'Cache-Control': 'no-cache, no-transform',
    Connection: 'keep-alive',
    'X-Accel-Buffering': 'no',
    'Access-Control-Allow-Origin': '*',
  });
  res.write(': ok\n\n');
  const send = (ev) => {
    if (res.writableEnded) return;
    res.write(`id: ${ev.id || 0}\ndata: ${JSON.stringify(ev)}\n\n`);
  };
  let last = after;
  for (const ev of db.eventsAfter(taskId, after)) {
    send(ev);
    last = Math.max(last, ev.id);
  }
  const unsubscribe = runner.subscribe(taskId, (ev) => {
    if (ev.transient && ev.id === 0) {
      // живые дельты не сохраняются в базе и не сдвигают курсор
      if (res.writableEnded) return;
      res.write(`data: ${JSON.stringify(ev)}\n\n`);
      return;
    }
    if (ev.id && ev.id <= last) return;
    if (ev.id) last = ev.id;
    send(ev);
  });
  const heartbeat = setInterval(() => {
    if (res.writableEnded) return;
    res.write(': ping\n\n');
  }, 25000);
  res.on('close', () => {
    clearInterval(heartbeat);
    unsubscribe();
  });
}

// ── запуск ──────────────────────────────────────────────────────────────────

const boot = db.markOrphansInterrupted();
fs.mkdirSync(path.join(dataDir, 'logs'), { recursive: true });
fs.appendFileSync(
  path.join(dataDir, 'logs', 'server.log'),
  `[${new Date().toISOString()}] старт, pid ${process.pid}, прервано задач: ${boot.interrupted}\n`,
);

// Каталог моделей нужен для цены шага и длины контекста — тянем заранее, не блокируя старт.
if (config.apiKey) {
  listModels(config.apiKey)
    .then((list) => rememberPrice(list))
    .catch(() => {});
}

server.listen(PORT, HOST, () => {
  const shown = `http://localhost:${PORT}`;
  console.log(`\n  АРТЕЛЬ — ИИ-исполнитель задач`);
  console.log(`  интерфейс:  ${shown}`);
  console.log(`  ключ:       ${config.apiKey ? `есть (…${config.apiKey.slice(-4)})` : 'НЕТ — интерфейс откроется, задачи потребуют ключ'}`);
  console.log(`  модель:     ${config.model}`);
  console.log(`  папки:      ${config.workspaces.join(', ')}`);
  console.log(`  параллельно: ${config.maxParallel}`);
  if (boot.interrupted) console.log(`  восстановлено: ${boot.interrupted} прерванных задач(и)`);
  if (env.ARTEL_TOKEN) console.log('  доступ:     по токену ARTEL_TOKEN');
  console.log('');
  for (const id of boot.queued) runner.enqueue(id);
});

process.on('SIGINT', () => {
  console.log('\nОстанавливаюсь: активные задачи сохранят историю и продолжат после запуска.');
  server.close(() => process.exit(0));
  setTimeout(() => process.exit(0), 1500);
});
