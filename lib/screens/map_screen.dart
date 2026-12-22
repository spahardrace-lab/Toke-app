import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../data/offline_tiles.dart';
import '../state/app_state.dart';
import '../models/models.dart';
import 'cp_editor.dart';
import 'team_editor.dart';

/// Источник подложки: сетевой тайл-сервер или встроенный пакет PNG.
class TileSource {
  final String name;
  final List<String> urls;
  final String attr;
  final int minNativeZoom;
  final int maxNativeZoom;
  final double maxZoom;
  final bool bundled;
  final String? overlayAssetTemplate;

  const TileSource(
    this.name,
    this.urls,
    this.attr, {
    this.minNativeZoom = 0,
    this.maxNativeZoom = 19,
    this.maxZoom = 19,
    this.bundled = false,
    this.overlayAssetTemplate,
  });
}

const Map<MapLayerType, TileSource> kTileSources = {
  MapLayerType.offlineRoads: TileSource(
    "Офлайн · дороги",
    ["assets/offline_map/{z}/{x}/{y}.png"],
    "© OpenStreetMap contributors · офлайн",
    minNativeZoom: 7,
    maxNativeZoom: 14,
    maxZoom: 19,
    bundled: true,
  ),
  MapLayerType.offlineRelief: TileSource(
    "Офлайн · рельеф + дороги",
    ["assets/offline_map/{z}/{x}/{y}.png"],
    "© OpenStreetMap · ArcticDEM / PGC CC BY 4.0",
    minNativeZoom: 7,
    maxNativeZoom: 14,
    maxZoom: 19,
    bundled: true,
    overlayAssetTemplate: "assets/offline_topography/{z}/{x}/{y}.png",
  ),
  MapLayerType.topo: TileSource(
    "Топо онлайн",
    [
      "https://a.tile.opentopomap.org/{z}/{x}/{y}.png",
      "https://b.tile.opentopomap.org/{z}/{x}/{y}.png",
      "https://c.tile.opentopomap.org/{z}/{x}/{y}.png",
    ],
    "© OpenTopoMap (CC-BY-SA)",
    maxNativeZoom: 17,
    maxZoom: 17,
  ),
  MapLayerType.osm: TileSource(
    "Схема онлайн",
    [
      "https://a.tile.openstreetmap.org/{z}/{x}/{y}.png",
      "https://b.tile.openstreetmap.org/{z}/{x}/{y}.png",
      "https://c.tile.openstreetmap.org/{z}/{x}/{y}.png",
    ],
    "© OpenStreetMap contributors",
    maxNativeZoom: 19,
    maxZoom: 19,
  ),
  MapLayerType.satellite: TileSource(
    "Спутник онлайн",
    [
      "https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}",
      "https://services.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}",
    ],
    "© Esri World Imagery",
    maxNativeZoom: 18,
    maxZoom: 18,
  ),
};

/// Онлайн-слои отдаются почти на весь мир; офлайн-пакет начинается с зума 7.
const int kMinOnlineZoom = 3;

/// Границы офлайн-пакета: ниже/выше его тайлы не запрашиваем — иначе
/// на отдалении flutter_map рисует весь мир и телефон виснет (см. map_zoom).
final LatLngBounds kOfflineTileBounds = LatLngBounds(
  const LatLng(61.40, 34.00),
  const LatLng(63.30, 36.30),
);

class MapScreen extends StatefulWidget {
  final AppState state;
  /// Внешний контролер — для тестов и для фокуса на команде.
  final MapController? controller;
  const MapScreen({super.key, required this.state, this.controller});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  AppState get state => widget.state;

  final MapController _ownController = MapController();
  MapController get _mapController => widget.controller ?? _ownController;
  bool _mapReady = false;
  bool _followRider = true;
  bool _hasCenteredOnRider = false;
  double _mapZoom = 8;
  LatLng? _lastFollowPoint;

  LatLng? get _riderGpsPoint {
    final lat = state.riderLastLat;
    final lng = state.riderLastLng;
    if (lat == null || lng == null) return null;
    return LatLng(lat, lng);
  }

