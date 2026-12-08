import 'package:flutter/material.dart';
import '../state/app_state.dart';
import 'cp_editor.dart';
import 'team_editor.dart';

void _denied(BuildContext ctx) => ScaffoldMessenger.of(ctx).showSnackBar(
    const SnackBar(content: Text("Правка доступна только в роли «Штаб»")));

class TableScreen extends StatelessWidget {
  final AppState state;
  const TableScreen({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (_, __) {
        final serviced = state.servicedCheckpoints;
        final sorted = [...state.teams]
          ..sort((a, b) => b.progress.compareTo(a.progress));
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Row(children: [
                Expanded(
                  child: Text(
                      state.role == AppRole.spectator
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
                          onTap: () => state.canEdit
                              ? showCpSheet(context, state, c.id)
                              : _denied(context),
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
                              onTap: () => state.canEdit
                                  ? showTeamSheet(context, state, t.id)
                                  : _denied(context),
                              child: Text(
                                  "${t.title}\n${state.kmFor(t)} км",
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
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

  Widget _cell(dynamic team, int cpId) {
    final visits = team.visits.where((v) => v.cpId == cpId).toList();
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
          Text(v.arrival ?? "—", style: const TextStyle(fontSize: 11.5)),
          Text(v.departure ?? "…",
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  color: done ? Colors.green.shade900 : Colors.orange.shade900)),
        ],
      ),
    );
  }
}
