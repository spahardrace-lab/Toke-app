// Команды и КП: списки и правка.
//
// Экран открыт всем, кто держит телефон: в поле полезно посмотреть состав и
// КП. Но добавлять и менять может только организатор — иначе на трассе
// находится «лишняя» команда или удаляется нужный КП.
import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'cp_editor.dart';
import 'organizer_gate.dart';
import 'team_editor.dart';

class DirectoriesScreen extends StatefulWidget {
  const DirectoriesScreen({super.key, required this.state, this.initialSeg = 0});

  final AppState state;

  /// 0 — команды, 1 — КП.
  final int initialSeg;

  @override
  State<DirectoriesScreen> createState() => _DirectoriesScreenState();
}

class _DirectoriesScreenState extends State<DirectoriesScreen> {
  late int seg = widget.initialSeg;

  Future<void> _edit([String? teamId]) async {
    if (!await requireOrganizer(context, widget.state)) return;
    if (!mounted) return;
    await showTeamEditor(context, widget.state, teamId);
  }

  Future<void> _editCp([int? cpId]) async {
    if (!await requireOrganizer(context, widget.state)) return;
    if (!mounted) return;
    await showCpEditor(context, widget.state, cpId);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return AnimatedBuilder(
      animation: state,
      builder: (_, __) {
        final unlocked = state.organizerUnlocked;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Команды и КП'),
            actions: [
              if (unlocked)
                IconButton(
                  tooltip: 'Заблокировать доступ',
                  onPressed: () => state.lockOrganizer(),
                  icon: const Icon(Icons.lock_outline),
                ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              if (!unlocked)
                Card(
                  color: Colors.orange.shade50,
                  child: ListTile(
                    leading: Icon(Icons.lock_outline,
                        color: Colors.orange.shade900),
                    title: const Text('Только просмотр',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: const Text(
                        'Добавлять и менять команды и КП может организатор.'),
                    trailing: TextButton(
                      onPressed: () async {
                        await askOrganizerPin(context, state);
                      },
                      child: const Text('PIN'),
                    ),
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: 0, label: Text('Команды')),
                        ButtonSegment(value: 1, label: Text('КП')),
                      ],
                      selected: {seg},
                      onSelectionChanged: (s) => setState(() => seg = s.first),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (seg == 0) ...[
                if (unlocked)
                  ElevatedButton.icon(
                    onPressed: () => _edit(),
                    icon: const Icon(Icons.person_add),
                    label: const Text('Добавить команду'),
                  ),
                const SizedBox(height: 8),
                for (final t in state.teams)
                  Card(
                    child: ListTile(
                      leading:
                          CircleAvatar(backgroundColor: Color(t.colorValue)),
                      title: Text(t.title,
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text('код: ${t.id}\n'
                          '${state.kmFor(t)} км • ${state.statusLabel(t)}'),
                      isThreeLine: true,
                      trailing: Icon(unlocked ? Icons.edit : Icons.lock_outline,
                          size: unlocked ? 22 : 18),
                      onTap: () => _edit(t.id),
                    ),
                  ),
                if (state.teams.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('Список команд пуст — организатор может '
                        'добавить команду.',
                        textAlign: TextAlign.center),
                  ),
              ] else ...[
                if (unlocked)
                  ElevatedButton.icon(
                    onPressed: () => _editCp(),
                    icon: const Icon(Icons.add_location_alt),
                    label: const Text('Добавить КП'),
                  ),
                const SizedBox(height: 8),
                for (final c in state.checkpoints)
                  Card(
                    child: ListTile(
                      leading: CircleAvatar(
                          backgroundColor:
                              c.serviced ? Colors.green : Colors.lightBlue,
                          child: Text('${c.id}',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold))),
                      title: Text(c.name),
                      subtitle: Text('${c.km} км • остановка ${c.stopMin} мин\n'
                          '${c.lat.toStringAsFixed(5)}, '
                          '${c.lng.toStringAsFixed(5)}'),
                      isThreeLine: true,
                      trailing: Icon(unlocked ? Icons.edit : Icons.lock_outline,
                          size: unlocked ? 22 : 18),
                      onTap: () => _editCp(c.id),
                    ),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }
}
