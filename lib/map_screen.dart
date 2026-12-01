import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../state/app_state.dart';

class MapScreen extends StatelessWidget {
  final AppState state;
  const MapScreen({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (_, __) {
        final route = state.checkpoints.map((c) => c.position).toList();
        final markers = <Marker>[];

        // КП
        for (final c in state.checkpoints) {
          markers.add(Marker(
            point: c.position,
            width: 44,
            height: 44,
            child: GestureDetector(
              onTap: () => _showCp(context, c.id),
              child: CircleAvatar(
                backgroundColor: c.serviced ? Colors.green : Colors.lightBlue,
                child: Text("${c.id}", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
              ),
            ),
          ));
        }
        // Ночёвки
        for (final t in state.teams) {
          for (final n in t.nights) {
            markers.add(Marker(
              point: n.position,
              width: 30,
              height: 30,
              child: const CircleAvatar(backgroundColor: Color(0xFF1E3A5F), child: Text("N", style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold))),
            ));
          }
        }
        // Команды
        for (final t in state.teams) {
          final pos = state.teamPosition(t);
          markers.add(Marker(
            point: pos,
            width: 40,
            height: 40,
            child: GestureDetector(
              onTap: () => state.selectTeam(state.selectedTeamId == t.id ? null : t.id),
              child: CircleAvatar(
                backgroundColor: Color(t.colorValue),
                child: const Icon(Icons.kite_surfing, color: Colors.white, size: 18),
              ),
            ),
          ));
        }

        final polylines = <Polyline>[
          Polyline(points: route, color: const Color(0xFF0E4A7A), strokeWidth: 4),
        ];
        for (final t in state.teams) {
          if (state.selectedTeamId != null && state.selectedTeamId != t.id) continue;
          polylines.add(Polyline(points: state.teamTrack(t), color: Color(t.colorValue), strokeWidth: 4));
        }

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                Expanded(child: Text("Лидер: ${([...state.teams]..sort((a, b) => b.progress.compareTo(a.progress))).first.name} • ${state.clockLabel}", style: const TextStyle(fontWeight: FontWeight.bold))),
                ElevatedButton(onPressed: state.toggleSimulation, child: Text(state.simulating ? "⏸ Пауза" : "▶ Симуляция")),
                const SizedBox(width: 8),
                OutlinedButton(onPressed: state.resetDemo, child: const Text("Сброс")),
              ]),
            ),
            Expanded(
              child: FlutterMap(
                options: MapOptions(initialCenter: const LatLng(62.65, 35.05), initialZoom: 8),
                children: [
                  TileLayer(urlTemplate: "https://tile.openstreetmap.org/{z}/{x}/{y}.png", userAgentPackageName: "ru.transonego.toke"),
                  PolylineLayer(polylines: polylines),
                  MarkerLayer(markers: markers),
                ],
              ),
            ),
            SizedBox(
              height: 150,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(10),
                itemCount: state.teams.length,
                itemBuilder: (_, i) {
                  final t = state.teams[i];
                  final sel = state.selectedTeamId == t.id;
                  return Card(
                    color: sel ? Colors.blue.shade50 : Colors.white,
                    child: ListTile(
                      leading: CircleAvatar(backgroundColor: Color(t.colorValue)),
                      title: Text(t.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text("${t.kmPassed} км • КП ${t.currentCpIndex + 1}/21 • ${t.status}"),
                      onTap: () => state.selectTeam(sel ? null : t.id),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  void _showCp(BuildContext context, int cpId) {
    final c = state.checkpoints.firstWhere((e) => e.id == cpId);
    final visits = <String>[];
    for (final t in state.teams) {
      for (final v in t.visits) {
        if (v.cpId == cpId) visits.add("${t.name}: ${v.arrival ?? ''} / ${v.departure ?? ''}");
      }
    }
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text("${c.id}. ${c.name}"),
        content: Text("${c.km} км • ${c.serviced ? 'Обслуживаемый (судья)' : 'Необслуживаемый'}\nGPS: ${c.position.latitude}, ${c.position.longitude}\n\n${visits.isEmpty ? 'Пока никто не отмечен' : visits.join('\n')}"),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text("Закрыть"))],
      ),
    );
  }
}