  void _onMapReady() {
    _mapReady = true;
    _scheduleRiderFollow(force: true);
  }

  // ВАЖНО: в flutter_map 6.x (у нас 6.2.1) колбэк передаёт MapPosition, а не MapCamera —
  // с MapCamera сборка падала: «argument_type_not_assignable».
  void _onPositionChanged(MapPosition position, bool hasGesture) {
    _mapZoom = position.zoom ?? _mapZoom;  // в MapPosition zoom может быть null
    if (state.role == AppRole.rider && hasGesture && _followRider) {
      setState(() => _followRider = false);
    }
  }

  void _scheduleRiderFollow({bool force = false}) {
    if (!_mapReady ||
        state.role != AppRole.rider ||
        (!force && (!_followRider || !state.riderTracking))) {
      return;
    }
    final target = _riderGpsPoint;
    if (target == null) return;
    if (!force && target == _lastFollowPoint) return;
    _lastFollowPoint = target;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_mapReady || state.role != AppRole.rider) return;
      if (!force && (!_followRider || !state.riderTracking)) return;
      final zoom = _hasCenteredOnRider ? _mapZoom : 14.0;
      _mapController.move(target, zoom);
      _mapZoom = zoom;
      _hasCenteredOnRider = true;
    });
  }

  void _centerOnRider() {
    setState(() => _followRider = true);
    _lastFollowPoint = null;
    if (_riderGpsPoint == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Жду GPS-точку. Запустите трекер на этом телефоне.'),
      ));
      return;
    }
    _scheduleRiderFollow(force: true);
  }

  /// В роли «Гонщик» показываем только свою команду.
  Iterable<Team> _visibleTeams(AppState s) => s.role == AppRole.rider
      ? s.teams.where((t) => t.id == s.myTeamId)
      : s.teams;

  /// Удаляет из вида только локальные линии; облачная GPS-история остаётся.
  Future<void> _clearVisibleTracks(BuildContext context) async {
    final teams = _visibleTeams(state)
        .where((t) => state.selectedTeamIds.isEmpty || state.selectedTeamIds.contains(t.id))
        .toList();
    if (teams.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Очистить линии с карты?'),
        content: Text(
          'Будут скрыты линии ${teams.length == 1 ? 'команды' : 'видимых команд'}. '
          'GPS-история в Supabase не удаляется; новые точки снова появятся на карте.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Очистить')),
        ],
      ),
    );
    if (confirmed == true) {
      for (final team in teams) {
        state.clearDisplayedTrack(team.id);
      }
    }
  }

  Future<void> _exportDailyTrack(BuildContext context) async {
    final teams = _visibleTeams(state)
        .where((t) => state.selectedTeamIds.isEmpty || state.selectedTeamIds.contains(t.id))
        .toList();
    if (teams.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Нет доступных команд для экспорта.')));
      return;
    }
    Team? team = teams.first;
    if (teams.length > 1) {
      team = await showDialog<Team>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Выберите команду'),
          children: [for (final candidate in teams)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, candidate),
              child: Text(candidate.title),
            )],
        ),
      );
      if (team == null) return;
    }
    final selectedTeam = team;
    if (selectedTeam == null) return;
    final now = state.moscowNow;
    final day = await showDatePicker(
      context: context,
      initialDate: DateTime(now.year, now.month, now.day),
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1),
      helpText: 'Выберите московский день для GPX',
    );
    if (day == null || !context.mounted) return;
    try {
      final result = await state.exportDailyTrackGpx(selectedTeam, day);
      if (!context.mounted) return;
      if (result.pointCount == 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('За выбранный день GPS-точек не найдено.')));
        return;
      }
      final date = '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
      final safeTeam = selectedTeam.title.replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_');
      final filename = 'toke_${safeTeam}_$date.gpx';
      await Share.shareXFiles(
        [XFile.fromData(Uint8List.fromList(utf8.encode(result.gpx)),
            mimeType: 'application/gpx+xml', name: filename)],
        subject: 'GPS-трек ${selectedTeam.title} за $date',
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('GPX: ${result.pointCount} точек, ${result.kilometers.toStringAsFixed(2)} км по GPS.'),
        duration: const Duration(seconds: 5),
      ));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось экспортировать GPX: $e')));
    }
  }

  /// Снятие SOS штабом требует явного подтверждения и оставляет запись в журнале.
  Future<void> _clearSosFor(BuildContext context, Team team) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text("Снять SOS?"),
        content: Text(
            "Подтвердите, что помощь команде «${team.title}» больше не нужна. "
            "В журнал уйдёт запись «SOS снят»."),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text("Оставить SOS"),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text("Снять SOS"),
          ),
        ],
      ),
    );
    if (confirmed == true) await state.clearSos(team.id);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (_, __) {
        if (state.role == AppRole.rider && _followRider) {
          _scheduleRiderFollow();
        }
        final route = state.checkpoints.map((c) => c.position).toList();
        final tileSource = kTileSources[state.mapLayer]!;
        final mapTiles = <Widget>[];
        if (tileSource.bundled) {
          mapTiles.add(TileLayer(
            key: ValueKey('offline-base-${state.mapLayer.name}'),
            urlTemplate: tileSource.urls.first,
            tileProvider: AssetTileProvider(),
            tileBounds: kOfflineTileBounds,
            minZoom: kMinOfflineZoom.toDouble(),
            minNativeZoom: tileSource.minNativeZoom,
            maxZoom: tileSource.maxZoom,
            maxNativeZoom: tileSource.maxNativeZoom,
            errorImage: const AssetImage('assets/common/blank_tile.png'),
          ));
          if (tileSource.overlayAssetTemplate != null) {
            mapTiles.add(TileLayer(
              key: const ValueKey('offline-relief-overlay'),
              urlTemplate: tileSource.overlayAssetTemplate!,
              tileProvider: AssetTileProvider(),
              tileBounds: kOfflineTileBounds,
              minZoom: kMinOfflineZoom.toDouble(),
              minNativeZoom: 7,
              maxZoom: 19,
              maxNativeZoom: 13,
              errorImage: const AssetImage('assets/common/blank_tile.png'),
            ));
          }
        } else {
          mapTiles.add(TileLayer(
            key: ValueKey('online-${state.mapLayer.name}'),
            urlTemplate: tileSource.urls.first,
            fallbackUrl: tileSource.urls.length > 1 ? tileSource.urls[1] : null,
            minZoom: kMinOnlineZoom.toDouble(),
            minNativeZoom: tileSource.minNativeZoom,
            maxZoom: tileSource.maxZoom,
            maxNativeZoom: tileSource.maxNativeZoom,
            userAgentPackageName: "ru.transonego.toke",
          ));
        }
        final markers = <Marker>[];

        for (final c in state.checkpoints) {
          markers.add(Marker(
            point: c.position,
            width: 56,
            height: 56,
            child: GestureDetector(
              onTap: state.canEdit
                  ? () => showCpSheet(context, state, c.id)
                  : null,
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

        for (final t in _visibleTeams(state)) {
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

        for (final t in _visibleTeams(state)) {
          if (state.selectedTeamIds.isNotEmpty &&
              !state.selectedTeamIds.contains(t.id)) {
            continue;
          }
          final sos = t.status.contains("SOS");
          final withdrawn = state.isWithdrawn(t);
          // Нет свежих точек с телефона команды — метка серая:
          // на карте видно, что здесь команда была, а не что она здесь.
          final stale = !state.hasFreshFix(t.id);
          final age = state.fixAgeMinutes(t.id);
          markers.add(Marker(
            point: state.teamPosition(t),
            width: 56,
            height: 56,
            child: GestureDetector(
              onTap: state.canEdit
                  ? () => showTeamSheet(context, state, t.id)
                  : null,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: stale
                        ? const Color(0xFF9AA9B8)
                        : withdrawn
                            ? Colors.deepOrange.shade700
                            : Color(t.colorValue),
                    child: Icon(
                        sos ? Icons.warning : (withdrawn ? Icons.flag : Icons.kitesurfing),
                        color: Colors.white, size: 17),
                  ),
                  if (stale)
                    Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.9),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        age == null ? "нет данных" : "нет данных · $age мин",
                        style: const TextStyle(
                            fontSize: 8, color: Color(0xFF5B7288)),
                      ),
                    ),
                ],
              ),
            ),
          ));
        }

        final polylines = <Polyline>[
          Polyline(
              points: route, color: const Color(0xFF0E4A7A), strokeWidth: 3),
        ];
        for (final t in _visibleTeams(state)) {
          if (state.selectedTeamIds.isNotEmpty &&
              !state.selectedTeamIds.contains(t.id)) {
            continue;
          }
          if (state.clearedTrackDisplay.contains(t.id)) continue;
          final stale = !state.hasFreshFix(t.id);
          final memberLines = state.teamMemberTracks(t);
          if (memberLines.isEmpty) {
            polylines.add(Polyline(
                points: state.teamTrack(t),
                color: stale ? const Color(0xFF9AA9B8) : Color(t.colorValue),
                strokeWidth: stale ? 2.5 : 4));
          } else {
            // Две отдельные линии — по одной на каждый телефон/участника.
            for (var i = 0; i < memberLines.length; i++) {
              polylines.add(Polyline(
                  points: memberLines[i],
                  color: stale
                      ? const Color(0xFF9AA9B8)
                      : Color(t.colorValue).withOpacity(i == 0 ? 1 : .58),
                  strokeWidth: stale ? 2.5 : (i == 0 ? 4 : 3)));
            }
          }
        }

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Column(children: [
                Row(children: [
                  Expanded(
                      child: Text(
                          "Команд: ${state.teams.length} • ${state.nowLabel}",
                          style: const TextStyle(fontWeight: FontWeight.bold))),
                  if (!state.liveMode && state.role == AppRole.staff)
                    ElevatedButton(
                        onPressed: state.toggleSimulation,
                        child: Text(state.simulating ? "⏸ Пауза" : "▶ Тест")),
                ]),
                if (state.role == AppRole.rider) ...[
                  const SizedBox(height: 4),
                  Row(children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => _exportDailyTrack(context),
                        icon: const Icon(Icons.file_download_outlined, size: 18),
                        label: const Text('Экспорт GPX за день'),
                      ),
                    ),
                  ]),
                ],
                if (state.role != AppRole.rider) ...[
                  const SizedBox(height: 4),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _clearVisibleTracks(context),
                        icon: const Icon(Icons.clear_all, size: 18),
                        label: const Text('Очистить линии'),
                      ),
                    ),
                    if (state.role == AppRole.staff) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () => _exportDailyTrack(context),
                          icon: const Icon(Icons.file_download_outlined, size: 18),
                          label: const Text('Экспорт GPX за день'),
                        ),
                      ),
                    ],
                  ]),
                ],
              ]),
            ),
            Expanded(
              child: Stack(
                children: [
                  FlutterMap(
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter: state.role == AppRole.rider
                          ? (_riderGpsPoint ?? const LatLng(62.35, 35.10))
                          : const LatLng(62.35, 35.10),
                      initialZoom: state.role == AppRole.rider && _riderGpsPoint != null
                          ? 14
                          : 8,
                      onMapReady: _onMapReady,
                      onPositionChanged: _onPositionChanged,
                    ),
                    children: [
                      ...mapTiles,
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
                        tileSource.attr,
                        style: const TextStyle(fontSize: 9),
                      ),
                    ),
                  ),
                  if (state.role == AppRole.rider)
                    Positioned(
                      right: 10,
                      bottom: 38,
                      child: Material(
                        color: Colors.white.withOpacity(0.96),
                        elevation: 3,
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: _followRider && state.riderTracking
                              ? 'Автоследование за GPS включено'
                              : 'Вернуться к моему GPS',
                          onPressed: _centerOnRider,
                          icon: Icon(
                            _followRider && state.riderTracking
                                ? Icons.gps_fixed
                                : Icons.my_location,
                            color: const Color(0xFF0E4A7A),
                          ),
                        ),
                      ),
                    ),
                  // Видимый переключатель слоя; выбранная подложка сохраняется.
                  Positioned(
                    top: 10,
                    right: 10,
                    child: PopupMenuButton<MapLayerType>(
                      tooltip: 'Выбрать слой карты',
                      initialValue: state.mapLayer,
                      onSelected: state.setMapLayer,
                      itemBuilder: (_) => MapLayerType.values
                          .map((layer) => PopupMenuItem<MapLayerType>(
                                value: layer,
                                child: Text(kTileSources[layer]!.name),
                              ))
                          .toList(),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.94),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.black26),
                          boxShadow: const [
                            BoxShadow(color: Colors.black12, blurRadius: 4),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.layers_outlined, size: 17),
                            const SizedBox(width: 5),
                            Text(
                              kTileSources[state.mapLayer]!.name,
                              style: const TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                            const Icon(Icons.arrow_drop_down, size: 18),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // ── фильтр команд: чипы, быстрый выбор кто где идёт ──
            Container(
              color: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(children: [
                      const Icon(Icons.filter_alt, size: 16),
                      const SizedBox(width: 6),
                      const Expanded(
                          child: Text("Показать команды:",
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.bold))),
                      if (state.selectedTeamIds.isNotEmpty)
                        TextButton(
                          onPressed: state.clearTeamFilter,
                          style: TextButton.styleFrom(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(0, 28)),
                          child: Text(
                              "все (${state.selectedTeamIds.length} выбрано)",
                              style: const TextStyle(fontSize: 12)),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: 40,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: FilterChip(
                            label: Text("Все",
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: state.selectedTeamIds.isEmpty
                                        ? Colors.white
                                        : Colors.black87)),
                            selected: state.selectedTeamIds.isEmpty,
                            selectedColor: const Color(0xFF0E4A7A),
                            onSelected: (_) => state.clearTeamFilter(),
                          ),
                        ),
                        for (final t in _visibleTeams(state))
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: FilterChip(
                              avatar: CircleAvatar(
                                  backgroundColor: Color(t.colorValue),
                                  radius: 8),
                              label: Text(
                                  "${t.title} • ${state.kmFor(t)} км",
                                  style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: state.selectedTeamIds
                                              .contains(t.id)
                                          ? Colors.white
                                          : Colors.black87)),
                              selected:
                                  state.selectedTeamIds.contains(t.id),
                              selectedColor: Color(t.colorValue),
                              onSelected: (_) =>
                                  state.toggleTeamFilter(t.id),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // ── карточки команд ──
            SizedBox(
              height: 112,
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
                  // В карточке SOS — маленькая кнопка «помощь не нужна»
                  // (её видит только штаб: у судьи своя кнопка на его экране).
                  for (final t in _visibleTeams(state))
                    SizedBox(
                      width: state.isWithdrawn(t)
                          ? 270
                          : state.role == AppRole.staff && t.status.contains('SOS')
                              ? 250
                              : 230,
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
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                  "${state.kmFor(t)} км • ${state.statusLabel(t)}\nслед. ${state.nextCp(t).shortName}",
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12)),
                              if (state.role == AppRole.staff &&
                                  t.status.contains('SOS'))
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: SizedBox(
                                    height: 24,
                                    child: OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6),
                                        backgroundColor: Colors.white,
                                        foregroundColor: Colors.green.shade800,
                                        side: BorderSide(
                                            color: Colors.green.shade300),
                                        textStyle:
                                            const TextStyle(fontSize: 10.5),
                                      ),
                                      onPressed: () => _clearSosFor(context, t),
                                      icon: const Icon(Icons.check_circle_outline,
                                          size: 13),
                                      label: const Text("помощь не нужна"),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          onTap: () => state.toggleTeamFilter(t.id),
                          onLongPress: state.canEdit
                              ? () => showTeamSheet(context, state, t.id)
                              : null,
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
