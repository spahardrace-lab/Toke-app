#!/usr/bin/env node
/**
 * Артель без браузера: поставить задачу из терминала и смотреть, как она выполняется.
 *
 *   node cli.js run "цель задачи" [--workspace путь] [--model id] [--steps 300] [--cost 3] [--quiet]
 *   node cli.js list
 *   node cli.js show <id>
 *
 * Тот же движок, что и в веб-интерфейсе, поэтому можно запускать из cron и из скриптов.
 */
import * as db from './src/db.js';
import { config } from './src/config.js';
import { runner } from './src/agent.js';

const argv = process.argv.slice(2);
const cmd = argv[0] || 'help';

function flag(name, fallback = undefined) {
  const i = argv.indexOf(`--${name}`);
  if (i < 0) return fallback;
  const next = argv[i + 1];
  return next && !next.startsWith('--') ? next : true;
}

const money = (v) => `$${Number(v || 0).toFixed(4)}`;
const statusRu = {
  queued: 'в очереди',
  running: 'работает',
  waiting: 'ждёт разрешения',
  done: 'готово',
  failed: 'ошибка',
  paused: 'лимит',
  cancelled: 'остановлена',
  interrupted: 'прервана',
};

function usage() {
  console.log(`
АРТЕЛЬ — исполнитель задач (CLI)

  node cli.js run "что сделать" [--workspace путь] [--model id] [--steps 300] [--cost 3] [--minutes 240] [--quiet]
  node cli.js list [--all]
  node cli.js show <id>

Ключ берётся из OPENROUTER_API_KEY или из data/config.json (его пишет веб-интерфейс).
Рабочие папки — ARTEL_WORKSPACES (через запятую) или настройки из интерфейса.
`);
}

async function runTask() {
  const goal = argv[1] && !argv[1].startsWith('--') ? argv[1] : '';
  if (!goal) {
    usage();
    process.exit(2);
  }
  if (!config.apiKey && (flag('model', config.model) !== 'artel/mock')) {
    console.error('Нет ключа OpenRouter: задайте OPENROUTER_API_KEY или вставьте ключ в веб-интерфейсе.');
    process.exit(2);
  }
  const workspace = String(flag('workspace', config.workspaces[0] || process.cwd()));
  const model = String(flag('model', config.model));
  const task = db.createTask({
    title: goal.split('\n')[0].slice(0, 90),
    goal,
    workspace,
    model,
    autonomy: flag('approve') ? 'approve' : 'full',
    limits: {
      maxSteps: Number(flag('steps', config.defaultLimits.maxSteps)),
      maxCostUsd: Number(flag('cost', config.defaultLimits.maxCostUsd)),
      maxMinutes: Number(flag('minutes', config.defaultLimits.maxMinutes)),
    },
  });
  const quiet = Boolean(flag('quiet', false));
  console.log(`\n▸ задача ${task.id}: ${task.title}`);
  console.log(`  папка ${workspace} · модель ${model}\n`);

  runner.subscribe(task.id, (ev) => {
    const d = ev.data || {};
    if (quiet) {
      if (ev.type === 'tool_call') process.stdout.write('.');
      if (ev.type === 'finish') process.stdout.write('\n');
      return;
    }
    switch (ev.type) {
      case 'assistant':
        console.log(`\n${d.text.trim()}\n`);
        break;
      case 'tool_call':
        if (d.name === 'bash') console.log(`  ⚙ bash: ${String(d.args?.command || '').split('\n')[0].slice(0, 120)}`);
        else if (d.name === 'todo') console.log(`  ☰ план: ${(d.args?.items || []).length} шагов`);
        else if (d.name === 'finish') console.log('  ✓ итог');
        else console.log(`  ⚙ ${d.name}: ${String(d.args?.path || d.args?.query || '').slice(0, 100)}`);
        break;
      case 'tool_result':
        if (!d.ok) console.log(`    ✗ ${String(d.output || '').split('\n')[0].slice(0, 160)}`);
        else if (d.name === 'bash') {
          const line = String(d.output || '').split('\n').slice(1, 3).join(' ').slice(0, 160);
          if (line.trim()) console.log(`    ${line}`);
        }
        break;
      case 'notice':
        console.log(`  · ${d.text}`);
        break;
      case 'approval_request':
        console.log(`  ⚠ нужно разрешение на ${d.name} (CLI его не даёт — включите полную автономию или решайте в интерфейсе)`);
        runner.resolveApproval(task.id, d.id, false);
        break;
      case 'error':
        console.log(`\n✗ сбой: ${d.message}`);
        break;
      default:
        break;
    }
  });

  runner.enqueue(task.id);

  const terminal = ['done', 'failed', 'cancelled', 'paused', 'interrupted'];
  for (;;) {
    await new Promise((r) => setTimeout(r, 500));
    const t = db.getTask(task.id);
    if (terminal.includes(t.status)) {
      const fresh = db.getTask(task.id);
      console.log(`\n▸ ${statusRu[fresh.status] || fresh.status} · шагов ${fresh.steps} · ${money(fresh.cost)}`);
      if (fresh.summary) console.log(`\n${fresh.summary}\n`);
      if (fresh.error) console.error(fresh.error);
      process.exit(fresh.status === 'done' ? 0 : 1);
    }
  }
}

function list() {
  const tasks = db.listTasks(50);
  if (!tasks.length) {
    console.log('Задач нет.');
    return;
  }
  for (const t of tasks) {
    console.log(
      `${t.id}  ${(statusRu[t.status] || t.status).padEnd(12)} ${String(t.steps).padStart(3)} ш.  ${money(t.cost).padStart(9)}  ${t.title.slice(0, 70)}`,
    );
  }
}

function show(id) {
  const t = db.getTask(id);
  if (!t) {
    console.error('Нет такой задачи');
    process.exit(1);
  }
  console.log(`\n${t.title}\n${'-'.repeat(60)}`);
  console.log(`состояние: ${statusRu[t.status] || t.status}`);
  console.log(`папка:     ${t.workspace}`);
  console.log(`модель:    ${t.model}`);
  console.log(`шагов:     ${t.steps} / ${t.max_steps}`);
  console.log(`расход:    ${money(t.cost)} · токенов ${t.tokens_in + t.tokens_out}`);
  if (t.summary) console.log(`\nитог:\n${t.summary}`);
  if (t.error) console.log(`\nошибка:\n${t.error}`);
  console.log('\nжурнал:');
  for (const e of db.eventsAfter(id, 0)) {
    const d = e.data || {};
    if (e.type === 'tool_call') console.log(`  ⚙ ${d.name} ${JSON.stringify(d.args || {}).slice(0, 120)}`);
    else if (e.type === 'tool_result') console.log(`     ${d.ok ? 'ok' : 'ошибка'} ${String(d.output || '').split('\n')[0].slice(0, 140)}`);
    else if (e.type === 'assistant') console.log(`\n  ${String(d.text || '').trim()}\n`);
    else if (e.type === 'finish') console.log(`\n  ИТОГ: ${String(d.summary || '').trim()}\n`);
    else if (e.type === 'notice' || e.type === 'error') console.log(`  · ${d.text || d.message}`);
  }
}

if (cmd === 'run') await runTask();
else if (cmd === 'list') list();
else if (cmd === 'show') show(argv[1]);
else usage();
