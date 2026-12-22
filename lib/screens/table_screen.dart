import 'package:flutter/material.dart';
import '../data/race_sheet.dart';
import '../state/app_state.dart';
import 'cp_editor.dart';
import 'team_editor.dart';

class TableScreen extends StatefulWidget {
  final AppState state;
  const TableScreen({super.key, required this.state});

  @override
  State<TableScreen> createState() => _TableScreenState();
}

class _TableScreenState extends State<TableScreen> {
  /// Выбранный день для чипов: null — «Все дни» (по умолчанию).
  String? _day;

  AppState get state => widget.state;

  /// Даты приходов по всем командам, по порядку.
  List<String> get _dayDates {
    final dates = <String>{};
    for (final t in state.teams) {
      for (final v in t.visits) {
        final m = RegExp(r'^(\d{2}\.\d{2}) ')
            .firstMatch((v.arrival ?? '').trim());
        if (m != null) dates.add(m.group(1)!);
      }
    }
    final list = dates.toList()
      ..sort((a, b) {
        DateTime parse(String s) {
          final p = s.split('.');
          return DateTime(2000, int.parse(p[1]), int.parse(p[0]));
        }
        return parse(a).compareTo(parse(b));
      });
    return list;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (_, __) {
        final serviced = state.servicedCheckpoints;
        final sorted = [...state.teams]
          ..sort((a, b) => state.kmFor(b).compareTo(state.kmFor(a)));
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Row(children: [
                Expanded(
                  child: Text(
                      state.role == AppRole.spectator || state.role == AppRole.rider
                          ? "Гонка • команд ${state.teams.length}\n"
                              "Тап по строке — выделить команду на карте"
                          : "Таблица отметок • команд ${state.teams.length}\n"
                              "Тап по строке — выделить команду на карте",
                      style: const TextStyle(fontSize: 12.5)),
                ),
                if (state.selectedTeamIds.isNotEmpty)
                  TextButton(
                      onPressed: state.clearTeamFilter,
                      child: const Text("Снять")),
              ]),
            ),
            if (state.multiDay && _dayDates.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    ChoiceChip(
                      label: const Text('Все дни'),
                      selected: _day == null,
                      onSelected: (_) => setState(() => _day = null),
                    ),
                    for (var i = 0; i < _dayDates.length; i++)
                      ChoiceChip(
                        label: Text(
                            'Д${state.dayNumberFor('${_dayDates[i]} 12:00') ?? i + 1} · ${_dayDates[i]}'),
                        selected: _day == _dayDates[i],
                        onSelected: (_) =>
                            setState(() => _day = _dayDates[i]),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(12),
                child: SingleChildScrollView(
                  child: DataTable(
                    headingRowHeight: 46,
                    columnSpacing: 18,
                    columns: [
                      const DataColumn(label: Text("Команда")),
                      for (final c in serviced)
                        DataColumn(
                            label: GestureDetector(
                          onTap: state.canEdit
                              ? () => showCpSheet(context, state, c.id)
                              : null,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(c.shortName,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
                              Text("${c.km} км",
                                  style: const TextStyle(fontSize: 10)),
                            ],
                          ),
                        )),
                    ],
                    rows: [
                      for (final t in sorted)
                        DataRow(
                          selected: state.selectedTeamIds.contains(t.id),
                          onSelectChanged: (_) => state.toggleTeamFilter(t.id),
                          cells: [
                            DataCell(GestureDetector(
                              onTap: state.canEdit
                                  ? () => showTeamSheet(context, state, t.id)
                                  : null,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text('${t.title} • ${state.kmFor(t)} км',
                                      style: const TextStyle(fontWeight: FontWeight.bold)),
                                  Text(state.statusLabel(t),
                                      style: TextStyle(
                                          fontSize: 11,
                                          color: state.isWithdrawn(t)
                                              ? Colors.deepOrange.shade800
                                              : Colors.black54)),
                                ],
                              ),
                            )),
                            for (final c in serviced)
                              DataCell(_cell(t, c.id)),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  String? _dateOf(String? raw) {
    final m = RegExp(r'^(\d{2}\.\d{2}) ').firstMatch((raw ?? '').trim());
    return m?.group(1);
  }

  /// Метка времени для ячейки: в многодневке — «Д2 · дд.мм чч:мм»
  /// (номер дня, дата и время), в обычной гонке — только «чч:мм».
  String _stamp(String raw) {
    if (state.multiDay) {
      final d = _dateOf(raw);
      final base = SheetBuilder.shortStamp(raw, keepDay: true);
      if (d == null) return base;
      final n = state.dayNumberFor('$d 12:00');
      return n == null ? base : 'Д$n $base';
    }
    return SheetBuilder.shortStamp(raw);
  }

  Widget _cell(dynamic team, int cpId) {
    var visits = team.visits.where((v) => v.cpId == cpId).toList();
    if (_day != null) {
      visits = visits.where((v) => _dateOf(v.arrival) == _day).toList();
    }
    if (visits.isEmpty) return const Text("—");
    final v = visits.first;
    final done = v.departure != null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: done ? Colors.green.shade50 : Colors.orange.shade50,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_stamp(v.arrival ?? "—"), style: const TextStyle(fontSize: 11.5)),
          Text(v.departure == null ? "…" : _stamp(v.departure!),
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  color: done ? Colors.green.shade900 : Colors.orange.shade900)),
        ],
      ),
    );
  }
}
