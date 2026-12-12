import 'package:flutter/material.dart';
import '../state/app_state.dart';

class TableScreen extends StatelessWidget {
  final AppState state;
  const TableScreen({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (_, __) {
        final serviced = state.checkpoints.where((c) => c.serviced).toList();
        final sorted = [...state.teams]..sort((a, b) => b.progress.compareTo(a.progress));
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(12),
          child: DataTable(
            columns: [
              const DataColumn(label: Text("Команда")),
              for (final c in serviced) DataColumn(label: Text(c.shortName, textAlign: TextAlign.center)),
            ],
            rows: [
              for (final t in sorted)
                DataRow(cells: [
                  DataCell(Text("${t.name}\n${t.kmPassed} км", style: const TextStyle(fontWeight: FontWeight.bold))),
                  for (final c in serviced)
                    DataCell(Text(
                      t.visits.where((v) => v.cpId == c.id).isEmpty
                          ? "—"
                          : "${t.visits.firstWhere((v) => v.cpId == c.id).arrival ?? ''}\n${t.visits.firstWhere((v) => v.cpId == c.id).departure ?? ''}",
                      textAlign: TextAlign.center,
                    )),
                ]),
            ],
          ),
        );
      },
    );
  }
}
