import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../state/app_state.dart';
import 'cp_editor.dart';
import 'team_editor.dart';

/// Несколько серверов на каждый слой: если первый недоступен в сети гонщика,
/// flutter_map автоматически идёт к следующему.
class TileSource {
  final String name;
  final List<String> urls;
  final String attr;
  final int maxZoom;
  const TileSource(this.name, this.urls, this.attr, [this.maxZoom = 19]);
}

const Map<MapLayerType, TileSource> kTileSources = {
  MapLayerType.topo: TileSource(
    "Топо",
    [
      "https://a.tile.opentopomap.org/{z}/{x}/{y}.png",
      "https://b.tile.opentopomap.org/{z}/{x}/{y}.png",
      "https://c.tile.opentopomap.org/{z}/{x}/{y}.png",
      "https://tile.openstreetmap.org/{z}/{x}/{y}.png",
    ],
    "© OpenTopoMap (CC-BY-SA)",
    17,
  ),
  MapLayerType.osm: TileSource(
    "Схема",
    [
      "https://a.tile.openstreetmap.org/{z}/{x}/{y}.png",
      "https://b.tile.openstreetmap.org/{z}/{x}/{y}.png",
      "https://c.tile.openstreetmap.org/{z}/{x}/{y}.png",
    ],
    "© OpenStreetMap contributors",
    19,
  ),
  MapLayerType.satellite: TileSource(
    "Спутник",
    [
      "https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}",
      "https://services.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}",
    ],
    "© Esri World Imagery",
    18,
  ),
  MapLayerType.dark: TileSource(
    "Ночь",
    [
      "https://a.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}.png",
      "https://b.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}.png",
      "https://c.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}.png",
      "https://tile.openstreetmap.org/{z}/{x}/{y}.png",
    ],
    "© CARTO / OpenStreetMap",
    19,
  ),
};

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

        for (final c in state.checkpoints) {
          markers.add(Marker(
            point: c.position,
            width: 46,
            height: 46,
            child: GestureDetector(
              onTap: () => showCpSheet(context, state, c.id),
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 15,
                    backgroundColor:
                        c.serviced ? Colors.green : Colors.lightBlue,
                    child: Text("${c.id}",
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 12)),
                  ),
                  if (c.stopMin > 0)
                    Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                          color: Colors.orange.shade800,
                          borderRadius: BorderRadius.circular(4)),
                      child: Text("${c.stopMin}м",
                          style: const TextStyle(
                              color: Colors.white, fontSize: 9)),
                    ),
                ],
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
          final sos = t.status.contains("SOS");
          markers.add(Marker(
            point: state.teamPosition(t),
            width: 42,
            height: 42,
            child: GestureDetector(
              onTap: () => showTeamSheet(context, state, t.id),
              child: CircleAvatar(
                backgroundColor: Color(t.colorValue),
                child: Icon(sos ? Icons.warning : Icons.kitesurfing,
                    color: Colors.white, size: 18),
              ),
            ),
          ));
        }

        final polylines = <Polyline>[
          Polyline(
              points: route, color: const Color(0xFF0E4A7A), strokeWidth: 3),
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
                        "Команд: ${state.teams.length} • ${state.clockLabel}",
                        style: const TextStyle(fontWeight: FontWeight.bold))),
                ElevatedButton(
                    onPressed: state.toggleSimulation,
                    child: Text(state.simulating ? "⏸ Пауза" : "▶ Тест")),
              ]),
            ),
            Expanded(
              child: Stack(
                children: [
                  FlutterMap(
                    options: const MapOptions(
                        initialCenter: LatLng(62.35, 35.10), initialZoom: 8),
                    children: [
                      // fallbackUrl: автоматически переключается на резервный сервер
                      TileLayer(
                        key: ValueKey(state.mapLayer),
                        urlTemplate: kTileSources[state.mapLayer]!.urls.first,
                        fallbackUrl:
                            kTileSources[state.mapLayer]!.urls.length > 1
                                ? kTileSources[state.mapLayer]!.urls[1]
                                : null,
                        maxZoom:
                            kTileSources[state.mapLayer]!.maxZoom.toDouble(),
                        maxNativeZoom: kTileSources[state.mapLayer]!.maxZoom,
                        userAgentPackageName: "ru.transonego.toke",
                      ),
                      PolylineLayer(polylines: polylines),
                      MarkerLayer(markers: markers),
                    ],
                  ),
                  Positioned(
                    bottom: 4,
                    left: 8,
                    child: Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                          color: Colors.white70,
                          borderRadius: BorderRadius.circular(4)),
                      child: Text(
                        kTileSources[state.mapLayer]!.attr,
                        style: const TextStyle(fontSize: 9),
                      ),
                    ),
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
                                label: Text(
                                    kTileSources[layer]!.name,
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
              height: 128,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(10),
                children: [
                  SizedBox(
                    width: 92,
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
                      width: 230,
                      child: Card(
                        color: state.selectedTeamIds.contains(t.id)
                            ? Colors.blue.shade50
                            : Colors.white,
                        child: ListTile(
                          leading: CircleAvatar(
                              backgroundColor: Color(t.colorValue)),
                          title: Text(t.title,
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text(
                              "${state.kmFor(t)} км • ${t.status}\nслед. ${state.nextCp(t).shortName}"),
                          onTap: () => state.toggleTeamFilter(t.id),
                          onLongPress: () => showTeamSheet(context, state, t.id),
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
}

