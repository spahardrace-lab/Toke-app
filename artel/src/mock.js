/**
 * Офлайн-модель для демонстрации и проверки самого механизма.
 * Интерфейс тот же, что у streamChat, но сценарий зашит:
 * план → файл → запуск → проверка → итог. Никаких ключей и трафика.
 */
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let seq = 0;
const callId = () => `mock_${Date.now().toString(36)}_${seq++}`;

const PLAN_DONE = [
  { text: 'Создать демо-скрипт в рабочей папке', status: 'done' },
  { text: 'Запустить его и увидеть вывод', status: 'done' },
  { text: 'Проверить результат и закрыть задачу', status: 'done' },
];

export async function mockChat({ messages, onDelta, onReasoning, onToolCallDelta, signal }) {
  // Считаем прогон по фактам журнала: что уже сделано — видно по результатам инструментов.
  const doneNames = new Set(messages.filter((m) => m.role === 'tool').map((m) => m.name));
  const ranDemo = messages
    .filter((m) => m.role === 'tool' && m.name === 'bash')
    .some((m) => String(m.content || '').includes('Артель на связи'));
  const phase = doneNames.has('finish')
    ? 'done'
    : !doneNames.has('write_file')
      ? 'plan'
      : !ranDemo
        ? 'run'
        : 'verify';

  const emit = async (text) => {
    for (const chunk of text.match(/.{1,18}/gs) || []) {
      if (signal?.aborted) throw new DOMException('Aborted', 'AbortError');
      onDelta?.(chunk);
      await sleep(10);
    }
  };
  const tool = (name, args) => {
    const c = { id: callId(), type: 'function', function: { name, arguments: JSON.stringify(args) } };
    onToolCallDelta?.(0, c);
    return c;
  };

  let content = '';
  let calls = [];

  if (phase === 'plan') {
    content = 'Раскладываю задачу на шаги и завожу файл.';
    onReasoning?.('Демо-режим без ключа: проверяем механизм — журнал, инструменты, фоновое выполнение.');
    await emit(content);
    calls = [
      tool('todo', {
        items: [
          { text: 'Создать демо-скрипт в рабочей папке', status: 'doing' },
          { text: 'Запустить его и увидеть вывод', status: 'todo' },
          { text: 'Проверить результат и закрыть задачу', status: 'todo' },
        ],
      }),
      tool('write_file', {
        path: 'artel-demo/hello.py',
        content:
          '"""Создано «Артелью» в демо-режиме (без ключа OpenRouter)."""\n' +
          'import sys\n\n\n' +
          'def main() -> int:\n' +
          '    print("Артель на связи: файл создан агентом, а не руками.")\n' +
          '    print("Python", sys.version.split()[0])\n' +
          '    return 0\n\n\n' +
          'if __name__ == "__main__":\n' +
          '    raise SystemExit(main())\n',
      }),
    ];
  } else if (phase === 'run') {
    content = 'Файл на месте — запускаю.';
    await emit(content);
    calls = [tool('bash', { command: 'python3 artel-demo/hello.py' })];
  } else if (phase === 'verify') {
    content = 'Проверяю, что скрипт действительно записан, и закрываю план.';
    await emit(content);
    calls = [
      tool('bash', { command: 'ls -l artel-demo && wc -l artel-demo/hello.py' }),
      tool('todo', { items: PLAN_DONE }),
      tool('finish', {
        summary:
          'Демо-прогон завершён: агент сам создал artel-demo/hello.py, запустил его, увидел вывод и проверил размер файла. Это проверка механизма (план → инструменты → журнал → фоновое выполнение), а не работа модели. Для настоящих задач вставьте ключ OpenRouter.',
        followups: ['Вставить ключ OpenRouter и поставить реальную задачу'],
      }),
    ];
  } else {
    content = 'Готово.';
    await emit(content);
  }

  const usage = {
    prompt_tokens: Math.round(messages.reduce((s, m) => s + String(m.content || '').length, 0) / 4),
    completion_tokens: Math.round((content.length + JSON.stringify(calls).length) / 4),
    total_tokens: 0,
    cost: 0,
  };
  usage.total_tokens = usage.prompt_tokens + usage.completion_tokens;
  return { content, reasoning: '', toolCalls: calls, usage, finishReason: calls.length ? 'tool_calls' : 'stop' };
}
