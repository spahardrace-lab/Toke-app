import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { dataDir } from './config.js';

const db = new DatabaseSync(path.join(dataDir, 'artel.db'));
db.exec('PRAGMA journal_mode = WAL');
db.exec('PRAGMA synchronous = NORMAL');

db.exec(`
CREATE TABLE IF NOT EXISTS tasks (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  goal TEXT NOT NULL,
  workspace TEXT NOT NULL,
  model TEXT NOT NULL,
  autonomy TEXT NOT NULL DEFAULT 'full',
  status TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  started_at INTEGER,
  finished_at INTEGER,
  steps INTEGER NOT NULL DEFAULT 0,
  tokens_in INTEGER NOT NULL DEFAULT 0,
  tokens_out INTEGER NOT NULL DEFAULT 0,
  cost REAL NOT NULL DEFAULT 0,
  max_steps INTEGER NOT NULL DEFAULT 300,
  max_cost REAL NOT NULL DEFAULT 3,
  max_minutes INTEGER NOT NULL DEFAULT 240,
  stop_reason TEXT,
  summary TEXT,
  error TEXT,
  plan TEXT,
  parent_id TEXT
);

CREATE TABLE IF NOT EXISTS events (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  task_id TEXT NOT NULL,
  ts INTEGER NOT NULL,
  type TEXT NOT NULL,
  data TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS events_task ON events(task_id, id);

CREATE TABLE IF NOT EXISTS messages (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  task_id TEXT NOT NULL,
  idx INTEGER NOT NULL,
  role TEXT NOT NULL,
  content TEXT,
  tool_calls TEXT,
  tool_call_id TEXT,
  name TEXT,
  ts INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS messages_task ON messages(task_id, idx);
`);

const now = () => Date.now();

export function newId() {
  return `t${now().toString(36)}${Math.random().toString(36).slice(2, 6)}`;
}

export function createTask({ title, goal, workspace, model, autonomy, limits, parentId }) {
  const id = newId();
  db.prepare(
    `INSERT INTO tasks (id,title,goal,workspace,model,autonomy,status,created_at,max_steps,max_cost,max_minutes,parent_id)
     VALUES (?,?,?,?,?,?,?,?,?,?,?,?)`,
  ).run(
    id,
    title,
    goal,
    workspace,
    model,
    autonomy || 'full',
    'queued',
    now(),
    Number(limits?.maxSteps) || 300,
    Number(limits?.maxCostUsd) || 0,
    Number(limits?.maxMinutes) || 240,
    parentId || null,
  );
  return getTask(id);
}

export function getTask(id) {
  return db.prepare('SELECT * FROM tasks WHERE id = ?').get(id) || null;
}

export function listTasks(limit = 100) {
  return db.prepare('SELECT * FROM tasks ORDER BY created_at DESC LIMIT ?').all(limit);
}

export function updateTask(id, patch) {
  const cols = Object.keys(patch);
  if (!cols.length) return;
  const sql = `UPDATE tasks SET ${cols.map((c) => `${c} = ?`).join(', ')} WHERE id = ?`;
  db.prepare(sql).run(...cols.map((c) => patch[c]), id);
}

export function setStatus(id, status, extra = {}) {
  updateTask(id, { status, ...extra });
}

export function addEvent(taskId, type, data = {}) {
  const ts = now();
  const info = db
    .prepare('INSERT INTO events (task_id, ts, type, data) VALUES (?,?,?,?)')
    .run(taskId, ts, type, JSON.stringify(data));
  return { id: Number(info.lastInsertRowid), task_id: taskId, ts, type, data };
}

export function eventsAfter(taskId, after = 0, limit = 5000) {
  return db
    .prepare('SELECT id, ts, type, data FROM events WHERE task_id = ? AND id > ? ORDER BY id LIMIT ?')
    .all(taskId, after, limit)
    .map((r) => ({ id: r.id, ts: r.ts, type: r.type, data: JSON.parse(r.data) }));
}

export function deleteTask(id) {
  db.prepare('DELETE FROM events WHERE task_id = ?').run(id);
  db.prepare('DELETE FROM messages WHERE task_id = ?').run(id);
  db.prepare('DELETE FROM tasks WHERE id = ?').run(id);
}

// ── сообщения (история модели; нужна, чтобы задача переживала перезапуск) ──

export function addMessage(taskId, msg) {
  const row = db.prepare('SELECT COALESCE(MAX(idx), -1) AS m FROM messages WHERE task_id = ?').get(taskId);
  const idx = row.m + 1;
  db.prepare(
    'INSERT INTO messages (task_id, idx, role, content, tool_calls, tool_call_id, name, ts) VALUES (?,?,?,?,?,?,?,?)',
  ).run(
    taskId,
    idx,
    msg.role,
    msg.content ?? null,
    msg.tool_calls ? JSON.stringify(msg.tool_calls) : null,
    msg.tool_call_id ?? null,
    msg.name ?? null,
    now(),
  );
  return idx;
}

export function loadMessages(taskId) {
  return db
    .prepare('SELECT * FROM messages WHERE task_id = ? ORDER BY idx')
    .all(taskId)
    .map((r) => {
      const m = { role: r.role };
      if (r.content != null && r.content !== '') m.content = r.content;
      else m.content = '';
      if (r.tool_calls) m.tool_calls = JSON.parse(r.tool_calls);
      if (r.tool_call_id) m.tool_call_id = r.tool_call_id;
      if (r.name) m.name = r.name;
      return m;
    });
}

export function replaceMessages(taskId, msgs) {
  db.prepare('DELETE FROM messages WHERE task_id = ?').run(taskId);
  msgs.forEach((m) => addMessage(taskId, m));
}

export function countMessages(taskId) {
  return db.prepare('SELECT COUNT(*) AS c FROM messages WHERE task_id = ?').get(taskId).c;
}

/** После падения процесса задачи не должны навсегда остаться «в работе». */
export function markOrphansInterrupted() {
  const rows = db.prepare("SELECT id FROM tasks WHERE status IN ('running')").all();
  for (const r of rows) {
    updateTask(r.id, { status: 'interrupted', stop_reason: 'restart' });
    addEvent(r.id, 'status', { status: 'interrupted', reason: 'Сервер перезапустился во время работы. Задачу можно продолжить.' });
  }
  const queued = db.prepare("SELECT id FROM tasks WHERE status = 'queued'").all();
  return { interrupted: rows.length, queued: queued.map((r) => r.id) };
}

export function totalStats() {
  return db
    .prepare(
      `SELECT COUNT(*) AS tasks, COALESCE(SUM(cost),0) AS cost, COALESCE(SUM(tokens_in+tokens_out),0) AS tokens
       FROM tasks`,
    )
    .get();
}

export default db;
