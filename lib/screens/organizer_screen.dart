// «Штаб организатора» — единственное место, где меняются данные гонки.
//
// Зачем: в поле телефон держит судья, а не организатор. Раньше добавить
// команду, поправить КП, распределить участников или очистить журнал можно
// было с любого экрана — одно неверное нажатие стирало работу. Теперь всё это
// за PIN: списки в поле только смотрят, а меняет их штаб.
import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'directories_screen.dart';
import 'organizer_gate.dart';
import 'people_screen.dart';
import 'race_setup_screen.dart';

/// Открыть штаб организатора: спросить PIN (если ещё не входили) и показать
/// экран. Возвращает true, если доступ был открыт.
Future<bool> openOrganizerArea(BuildContext context, AppState state) async {
  final unlocked = await askOrganizerPin(context, state);
  if (!unlocked || !context.mounted) return unlocked;
  await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => OrganizerScreen(state: state)));
  return true;
}

class OrganizerScreen extends StatelessWidget {
  const OrganizerScreen({super.key, required this.state});

  final AppState state;

  Future<void> _confirm(BuildContext context, String title, String body,
      Future<void> Function() action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Да')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await action();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(const SnackBar(content: Text('Готово')));
  }

  Future<void> _backup(BuildContext context) async {
    final err = await state.backupVisitsNow();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
          SnackBar(content: Text(err ?? 'Бэкап ведомости записан в базу')));
  }

  Future<void> _restore(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Восстановить ведомость?'),
        content: const Text('Текущие отметки, сходы и статусы будут заменены '
            'последней копией из базы.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Восстановить')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final err = await state.restoreVisitsBackup();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
          SnackBar(content: Text(err ?? 'Ведомость восстановлена из бэкапа')));
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final unlocked = state.organizerUnlocked;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Штаб организатора'),
            actions: [
              if (unlocked)
                IconButton(
                  tooltip: 'Заблокировать доступ',
                  onPressed: () {
                    state.lockOrganizer();
                    Navigator.of(context).pop();
                  },
                  icon: const Icon(Icons.lock_outline),
                ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              if (!unlocked) ..._locked(context) else ..._unlocked(context),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _locked(BuildContext context) => [
        Card(
          color: Colors.orange.shade50,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(Icons.lock_outline, color: Colors.orange.shade900),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('Доступ только у организатора',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ]),
                const SizedBox(height: 6),
                const Text(
                  'Здесь настраивается гонка и меняются справочники: команды, '
                  'КП, участники, журнал и ведомость. В поле эти кнопки не '
                  'нужны — их видит только штаб после ввода PIN.',
                  style: TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: () async {
                    await askOrganizerPin(context, state);
                  },
                  icon: const Icon(Icons.lock_open, size: 18),
                  label: const Text('Ввести PIN'),
                ),
              ],
            ),
          ),
        ),
      ];

  List<Widget> _unlocked(BuildContext context) => [
        // ─────────── гонка ───────────
        Card(
          color: Colors.teal.shade50,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(Icons.flag, color: Colors.teal.shade800),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('Гонка',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ]),
                const SizedBox(height: 4),
                Text('Название: «${state.raceTitle}»',
                    style: const TextStyle(fontSize: 12.5)),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => RaceSetupScreen(state: state))),
                    icon: const Icon(Icons.tune, size: 18),
                    label: const Text('Настройка гонки: название и PIN'),
                  ),
                ),
              ],
            ),
          ),
        ),

        // ─────────── справочники ───────────
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Icon(Icons.list_alt, color: Color(0xFF0E4A7A)),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('Команды и КП',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ]),
                const SizedBox(height: 4),
                Text('В списке ${state.teams.length} команд, '
                    '${state.checkpoints.length} КП',
                    style: const TextStyle(fontSize: 12.5)),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => DirectoriesScreen(state: state))),
                    icon: const Icon(Icons.edit_note, size: 18),
                    label: const Text('Добавить или изменить команду/КП'),
                  ),
                ),
              ],
            ),
          ),
        ),

        // ─────────── участники ───────────
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Icon(Icons.groups, color: Color(0xFF0E4A7A)),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('Участники',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ]),
                const SizedBox(height: 4),
                Text('В списке ${state.people.length} человек',
                    style: const TextStyle(fontSize: 12.5)),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => PeopleScreen(state: state))),
                    icon: const Icon(Icons.person_add_alt, size: 18),
                    label: const Text('Добавить и распределить участников'),
                  ),
                ),
              ],
            ),
          ),
        ),

        // ─────────── журнал и ведомость ───────────
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Icon(Icons.receipt_long, color: Color(0xFF0E4A7A)),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('Журнал и ведомость',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ]),
                const SizedBox(height: 6),
                Text(
                  'Строк в журнале: ${state.logEntries.length}. '
                  'Ведомость: ${state.teams.fold<int>(0, (a, t) => a + t.visits.length)} отметок.',
                  style: const TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _confirm(
                      context,
                      'Очистить журнал?',
                      'Записи о приходах, уходах, SOS и ошибках связи будут '
                          'удалены с этого телефона. Сами отметки в ведомости '
                          'остаются.',
                      () async => state.clearLog(),
                    ),
                    icon: const Icon(Icons.clear_all, size: 18),
                    label: const Text('Очистить журнал'),
                  ),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _backup(context),
                      icon: const Icon(Icons.save_alt, size: 18),
                      label: const Text('Бэкап'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _restore(context),
                      icon: const Icon(Icons.settings_backup_restore, size: 18),
                      label: const Text('Восстановить'),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    onPressed: () => _confirm(
                      context,
                      'Сбросить команды и КП?',
                      'Справочники вернутся к официальному списку ТОКЕ-2026. '
                          'Ваши правки будут потеряны.',
                      () => state.resetDirectories(),
                    ),
                    icon: const Icon(Icons.restore, size: 18),
                    label: const Text('Сбросить команды и КП к официальным'),
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 6),
        Text(
          'PIN организатора: ${state.raceProfile.organizerPin.replaceAll(RegExp(r"."), "•")}. '
          'Меняется в «Настройке гонки». В поле судья видит только просмотр.',
          style: TextStyle(fontSize: 11, color: Colors.blueGrey.shade700),
        ),
      ];
}
