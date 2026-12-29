import fs from 'node:fs';
import path from 'node:path';

const DATA_DIR = process.env.ARTEL_DATA || path.join(process.cwd(), 'data');
export const dataDir = DATA_DIR;
export const configPath = path.join(DATA_DIR, 'config.json');

/** Крошечный парсер .env — без зависимостей. */
function readEnvFile(file) {
  if (!fs.existsSync(file)) return {};
  const out = {};
  for (const raw of fs.readFileSync(file, 'utf8').split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    const eq = line.indexOf('=');
    if (eq < 0) continue;
    const key = line.slice(0, eq).trim();
    let val = line.slice(eq + 1).trim();
    if ((val.startsWith('"') && val.endsWith('"')) || (val.startsWith("'") && val.endsWith("'"))) {
      val = val.slice(1, -1);
    }
    out[key] = val;
  }
  return out;
}

fs.mkdirSync(DATA_DIR, { recursive: true });
const envFile = readEnvFile(path.join(process.cwd(), '.env'));

export const env = { ...envFile, ...process.env };

const defaults = {
  apiKey: env.OPENROUTER_API_KEY || '',
  model: env.ARTEL_MODEL || 'google/gemini-2.5-flash',
  fallbackModels: [],
  workspaces: (env.ARTEL_WORKSPACES || process.cwd())
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean),
  maxParallel: Number(env.ARTEL_MAX_PARALLEL || 2),
  defaultLimits: { maxSteps: 300, maxCostUsd: 3, maxMinutes: 240 },
  reasoning: 'auto',
};

function loadDisk() {
  try {
    return JSON.parse(fs.readFileSync(configPath, 'utf8'));
  } catch {
    return {};
  }
}

const disk = loadDisk();
export const config = {
  ...defaults,
  ...disk,
  // Ключ из окружения важнее файла: env удобнее для сервера, файл — для браузера.
  apiKey: env.OPENROUTER_API_KEY || disk.apiKey || '',
  workspaces: (disk.workspaces?.length ? disk.workspaces : defaults.workspaces).map((p) => path.resolve(p)),
  defaultLimits: { ...defaults.defaultLimits, ...(disk.defaultLimits || {}) },
};

export const token = env.ARTEL_TOKEN || '';

/** Секреты наружу не отдаём: только флаг «ключ есть» и хвост для опознания. */
export function publicConfig() {
  return {
    hasKey: Boolean(config.apiKey),
    keyHint: config.apiKey ? `…${config.apiKey.slice(-4)}` : '',
    keyFromEnv: Boolean(env.OPENROUTER_API_KEY),
    model: config.model,
    fallbackModels: config.fallbackModels || [],
    workspaces: config.workspaces,
    maxParallel: config.maxParallel,
    defaultLimits: config.defaultLimits,
    reasoning: config.reasoning || 'auto',
    node: process.version,
    cwd: process.cwd(),
  };
}

export function saveConfig(patch) {
  const next = { ...loadDisk(), ...patch };
  fs.writeFileSync(configPath, JSON.stringify(next, null, 2), { mode: 0o600 });
  if ('apiKey' in patch) config.apiKey = patch.apiKey || env.OPENROUTER_API_KEY || '';
  if ('model' in patch) config.model = patch.model || defaults.model;
  if ('fallbackModels' in patch) config.fallbackModels = patch.fallbackModels || [];
  if ('workspaces' in patch && Array.isArray(patch.workspaces)) {
    const list = patch.workspaces.map((p) => path.resolve(String(p))).filter(Boolean);
    config.workspaces = list.length ? list : defaults.workspaces;
  }
  if ('maxParallel' in patch) config.maxParallel = Math.max(1, Number(patch.maxParallel) || 1);
  if ('defaultLimits' in patch) config.defaultLimits = { ...config.defaultLimits, ...patch.defaultLimits };
  if ('reasoning' in patch) config.reasoning = patch.reasoning;
  return publicConfig();
}
