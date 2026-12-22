import 'package:flutter/material.dart';

import '../models/models.dart';
import '../state/app_state.dart';

/// Что уже стоит у команды на выбранном КП — для быстрой ориентировки.
enum TeamPickMark { none, arrived, both }

/// Строка списка команд для выбора (судья / штаб).
///
/// Почему не выпадающий список: команд около 30, и на первых КП они приходят
/// почти одновременно. В выпадающем списке видно 6–7 строк, приходится
/// прокручивать и вчитываться в длинные подписи — пока ищешь одну команду,
/// подходят ещё три. Здесь список во весь экран, с поиском по номеру и
/// названию, и с отметками «уже отмечена / обе отметки стоят».
class TeamPickerSheet extends StatefulWidget {
  final AppState state;
  /// КП, по которому показываем отметки (чтобы видеть, кто уже отмечен).
  final int cpId;
  final String? selectedId;
  const TeamPickerSheet({
    super.key,
    required this.state,
    required this.cpId,
    this.selectedId,
  });

  @override
  State<TeamPickerSheet> createState() => _TeamPickerSheetState();
}

class _TeamPickerSheetState extends State<TeamPickerSheet> {
  String _query = '';

  List<Team> _filtered(List<Team> all) {
    final q = _query.trim().toLowerCase();
    final list = q.isEmpty
        ? List<Team>.from(all)
        : all.where((t) {
            final num = t.startNumber.toString();
            return t.title.toLowerCase().contains(q) ||
                num == q ||
                num.startsWith(q) ||
                t.id.toLowerCase().contains(q);
          }).toList();
    // Сортировка по номеру: на КП удобно искать «двенадцатую», а не по алфавиту.
    list.sort((a, b) {
      final an = a.startNumber, bn = b.startNumber;
      if (an != bn) {
        if (an == 0) return 1;
        if (bn == 0) return -1;
        return an.compareTo(bn);
      }
      return a.title.compareTo(b.title);
    });
    return list;
  }

  TeamPickMark _mark(Team t) {
    final visit = t.visits.where((v) => v.cpId == widget.cpId).toList();
    if (visit.isEmpty) return TeamPickMark.none;
    final v = visit.first;
    if (v.arrival == null) return TeamPickMark.none;
    return v.departure == null ? TeamPickMark.arrived : TeamPickMark.both;
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (ctx, scrollCtrl) {
        final all = state.teams;
        final list = _filtered(all);
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
              child: Row(children: [
                Expanded(
                  child: Text('Выбор команды (${all.length})',
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold)),
                ),
                IconButton(
                  tooltip: 'Закрыть',
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                autofocus: false,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Номер или название команды',
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () => setState(() => _query = ''),
                        ),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: list.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('Ничего не найдено — проверьте номер.',
                            style: TextStyle(color: Colors.black54)),
                      ),
                    )
                  : ListView.builder(
                      controller: scrollCtrl,
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final t = list[i];
                        final mark = _mark(t);
                        final selected = t.id == widget.selectedId;
                        return ListTile(
                          dense: true,
                          selected: selected,
                          leading: CircleAvatar(
                            radius: 16,
                            backgroundColor: Color(t.colorValue),
                            child: Text(
                              t.startNumber == 0 ? '—' : '${t.startNumber}',
                              style: const TextStyle(
                                  fontSize: 12,
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold),
                            ),
                          ),
                          title: Text(t.title,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(
                            '${state.kmFor(t)} км • ${state.statusLabel(t)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          trailing: mark == TeamPickMark.none
                              ? null
                              : Icon(
                                  mark == TeamPickMark.both
                                      ? Icons.done_all
                                      : Icons.login,
                                  size: 18,
                                  color: mark == TeamPickMark.both
                                      ? Colors.green.shade700
                                      : Colors.blueGrey.shade600,
                                ),
                          onTap: () => Navigator.pop(ctx, t.id),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// Открыть выбор команды и вернуть её id (или null, если закрыли).
Future<String?> showTeamPicker(
  BuildContext context,
  AppState state, {
  required int cpId,
  String? selectedId,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => TeamPickerSheet(
      state: state,
      cpId: cpId,
      selectedId: selectedId,
    ),
  );
}
