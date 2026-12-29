import { spawn } from 'node:child_process';
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';

const IGNORE_DIRS = new Set([
  'node_modules', '.git', '.dart_tool', 'build', 'dist', 'out', 'target', '.venv', 'venv',
  '__pycache__', '.next', '.nuxt', '.idea', 'coverage', '.gradle', '.cache',
]);

const MAX_OUTPUT = 24000;
const HEAD = 16000;

export class ToolError extends Error {}

/** Головы и хвост вместо «обрезано на середине»: видно и начало ошибки, и итог. */
export function clip(text, limit = MAX_OUTPUT) {
  const s = String(text ?? '');
  if (s.length <= limit) return s;
  const tail = Math.min(6000, Math.floor(limit / 4));
  return `${s.slice(0, limit - tail)}\n\n… [обрезано ${s.length - limit} символов] …\n\n${s.slice(-tail)}`;
}

function inside(workspace, p) {
  const abs = path.resolve(workspace, p || '.');
  const root = path.resolve(workspace);
  if (abs !== root && !abs.startsWith(root + path.sep)) {
    throw new ToolError(`Путь вне рабочей папки: ${p}. Работать можно только внутри ${root}.`);
  }
  return abs;
}

function cleanEnv() {
  const out = { ...process.env };
  delete out.OPENROUTER_API_KEY;
  delete out.ARTEL_TOKEN;
  out.GIT_PAGER = 'cat';
  out.PAGER = 'cat';
  out.TERM = 'dumb';
  out.CI = '1';
  return out;
}

export function exec(cmd, args, { cwd, timeoutMs = 120000, signal } = {}) {
  return new Promise((resolve) => {
    const child = spawn(cmd, args, { cwd, env: cleanEnv(), detached: true, stdio: ['ignore', 'pipe', 'pipe'] });
    let out = '';
    let err = '';
    let killed = false;
    const append = (buf, isErr) => {
      const s = buf.toString();
      if (isErr) err += s;
      else out += s;
      if (out.length + err.length > 400000) {
        out = clip(out, 200000);
        err = clip(err, 100000);
      }
    };
    child.stdout.on('data', (b) => append(b, false));
    child.stderr.on('data', (b) => append(b, true));

    const kill = () => {
      killed = true;
      try {
        process.kill(-child.pid, 'SIGKILL');
      } catch {
        try { child.kill('SIGKILL'); } catch { /* уже мёртв */ }
      }
    };
    const timer = setTimeout(kill, Math.max(1000, Math.min(timeoutMs, 30 * 60 * 1000)));
    const onAbort = () => kill();
    signal?.addEventListener('abort', onAbort, { once: true });

    child.on('error', (e) => {
      clearTimeout(timer);
      signal?.removeEventListener('abort', onAbort);
      resolve({ code: -1, out, err: `${err}\n${e.message}`, killed: false });
    });
    child.on('close', (code) => {
      clearTimeout(timer);
      signal?.removeEventListener('abort', onAbort);
      resolve({ code: code ?? -1, out, err, killed });
    });
  });
}

async function walk(dir, { depth, pattern, base }) {
  const results = [];
  const stack = [{ dir, level: 0 }];
  while (stack.length) {
    const { dir: d, level } = stack.pop();
    let entries = [];
    try {
      entries = await fsp.readdir(d, { withFileTypes: true });
    } catch {
      continue;
    }
    entries.sort((a, b) => a.name.localeCompare(b.name));
    for (const e of entries) {
      const abs = path.join(d, e.name);
      const rel = path.relative(base, abs) || '.';
      if (e.isDirectory()) {
        if (IGNORE_DIRS.has(e.name)) continue;
        results.push(`${rel}/`);
        if (level + 1 < depth) stack.push({ dir: abs, level: level + 1 });
      } else {
        if (pattern && !new RegExp(pattern).test(e.name)) continue;
        results.push(rel);
      }
      if (results.length > 4000) return results;
    }
  }
  return results;
}

// ── описания для модели ─────────────────────────────────────────────────────

