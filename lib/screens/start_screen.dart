import 'package:flutter/material.dart';
import '../state/app_state.dart';

/// «Старт команд»: объявление общего старта и отметка выхода каждой команды.
///
/// Кнопка «Стартовала» активна ВСЕГДА — раньше она была мёртвой, пока штаб
/// не объявит общий старт. Рамки времени (если включены) считает состояние
/// по московским часам, а не кнопка.
class StartScreen extends StatelessWidget {
  final AppState state;
  const StartScreen({super.key, required this.state});

  Future<void> _mark(BuildContext context, String teamId) async {
    final ok = await state.markTeamStarted(teamId);
    if (!context.mounted) return;
    final msg = ok
        ? (state.scheduleEnabled
            ? 'Команда стартовала в течение 30-минутного окна'
            : 'Старт записан')
        : (state.lastSyncStatus ?? 'Не удалось записать старт.');
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        duration: const Duration(seconds: 3),
      ));
  }

  Future<void> _correctStart(BuildContext context, String teamId) async {
    final ctrl = TextEditingController();
    var nowMode = false;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Поправить время старта'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Время старта: ${state.teamStartLabel(teamId)}',
                style:
                    const TextStyle(fontSize: 12.5, color: Colors.black54),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: ctrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Время',
                  hintText: '14:35 или 15.12 14:35',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 6, children: [
                ChoiceChip(
                  label: const Text('Время: сейчас'),
                  selected: nowMode,
                  onSelected: (_) => setDialogState(() {
                    nowMode = true;
                    ctrl.text = state.liveClockLabel;
                  }),
                ),
                ChoiceChip(
                  label: const Text('Время: вручную'),
                  selected: !nowMode,
                  onSelected: (_) => setDialogState(() => nowMode = false),
                ),
              ]),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Отмена')),
            ElevatedButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Сохранить')),
          ],
        ),
      ),
    );
    final raw = ctrl.text;
    ctrl.dispose();
    if (saved != true || !context.mounted) return;
    if (raw.trim().isEmpty) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('Время не изменено.')));
      return;
    }
    final err = await state.correctTeamStart(teamId, raw.trim());
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(err ?? 'Время записано: ${raw.trim()}'),
        duration: const Duration(seconds: 3),
      ));
  }

  Future<void> _declare(BuildContext context) async {
    final ok = await state.startRace();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(ok
            ? 'Общий старт объявлен — окно выхода открыто'
            : 'Старт уже объявлен или нет прав'),
        duration: const Duration(seconds: 3),
      ));
  }

  String _windowText() {
    if (!state.scheduleEnabled) return 'Рамки времени выключены';
    if (state.startWindowNotYetOpen) {
      return 'Старт ещё не открыт: откроется в ${state.startOpenLabel}';
    }
    if (state.startWindowClosed) {
      return 'Старт закрыт в ${state.startCloseLabel}';
    }
    return 'Старт открыт до ${state.startCloseLabel} (МСК)';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (_, __) {
        final teams = [...state.teams]
          ..sort((a, b) => a.startNumber.compareTo(b.startNumber));
        return Scaffold(
          appBar: AppBar(title: const Text('Старт команд')),
          body: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              Card(
                child: ListTile(
                  title: Text(state.raceStarted
                      ? 'Общий старт объявлен: ${state.raceStartLabel}'
                      : 'Общий старт ещё не объявлен'),
                  subtitle: Text(_windowText()),
                  trailing: FilledButton(
                    onPressed:
                        state.raceStarted ? null : () => _declare(context),
                    child: const Text('Объявить старт'),
                  ),
                ),
              ),
              Card(
                child: ListTile(
                  dense: true,
                  title: Text(
                    'Уже стартовали: '
                    '${teams.where((t) => state.teamHasStarted(t.id)).length}'
                    ' · Ещё не стартовали: '
                    '${teams.where((t) => !state.teamHasStarted(t.id)).length}',
                    style: const TextStyle(fontSize: 13.5),
                  ),
                  subtitle: state.raceStarted && !state.startWindowClosed
                      ? Text(
                          'Не стартовавшие к ${state.startCloseLabel}: '
                          '${teams.where((t) => !state.teamHasStarted(t.id)).map((t) => t.title).join(', ')}',
                          style: const TextStyle(fontSize: 12.5),
                        )
                      : null,
                ),
              ),
              if (!state.movementAllowed)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                  child: Text(
                    'Вне рамок движения ${state.moveWindowLabel} — отметки '
                    'прихода/ухода не ставятся.',
                    style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                  ),
                ),
              const SizedBox(height: 4),
              for (final t in teams)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    child: Row(children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t.title,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 15),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              state.teamHasStarted(t.id)
                                  ? 'Старт: ${state.teamStartLabel(t.id)}'
                                  : t.status,
                              style: const TextStyle(fontSize: 12.5),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onLongPress: () => _correctStart(context, t.id),
                        child: FilledButton(
                          onPressed: () => _mark(context, t.id),
                          child: const Text('Стартовала'),
                        ),
                      ),
                    ]),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
