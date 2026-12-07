import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../state/app_state.dart';

class MapScreen extends StatelessWidget {
  final AppState state;
  const MapScreen({super.key, required this.state});

  String _tileUrl(MapLayerType layer) {
    switch (layer) {
      case MapLayerType.satellite:
        return "https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}";
      case MapLayerType.topo:
        return "https://tile.opentopomap.org/{z}/{x}/{y}.png";
      case MapLayerType.osm:
        return "https://tile.openstreetmap.org/{z}/{x}/{y}.png";
    }
  }

  String _layerName(MapLayerType layer) {
    switch (layer) {
      case MapLayerType.satellite:
        return "Спутник";
      case MapLayerType.topo:
        return "Топо";
      case MapLayerType.osm:
        return "Схема";
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (_, __) {
        final route = state.checkpoints.map((c) => c.position).toList();
        final markers = <Marker>[];

        for (final c in state.checkpoints) {
          markers.add(Marker(
            point: c.position,
            width: 44,
            height: 44,
            child: GestureDetector(
              onTap: () => _showCp(context, c.id),
              child: CircleAvatar(
                backgroundColor: c.serviced ? Colors.green : Colors.lightBlue,
                child: Text("${c.id}",
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 12)),
              ),
            ),
          ));
        }

        for (final t in state.teams) {
          for (final n in t.nights) {
            markers.add(Marker(
              point: n.position,
              width: 30,
              height: 30,
              child: const CircleAvatar(
                  backgroundColor: Color(0xFF1E3A5F),
                  child: Text("N",
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.bold))),
            ));
          }
        }

        for (final t in state.teams) {
          if (state.selectedTeamIds.isNotEmpty &&
              !state.selectedTeamIds.contains(t.id)) {
            continue;
          }
          final pos = state.teamPosition(t);
          markers.add(Marker(
            point: pos,
            width: 40,
            height: 40,
            child: GestureDetector(
              onTap: () => state.toggleTeamFilter(t.id),
              child: CircleAvatar(
                backgroundColor: Color(t.colorValue),
                child: const Icon(Icons.kitesurfing,
                    color: Colors.white, size: 18),
              ),
            ),
          ));
        }

        final polylines = <Polyline>[
          Polyline(
              points: route, color: const Color(0xFF0E4A7A), strokeWidth: 4),
        ];
        for (final t in state.teams) {
          if (state.selectedTeamIds.isNotEmpty &&
              !state.selectedTeamIds.contains(t.id)) {
            continue;
          }
          polylines.add(Polyline(
              points: state.teamTrack(t),
              color: Color(t.colorValue),
              strokeWidth: 4));
        }

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(children: [
                Expanded(
                    child: Text(
                        "Лидер: ${([...state.teams]..sort((a, b) => b.progress.compareTo(a.progress))).first.name} • ${state.clockLabel}",
                        style: const TextStyle(fontWeight: FontWeight.bold))),
                ElevatedButton(
                    onPressed: state.toggleSimulation,
                    child: Text(state.simulating ? "⏸ Пауза" : "▶ Симуляция")),
                const SizedBox(width: 6),
                OutlinedButton(
                    onPressed: state.resetDemo, child: const Text("Сброс")),
              ]),
            ),
            Expanded(
              child: Stack(
                children: [
                  FlutterMap(
                    options: const MapOptions(
                        initialCenter: LatLng(62.65, 35.05), initialZoom: 8),
                    children: [
                      TileLayer(
                          urlTemplate: _tileUrl(state.mapLayer),
                          userAgentPackageName: "ru.transonego.toke"),
                      PolylineLayer(polylines: polylines),
                      MarkerLayer(markers: markers),
                    ],
                  ),
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Card(
                      elevation: 3,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: MapLayerType.values.map((layer) {
                            final active = state.mapLayer == layer;
                            return Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 2),
                              child: ChoiceChip(
                                label: Text(_layerName(layer),
                                    style: const TextStyle(fontSize: 12)),
                                selected: active,
                                onSelected: (_) => state.setMapLayer(layer),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 140,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(10),
                children: [
                  SizedBox(
                    width: 110,
                    child: Card(
                      color: state.selectedTeamIds.isEmpty
                          ? Colors.blue.shade50
                          : Colors.white,
                      child: InkWell(
                        onTap: state.clearTeamFilter,
                        child: const Center(
                          child: Text("Все\nкоманды",
                              textAlign: TextAlign.center,
                              style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ),
                  ),
                  for (final t in state.teams)
                    SizedBox(
                      width: 240,
                      child: Card(
                        color: state.selectedTeamIds.contains(t.id)
                            ? Colors.blue.shade50
                            : Colors.white,
                        child: ListTile(
                          leading: CircleAvatar(
                              backgroundColor: Color(t.colorValue)),
                          title: Text(t.name,
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text(
                              "${t.kmPassed} км • КП ${t.currentCpIndex + 1}/21\n${t.status}"),
                          onTap: () => state.toggleTeamFilter(t.id),
                        ),
                      ),
                    ),
                ],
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
        if (v.cpId == cpId) {
          visits.add("${t.name}: ${v.arrival ?? ''} / ${v.departure ?? ''}");
        }
      }
    }
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text("${c.id}. ${c.name}"),
        content: Text(
            "${c.km} км • ${c.serviced ? 'Обслуживаемый (судья)' : 'Необслуживаемый'}\nGPS: ${c.position.latitude}, ${c.position.longitude}\n\n${visits.isEmpty ? 'Пока никто не отмечен' : visits.join('\n')}"),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Закрыть"))
        ],
      ),
    );
  }
}