export const toolDefs = [
  {
    type: 'function',
    function: {
      name: 'todo',
      description:
        'План работы: список шагов со статусами. Вызывай в начале задачи и обновляй по ходу. Это твоя память о том, что ещё не сделано.',
      parameters: {
        type: 'object',
        properties: {
          items: {
            type: 'array',
            items: {
              type: 'object',
              properties: {
                text: { type: 'string' },
                status: { type: 'string', enum: ['todo', 'doing', 'done', 'failed'] },
              },
              required: ['text', 'status'],
            },
          },
        },
        required: ['items'],
      },
    },
  },
  {
    type: 'function',
    function: {
      name: 'bash',
      description:
        'Выполнить команду оболочки в рабочей папке. Для сборок, тестов, git, поиска, установки пакетов, долгих операций. Возвращает код выхода, stdout и stderr.',
      parameters: {
        type: 'object',
        properties: {
          command: { type: 'string', description: 'Команда целиком, можно с пайпами и &&' },
          timeout_ms: { type: 'integer', description: 'Таймаут, по умолчанию 120000' },
        },
        required: ['command'],
      },
    },
  },
  {
    type: 'function',
    function: {
      name: 'read_file',
      description: 'Прочитать файл. Для больших файлов используй offset и limit (строки).',
      parameters: {
        type: 'object',
        properties: {
          path: { type: 'string' },
          offset: { type: 'integer', description: 'Первая строка, с 1' },
          limit: { type: 'integer', description: 'Сколько строк, по умолчанию 2000' },
        },
        required: ['path'],
      },
    },
  },
  {
    type: 'function',
    function: {
      name: 'write_file',
      description: 'Создать файл или перезаписать целиком. Родительские папки создаются сами.',
      parameters: {
        type: 'object',
        properties: { path: { type: 'string' }, content: { type: 'string' } },
        required: ['path', 'content'],
      },
    },
  },
  {
    type: 'function',
    function: {
      name: 'edit_file',
      description:
        'Точечная правка: заменить old_text на new_text. old_text должен встречаться в файле ровно один раз (иначе получишь ошибку — добавь контекста).',
      parameters: {
        type: 'object',
        properties: {
          path: { type: 'string' },
          old_text: { type: 'string' },
          new_text: { type: 'string' },
          replace_all: { type: 'boolean' },
        },
        required: ['path', 'old_text', 'new_text'],
      },
    },
  },
  {
    type: 'function',
    function: {
      name: 'list_files',
      description: 'Показать дерево файлов рабочей папки (служебные каталоги пропускаются).',
      parameters: {
        type: 'object',
        properties: {
          path: { type: 'string', description: 'Подпапка, по умолчанию корень' },
          depth: { type: 'integer', description: 'Глубина, по умолчанию 2' },
          pattern: { type: 'string', description: 'Регулярное выражение по имени файла' },
        },
      },
    },
  },
  {
    type: 'function',
    function: {
      name: 'grep',
      description: 'Поиск по содержимому файлов (ripgrep). Возвращает строки вида путь:номер:текст.',
      parameters: {
        type: 'object',
        properties: {
          query: { type: 'string' },
          path: { type: 'string', description: 'Файл или папка, по умолчанию корень' },
          ignore_case: { type: 'boolean' },
          max_results: { type: 'integer', description: 'По умолчанию 200' },
        },
        required: ['query'],
      },
    },
  },
  {
    type: 'function',
    function: {
      name: 'git',
      description: 'Git в рабочей папке. Передавай аргументы массивом: ["status","--short"], ["diff"], ["add","-A"], ["commit","-m","..."].',
      parameters: {
        type: 'object',
        properties: { args: { type: 'array', items: { type: 'string' } } },
        required: ['args'],
      },
    },
  },
  {
    type: 'function',
    function: {
      name: 'finish',
      description:
        'Задача выполнена. Вызывай только когда результат достигнут и проверен. В summary — что сделано, где результат, что проверено и что осталось за рамками.',
      parameters: {
        type: 'object',
        properties: {
          summary: { type: 'string' },
          followups: { type: 'array', items: { type: 'string' } },
        },
        required: ['summary'],
      },
    },
  },
];

