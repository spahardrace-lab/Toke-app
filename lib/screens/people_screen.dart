import 'package:flutter/material.dart';
import '../state/app_state.dart';
import 'organizer_gate.dart';

/// «Участники гонки»: общий список людей штаба и распределение по командам
/// галочками. Составы — раскрывающиеся списки, чтобы не прокручивать
/// тридцать команд подряд (UI-требование: минимум прокрутки, без потери
/// данных и удобства).
class PeopleScreen extends StatefulWidget {
  final AppState state;
  const PeopleScreen({super.key, required this.state});

  @override
  State<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends State<PeopleScreen> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        duration: const Duration(seconds: 3),
      ));
  }

  Future<void> _add() async {
    if (!await requireOrganizer(context, widget.state)) return;
    if (!mounted) return;
    final name = _ctrl.text.trim();
    if (name.isEmpty) {
      _toast('Введите фамилию и имя участника');
      return;
    }
    final before = widget.state.people.length;
    final person = await widget.state.addPerson(name);
    _ctrl.clear();
    _toast(person.name +
        (widget.state.people.length == before
            ? ' — уже есть в списке'
            : ' — добавлен'));
  }

  Future<void> _toggle(String personId, String teamId, bool inTeam) async {
    if (!await requireOrganizer(context, widget.state)) return;
    if (!mounted) return;
    if (inTeam) {
      // Убрать из команды: состав минус этот человек.
      final team = widget.state.teams
          .where((t) => t.id == teamId)
          .firstOrNull;
      if (team == null) return;
      final ids = team.memberIds.where((id) => id != personId).toSet();
      await widget.state.setTeamMembers(teamId, ids);
    } else {
      await widget.state.assignPersonToTeam(personId, teamId);
    }
  }

  Future<void> _delete(dynamic person) async {
    if (!await requireOrganizer(context, widget.state)) return;
    if (!mounted) return;
    final ok = await widget.state.deletePerson(person.id as String);
    _toast(ok
        ? '${person.name}: удалён из списка'
        : '${person.name}: сначала уберите из команды');
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.state,
      builder: (_, __) {
        final state = widget.state;
        final people = state.people;
        return Scaffold(
          appBar: AppBar(title: const Text('Участники гонки')),
          body: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              if (!state.organizerUnlocked)
                Card(
                  color: Colors.orange.shade50,
                  child: ListTile(
                    leading: Icon(Icons.lock_outline,
                        color: Colors.orange.shade900),
                    title: const Text('Только просмотр',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: const Text(
                        'Добавлять участников и менять составы может '
                        'организатор.'),
                    trailing: TextButton(
                      onPressed: () async {
                        await askOrganizerPin(context, state);
                      },
                      child: const Text('PIN'),
                    ),
                  ),
                )
              else
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(
                        labelText: 'Новый участник',
                        hintText: 'Фамилия Имя',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onSubmitted: (_) => _add(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _add,
                    child: const Text('Добавить'),
                  ),
                ]),
              const SizedBox(height: 8),
              Text(
                'Всего в списке: ${people.length}. Отметьте галочками, '
                'в какой команде человек стартует.',
                style: const TextStyle(fontSize: 12.5, color: Colors.black54),
              ),
              const SizedBox(height: 4),
              for (final team in state.teams)
                Card(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  child: ExpansionTile(
                    initiallyExpanded: false,
                    title: Text(
                      '${team.title} — ${team.memberIds.length} уч.',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 14.5),
                    ),
                    children: [
                      for (final p in people)
                        CheckboxListTile(
                          dense: true,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(p.name),
                          value: team.memberIds.contains(p.id),
                          onChanged: state.organizerUnlocked
                              ? (v) => _toggle(p.id, team.id, v == true)
                              : null,
                        ),
                      if (people.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(8.0),
                          child: Text('Список пуст — добавьте участника сверху.'),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              if (people.isNotEmpty)
                Card(
                  child: ExpansionTile(
                    title: Text('Свободные (не в командах): '
                        '${people.where((p) => state.teamOfPerson(p.id) == null).length}'),
                    children: [
                      for (final p in people
                          .where((p) => state.teamOfPerson(p.id) == null))
                        ListTile(
                          dense: true,
                          title: Text(p.name),
                          trailing: state.organizerUnlocked
                              ? IconButton(
                                  tooltip: 'Удалить',
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () => _delete(p),
                                )
                              : const Icon(Icons.lock_outline, size: 18),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