const GIT_ALLOWED = new Set([
  'status', 'diff', 'log', 'show', 'add', 'commit', 'branch', 'switch', 'checkout',
  'stash', 'init', 'remote', 'push', 'pull', 'fetch', 'restore', 'rev-parse', 'ls-files', 'tag',
]);

// ── исполнение ──────────────────────────────────────────────────────────────

export async function runTool(name, args, ctx) {
  const { workspace, signal, onProgress } = ctx;
  const ws = path.resolve(workspace);
  switch (name) {
    case 'todo': {
      const items = (args.items || []).map((i) => ({ text: String(i.text), status: i.status || 'todo' }));
      ctx.onPlan?.(items);
      const left = items.filter((i) => i.status !== 'done');
      return `План сохранён: ${items.length} шагов, не закрыто ${left.length}.`;
    }

    case 'bash': {
      const command = String(args.command || '').trim();
      if (!command) throw new ToolError('Пустая команда');
      const r = await exec('bash', ['-lc', command], {
        cwd: ws,
        timeoutMs: Number(args.timeout_ms) || 120000,
        signal,
      });
      onProgress?.(command);
      const parts = [`exit ${r.code}${r.killed ? ' (прервано по таймауту/остановке)' : ''}`];
      if (r.out.trim()) parts.push(`stdout:\n${clip(r.out)}`);
      if (r.err.trim()) parts.push(`stderr:\n${clip(r.err)}`);
      if (!r.out.trim() && !r.err.trim()) parts.push('(пустой вывод)');
      return parts.join('\n');
    }

    case 'read_file': {
      const abs = inside(ws, args.path);
      const st = await fsp.stat(abs).catch(() => null);
      if (!st) throw new ToolError(`Файла нет: ${args.path}`);
      if (st.isDirectory()) throw new ToolError(`${args.path} — это папка, используй list_files`);
      const text = await fsp.readFile(abs, 'utf8');
      const lines = text.split('\n');
      const offset = Math.max(1, Number(args.offset) || 1);
      const limit = Math.max(1, Number(args.limit) || 2000);
      const slice = lines.slice(offset - 1, offset - 1 + limit);
      const numbered = slice.map((l, i) => `${offset + i}\t${l}`).join('\n');
      const tail =
        offset - 1 + limit < lines.length ? `\n… всего строк ${lines.length}, показаны ${offset}–${offset + slice.length - 1}` : '';
      return clip(numbered + tail, 60000);
    }

    case 'write_file': {
      const abs = inside(ws, args.path);
      await fsp.mkdir(path.dirname(abs), { recursive: true });
      const content = String(args.content ?? '');
      await fsp.writeFile(abs, content, 'utf8');
      return `Записано ${content.length} символов в ${path.relative(ws, abs) || args.path}`;
    }

    case 'edit_file': {
      const abs = inside(ws, args.path);
      const text = await fsp.readFile(abs, 'utf8').catch(() => {
        throw new ToolError(`Файла нет: ${args.path}`);
      });
      const oldText = String(args.old_text ?? '');
      if (!oldText) throw new ToolError('old_text пуст');
      const count = text.split(oldText).length - 1;
      if (count === 0) throw new ToolError('old_text не найден в файле. Прочитай файл заново и возьми точный фрагмент.');
      if (count > 1 && !args.replace_all) {
        throw new ToolError(`old_text встречается ${count} раз. Добавь контекста или поставь replace_all=true.`);
      }
      const next = args.replace_all ? text.split(oldText).join(String(args.new_text ?? '')) : text.replace(oldText, String(args.new_text ?? ''));
      await fsp.writeFile(abs, next, 'utf8');
      return `Правка внесена в ${path.relative(ws, abs)} (совпадений: ${count})`;
    }

    case 'list_files': {
      const abs = inside(ws, args.path || '.');
      const depth = Math.max(1, Math.min(Number(args.depth) || 2, 6));
      const list = await walk(abs, { depth, pattern: args.pattern, base: abs });
      return clip(list.join('\n') || '(пусто)');
    }

    case 'grep': {
      const abs = inside(ws, args.path || '.');
      const max = Math.max(1, Math.min(Number(args.max_results) || 200, 1000));
      const rgArgs = ['-n', '--no-heading', '--color', 'never', '--max-count', '20'];
      if (args.ignore_case) rgArgs.push('-i');
      rgArgs.push('-e', String(args.query), abs);
      const r = await exec('rg', rgArgs, { cwd: ws, timeoutMs: 60000, signal });
      if (r.code === -1 && /no such file/i.test(r.err)) {
        // ripgrep нет — ищем на JS
        return fallbackGrep(abs, ws, String(args.query), Boolean(args.ignore_case), max);
      }
      const out = r.out.trim() ? clip(r.out.split('\n').slice(0, max).join('\n')) : '(совпадений нет)';
      return r.code <= 1 ? out : `${out}\n${clip(r.err)}`;
    }

    case 'git': {
      const gitArgs = Array.isArray(args.args) ? args.args.map(String) : [];
      if (!gitArgs.length) throw new ToolError('Нужны аргументы git');
      if (!GIT_ALLOWED.has(gitArgs[0])) {
        throw new ToolError(`Подкоманда «${gitArgs[0]}» не разрешена. Доступно: ${[...GIT_ALLOWED].join(', ')}`);
      }
      const r = await exec('git', ['-C', ws, ...gitArgs], { cwd: ws, timeoutMs: 120000, signal });
      const parts = [`exit ${r.code}`];
      if (r.out.trim()) parts.push(clip(r.out));
      if (r.err.trim()) parts.push(`stderr:\n${clip(r.err)}`);
      return parts.join('\n');
    }

    case 'finish':
      return String(args.summary || 'Готово');

    default:
      throw new ToolError(`Неизвестный инструмент: ${name}`);
  }
}

async function fallbackGrep(abs, ws, query, ignoreCase, max) {
  const re = new RegExp(query, ignoreCase ? 'i' : '');
  const files = await walk(abs, { depth: 8, base: abs });
  const hits = [];
  for (const rel of files) {
    if (rel.endsWith('/')) continue;
    const full = path.join(abs, rel);
    let text = '';
    try {
      text = await fsp.readFile(full, 'utf8');
    } catch {
      continue;
    }
    const lines = text.split('\n');
    for (let i = 0; i < lines.length; i++) {
      if (re.test(lines[i])) hits.push(`${path.relative(ws, full)}:${i + 1}:${lines[i].slice(0, 400)}`);
      if (hits.length >= max) return hits.join('\n');
    }
  }
  return hits.length ? hits.join('\n') : '(совпадений нет)';
}

/** Короткая справка о папке для первого шага: что внутри и какая ветка. Экономит агенту шаг. */
export async function workspaceBrief(workspace) {
  const ws = path.resolve(workspace);
  const entries = await walk(ws, { depth: 1, base: ws }).catch(() => []);
  const top = entries.slice(0, 60).join('\n');
  const git = await exec('git', ['-C', ws, 'status', '--short', '--branch'], { cwd: ws, timeoutMs: 8000 });
  const gitLine = git.code === 0 ? git.out.split('\n')[0].trim() : 'не git-репозиторий';
  return clip(`git: ${gitLine}\nсодержимое:\n${top || '(папка пуста)'}`, 2500);
}

/** Файлы-инструкции проекта, если человек их положил: правила важнее общих привычек агента. */
export function projectRules(workspace) {
  for (const name of ['ARTEL.md', 'AGENTS.md', 'CLAUDE.md', '.artel/rules.md']) {
    const file = path.join(workspace, name);
    try {
      if (fs.statSync(file).isFile()) {
        return { name, text: clip(fs.readFileSync(file, 'utf8'), 8000) };
      }
    } catch {
      /* нет файла — идём дальше */
    }
  }
  return null;
}

export function workspaceExists(p) {
  try {
    return fs.statSync(p).isDirectory();
  } catch {
    return false;
  }
}
