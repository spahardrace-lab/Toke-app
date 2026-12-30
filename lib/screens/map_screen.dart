import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../config.dart';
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
    // Второй адрес — не «зеркало ради красоты»: OpenTopoMap на некоторых
    // мобильных сетях не отвечает вовсе, и слой оставался серым. Пока
    // рисуем схему OSM, а если не выйдет и она — включится офлайн-пакет.
    [
      "https://a.tile.opentopomap.org/{z}/{x}/{y}.png",
      "https://a.tile.openstreetmap.org/{z}/{x}/{y}.png",
    ],
    "© OpenTopoMap (CC-BY-SA) · © OpenStreetMap",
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
  int _handledFocusSeq = 0;
  String? _pendingFocusId;
  bool _followRider = true;
  bool _hasCenteredOnRider = false;
  double _mapZoom = 8;
  LatLng? _lastFollowPoint;

  /// Команда, по которой открыта выноска на карте (null — выноски нет).
  String? _calloutTeamId;

  /// Выноска по отдельному участнику: команда + номер телефона в составе.
  String? _calloutMemberTeamId;
  int? _calloutMemberIndex;

  // Онлайн-подложка без интернета: вместо серых квадратов без объяснений
  // показываем сообщение и сами включаем офлайн-пакет.
  int _tileErrors = 0;
  DateTime? _lastTileErrorAt;
  bool _offlineFallbackDone = false;

  LatLng? get _riderGpsPoint {
    final lat = state.riderLastLat;
    final lng = state.riderLastLng;
    if (lat == null || lng == null) return null;
    return LatLng(lat, lng);
  }

  /// Тик ошибки онлайн-тайла. Четыре подряд за 5 секунд — считаем, что
  /// интернета нет, и переключаемся на встроенный пакет.
  void _onOnlineTileError() {
    final now = DateTime.now();
    final last = _lastTileErrorAt;
    _lastTileErrorAt = now;
    final within5s =
        last != null && now.difference(last) <= const Duration(seconds: 5);
    _tileErrors = within5s ? _tileErrors + 1 : 1;
    if (_tileErrors < 4 || _offlineFallbackDone || !mounted) return;
    _offlineFallbackDone = true;
    final source = kTileSources[state.mapLayer];
    if (source == null || source.bundled) return;
    state.setMapLayer(MapLayerType.offlineRelief);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('Онлайн-слой не открылся — нет интернета. '
          'Включён офлайн-слой «рельеф + дороги».'),
      duration: Duration(seconds: 6),
    ));
  }

  /// Выбор слоя из меню: ручной выбор снимает блокировку автопереключения.
  void _selectLayer(MapLayerType layer) {
    _tileErrors = 0;
    _offlineFallbackDone = false;
    state.setMapLayer(layer);
  }

  void _onMapReady() {
    _mapReady = true;
    _scheduleRiderFollow(force: true);
    final fid = _pendingFocusId;
    if (fid != null) {
      _pendingFocusId = null;
      _applyMapFocus(fid);
    }
  }

  /// Подвести камеру к команде (кнопка «Показать на карте» в «Гонке»).
  void _applyMapFocus(String teamId) {
    Team? found;
    for (final x in state.teams) {
      if (x.id == teamId) found = x;
    }
    final team = found;
    if (team == null) return;
    if (_mapReady) {
      _mapController.move(
          state.teamPosition(team), _mapZoom < 10 ? 10.5 : _mapZoom);
    } else {
      _pendingFocusId = teamId;
    }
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

  /// Данные выбранного участника (null — выноски нет или точек уже нет).
  MapFixInfo? _findMemberFix(AppState s) {
    final teamId = _calloutMemberTeamId;
    final index = _calloutMemberIndex;
    if (teamId == null || index == null) return null;
    final team = _findTeam(teamId);
    if (team == null) return null;
    return s.memberFixInfo(team, index);
  }

  /// Команда по id (null, если такой уже нет — например, её удалили).
  Team? _findTeam(String? id) {
    if (id == null) return null;
    for (final t in state.teams) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// Раскрывающийся список выбора команд для фильтра на карте —
  /// вместо горизонтальной ленты чипов (на телефоне не влезала).
  void _showTeamFilterSheet(BuildContext context, AppState state) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                child: Row(children: [
                  const Expanded(
                      child: Text("Показать команды",
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.bold))),
                  TextButton(
                    onPressed: () {
                      state.clearTeamFilter();
                      setSt(() {});
                    },
                    child: const Text("Все"),
                  ),
                ]),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  children: [
                    for (final t in _visibleTeams(state))
                      CheckboxListTile(
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: state.selectedTeamIds.contains(t.id),
                        onChanged: (_) {
                          state.toggleTeamFilter(t.id);
                          setSt(() {});
                        },
                        title: Row(children: [
                          CircleAvatar(
                              backgroundColor: Color(t.colorValue),
                              radius: 8),
                          const SizedBox(width: 8),
                          Expanded(
                              child: Text("${t.title} • ${state.kmFor(t)} км",
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600))),
                        ]),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Удаляет из вида только локальные линии; облачная GPS-история остаётся.
  /// «Новый трек»: линия начинается с этого момента, старые (в том числе
  /// кривые, до фильтра +94) точки скрываются НАВСЕГДА — отсечка живёт в prefs
  /// и переживает перезапуск. Данные в Supabase не удаляются: их можно
  /// выгрузить кнопкой «Экспорт GPX за день».
  Future<void> _clearVisibleTracks(BuildContext context) async {
    final teams = _visibleTeams(state)
        .where((t) =>
            state.selectedTeamIds.isEmpty || state.selectedTeamIds.contains(t.id))
        .toList();
    if (teams.isEmpty) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Трек: начать заново?'),
        content: Text(
          'Линии ${teams.length == 1 ? 'команды' : 'видимых команд'} начнутся с этого '
          'момента: старые точки больше не будут рисоваться даже после '
          'перезапуска приложения.\n\n'
          'В Supabase данные остаются — их можно выгрузить через «Экспорт GPX».',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'cancel'),
              child: const Text('Отмена')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'all'),
              child: const Text('Показать всю историю')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, 'new'),
              child: const Text('Новый трек')),
        ],
      ),
    );
    if (choice == 'new') {
      await state.newTrack(teamIds: teams.map((t) => t.id));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Трек начат заново. Старые точки скрыты.')));
      }
    } else if (choice == 'all') {
      await state.showFullTrackHistory(teamIds: teams.map((t) => t.id));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Показана вся история трека.')));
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
    final now = state.moscowNow;
    final day = await showDatePicker(
      context: context,
      initialDate: DateTime(now.year, now.month, now.day),
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1),
      helpText: 'Выберите московский день для GPX',
    );
    if (day == null || !context.mounted) return;
    // Без базы «Экспорт за день» раньше просто падал с «Bad state:
    // TimeoutException after 0:00:20» — и человек оставался без файла.
    // Телефон при этом хранит свой трек: выгружаем его.
    final online = AppConfig.isOnlineEnabled && state.canUseNetwork && state.netOk;
    if (!online) {
      await _exportLocalTrack(context, selectedTeam,
          reason: 'Нет связи с базой');
      return;
    }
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
        content: Text('GPX: ${result.pointCount} точек, '
            '${result.kilometers.toStringAsFixed(2)} км по GPS'
            '${result.maxSpeedKmh > 0 ? ', макс. ${result.maxSpeedKmh.toStringAsFixed(1)} км/ч' : ''}.'),
        duration: const Duration(seconds: 5),
      ));
    } on StateError {
      // База не ответила (таймаут/обрыв) — отдаём то, что записано здесь.
      if (!context.mounted) return;
      await _exportLocalTrack(context, selectedTeam,
          reason: 'База не ответила');
    } catch (_) {
      // Любая осечка базы (таймаут 20 с, обрыв, «Bad state») — не тупик:
      // отдаём трек, записанный на телефоне.
      if (!context.mounted) return;
      await _exportLocalTrack(context, selectedTeam,
          reason: 'База не ответила');
    }
  }

  /// GPX из точек на телефоне: работает без интернета и без базы.
  Future<void> _exportLocalTrack(BuildContext context, Team team,
      {required String reason}) async {
    final result = state.exportLocalTrackGpx(team);
    if (result.pointCount == 0) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('$reason. На этом телефоне точек трека нет — '
            'включите трекер и дождитесь GPS.'),
        duration: const Duration(seconds: 6),
      ));
      return;
    }
    final now = state.moscowNow;
    final date = '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    final safeTeam = team.title.replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_');
    try {
      await Share.shareXFiles(
        [
          XFile.fromData(
              Uint8List.fromList(utf8.encode(result.gpx)),
              mimeType: 'application/gpx+xml',
              name: 'toke_${safeTeam}_local_$date.gpx')
        ],
        subject: 'GPS-трек ${team.title} с телефона',
      );
    } catch (_) {
      // Поделиться не вышло (нет приложения) — не считаем это потерей трека.
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('$reason. Трек с телефона: ${result.pointCount} точек, '
          '${result.kilometers.toStringAsFixed(2)} км'
          '${result.maxSpeedKmh > 0 ? ', макс. ${result.maxSpeedKmh.toStringAsFixed(1)} км/ч' : ''}.'),
      duration: const Duration(seconds: 6),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (_, __) {
        // Просьба показать команду (кнопка «Показать на карте» в «Гонке»):
        // выделяем её в фильтре и подводим камеру по счётчику mapFocusSeq.
        if (state.mapFocusSeq != _handledFocusSeq) {
          _handledFocusSeq = state.mapFocusSeq;
          final fid = state.mapFocusTeamId;
          if (fid != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              state.clearTeamFilter();
              state.toggleTeamFilter(fid);
              _applyMapFocus(fid);
            });
          }
        }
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
            errorTileCallback: (tile, error, stackTrace) =>
                _onOnlineTileError(),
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
              // Нажатие на метку раскрывает короткую выноску с фамилиями,
              // командой и скоростью. Карточка команды — уже из выноски.
              onTap: () => setState(() {
                _calloutMemberTeamId = null;
                _calloutMemberIndex = null;
                _calloutTeamId = _calloutTeamId == t.id ? null : t.id;
              }),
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

        // Отдельные метки участников: у команды два телефона в разных
        // местах — видно, кто где. Подпись — фамилия, цвет — цвет команды.
        final memberFix = _findMemberFix(state);
        for (final t in _visibleTeams(state)) {
          if (state.selectedTeamIds.isNotEmpty &&
              !state.selectedTeamIds.contains(t.id)) {
            continue;
          }
          for (final info in state.teamMemberMarkers(t)) {
            final pos = info.position;
            if (pos == null) continue;
            final selected = _calloutMemberTeamId == t.id &&
                _calloutMemberIndex == info.memberIndex;
            markers.add(Marker(
              point: pos,
              width: 84,
              height: 26,
              child: GestureDetector(
                onTap: () => setState(() {
                  final same = _calloutMemberTeamId == t.id &&
                      _calloutMemberIndex == info.memberIndex;
                  _calloutTeamId = null;
                  _calloutMemberTeamId = same ? null : t.id;
                  _calloutMemberIndex = same ? null : info.memberIndex;
                }),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: info.stale
                        ? const Color(0xFFEDF1F5)
                        : Colors.white.withOpacity(0.96),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                        color: Color(t.colorValue)
                            .withOpacity(selected ? 1 : 0.55),
                        width: selected ? 2 : 1),
                  ),
                  child: Text(
                    info.who,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: info.stale
                            ? const Color(0xFF5B7288)
                            : const Color(0xFF12222F)),
                  ),
                ),
              ),
            ));
          }
        }

        // Выноска по участнику: та же карточка, но про одного человека.
        if (memberFix != null && _calloutMemberTeamId != null) {
          final team = _findTeam(_calloutMemberTeamId);
          final pos = memberFix.position;
          if (team != null && pos != null) {
            markers.add(Marker(
              point: pos,
              width: 236,
              height: 132,
              alignment: Alignment.topCenter,
              child: _MemberCallout(
                info: memberFix,
                team: team,
                onClose: () => setState(() {
                  _calloutMemberTeamId = null;
                  _calloutMemberIndex = null;
                }),
                onOpenCard: state.canEdit
                    ? () {
                        final id = team.id;
                        setState(() {
                          _calloutMemberTeamId = null;
                          _calloutMemberIndex = null;
                        });
                        showTeamSheet(context, state, id);
                      }
                    : null,
              ),
            ));
          }
        }

        // Выноска «кто · команда · скорость» по нажатой метке. Живёт в
        // координатах карты: двигается и масштабируется вместе с точкой.
        final calloutTeam = _findTeam(_calloutTeamId);
        if (calloutTeam != null) {
          markers.add(Marker(
            point: state.teamPosition(calloutTeam),
            width: 250,
            height: 190,
            alignment: Alignment.topCenter,
            child: _TeamCallout(
              team: calloutTeam,
              infos: state.teamMemberFixes(calloutTeam),
              teamSpeed: state.teamSpeedNow(calloutTeam),
              teamMaxSpeed: state.teamMaxSpeedKmh(calloutTeam.id),
              minutesAgo: state.fixAgeMinutes(calloutTeam.id),
              onClose: () => setState(() => _calloutTeamId = null),
              onOpenCard: state.canEdit
                  ? () {
                      final id = calloutTeam.id;
                      setState(() => _calloutTeamId = null);
                      showTeamSheet(context, state, id);
                    }
                  : null,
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
          final memberSegments = state.teamMemberTrackSegments(t);
          if (memberSegments.isEmpty) {
            // Линия команды рисуется кусками: на паузах (телефон не давал
            // GPS), на прыжках быстрее 45 м/с и на смене трека линия рвётся,
            // а не тянется прямой через лес.
            for (final segment in state.teamTrackSegments(t)) {
              if (segment.length < 2) continue;
              polylines.add(Polyline(
                  points: segment,
                  color: stale ? const Color(0xFF9AA9B8) : Color(t.colorValue),
                  strokeWidth: stale ? 2.5 : 4));
            }
          } else {
            // Две отдельные линии — по одной на каждый телефон/участника.
            for (var i = 0; i < memberSegments.length; i++) {
              for (final segment in memberSegments[i]) {
                if (segment.length < 2) continue;
                polylines.add(Polyline(
                    points: segment,
                    color: stale
                        ? const Color(0xFF9AA9B8)
                        : Color(t.colorValue).withOpacity(i == 0 ? 1 : .58),
                    strokeWidth: stale ? 2.5 : (i == 0 ? 4 : 3)));
              }
            }
          }

          // SOS — отдельная метка на своих координатах. В линию трека его
          // больше не подмешиваем: иначе линия уходила к месту нажатия и
          // возвращалась.
          final sosPos = state.sosPositionFor(t.id);
          if (sosPos != null && sosPos.length >= 2) {
            markers.add(Marker(
              point: LatLng(sosPos[0], sosPos[1]),
              width: 40,
              height: 40,
              child: const Tooltip(
                message: 'SOS',
                child: Icon(Icons.sos, color: Colors.red, size: 30),
              ),
            ));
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
                ]),
                if (state.role == AppRole.rider) ...[
                  const SizedBox(height: 4),
                  Row(children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => _exportDailyTrack(context),
                        icon: const Icon(Icons.file_download_outlined, size: 18),
                        label: const Text('Экспорт GPX'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _clearVisibleTracks(context),
                        icon: const Icon(Icons.restart_alt, size: 18),
                        label: const Text('Новый трек'),
                      ),
                    ),
                  ]),
                ],
                if (state.role == AppRole.staff) ...[
                  const SizedBox(height: 4),
                  Row(children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => _exportDailyTrack(context),
                        icon: const Icon(Icons.file_download_outlined, size: 18),
                        label: const Text('Экспорт GPX за день'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _clearVisibleTracks(context),
                        icon: const Icon(Icons.restart_alt, size: 18),
                        label: const Text('Новый трек'),
                      ),
                    ),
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
                      onTap: (tapPosition, point) {
                        if (_calloutTeamId != null ||
                            _calloutMemberTeamId != null) {
                          setState(() {
                            _calloutTeamId = null;
                            _calloutMemberTeamId = null;
                            _calloutMemberIndex = null;
                          });
                        }
                      },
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
                      onSelected: _selectLayer,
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
            // ── фильтр команд: компактная строка + раскрывающийся список ──
            Container(
              color: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(children: [
                const Icon(Icons.filter_alt, size: 16),
                const SizedBox(width: 6),
                const Expanded(
                    child: Text("Показать команды:",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.bold))),
                OutlinedButton(
                  onPressed: () => _showTeamFilterSheet(context, state),
                  style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      minimumSize: const Size(0, 36),
                      textStyle: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600)),
                  child: Text(state.selectedTeamIds.isEmpty
                      ? "все команды"
                      : "выбрано: ${state.selectedTeamIds.length}"),
                ),
              ]),
            ),
          ],
        );
      },
    );
  }
}

/// Короткая выноска на карте по нажатой метке команды.
///
/// Задача: одним нажатием на метку увидеть «кто · какая команда · как быстро»,
/// не открывая карточку команды. Данные — те же, что в треке: последний фикс
/// каждого телефона и максимальная скорость за сутки.
class _TeamCallout extends StatelessWidget {
  final Team team;
  final List<MapFixInfo> infos;
  final double? teamSpeed;
  final double teamMaxSpeed;
  final int? minutesAgo;
  final VoidCallback onClose;
  final VoidCallback? onOpenCard;

  const _TeamCallout({
    required this.team,
    required this.infos,
    required this.teamSpeed,
    required this.teamMaxSpeed,
    required this.minutesAgo,
    required this.onClose,
    required this.onOpenCard,
  });

  String _kmh(double? value) =>
      value == null ? '—' : '${value.toStringAsFixed(0)} км/ч';

  @override
  Widget build(BuildContext context) {
    final lines = infos.take(4).toList();
    final age = minutesAgo == null ? 'нет точек' : '$minutesAgo мин назад';
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Material(
          elevation: 6,
          borderRadius: BorderRadius.circular(10),
          color: Colors.white,
          child: Container(
            width: 240,
            padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                          color: Color(team.colorValue),
                          shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        team.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                    ),
                    InkWell(
                      onTap: onClose,
                      child: const Padding(
                        padding: EdgeInsets.all(2),
                        child: Icon(Icons.close, size: 15),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'Сейчас: ${_kmh(teamSpeed)} · $age',
                  style: const TextStyle(
                      fontSize: 11, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                if (lines.isEmpty)
                  const Text('Участники без точек трека',
                      style:
                          TextStyle(fontSize: 10.5, color: Color(0xFF5B7288)))
                else
                  for (final info in lines)
                    Text(
                      '${info.who} · ${_kmh(info.speedKmh)}'
                      '${info.maxSpeedKmh > 0 ? ' · макс ${info.maxSpeedKmh.toStringAsFixed(0)}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10.5),
                    ),
                if (teamMaxSpeed > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      'Максимум за сутки: ${teamMaxSpeed.toStringAsFixed(0)} км/ч',
                      style: const TextStyle(
                          fontSize: 10, color: Color(0xFF5B7288)),
                    ),
                  ),
                if (onOpenCard != null)
                  Align(
                    alignment: Alignment.centerRight,
                    child: SizedBox(
                      height: 26,
                      child: TextButton(
                        onPressed: onOpenCard,
                        style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 6)),
                        child: const Text('Карточка',
                            style: TextStyle(fontSize: 11)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const Icon(Icons.arrow_drop_down, size: 22, color: Colors.white),
      ],
    );
  }
}

/// Выноска по одному участнику: фамилия, команда и его собственная скорость.
///
/// Зачем отдельно от выноски команды: у команды бывает два телефона, и они
/// могут стоять в разных местах трассы. Метка с фамилией показывает, кто где,
/// а тап по ней — скорость именно этого человека.
class _MemberCallout extends StatelessWidget {
  final MapFixInfo info;
  final Team team;
  final VoidCallback onClose;
  final VoidCallback? onOpenCard;

  const _MemberCallout({
    required this.info,
    required this.team,
    required this.onClose,
    required this.onOpenCard,
  });

  String _kmh(double? value) =>
      value == null ? '—' : '${value.toStringAsFixed(0)} км/ч';

  @override
  Widget build(BuildContext context) {
    final age = info.minutesAgo == null
        ? 'время точки неизвестно'
        : info.stale
            ? '${info.minutesAgo} мин назад — точка старая'
            : '${info.minutesAgo} мин назад';
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Material(
          elevation: 6,
          borderRadius: BorderRadius.circular(10),
          color: Colors.white,
          child: Container(
            width: 226,
            padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                          color: Color(team.colorValue),
                          shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${info.who} · ${team.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                    ),
                    InkWell(
                      onTap: onClose,
                      child: const Padding(
                        padding: EdgeInsets.all(2),
                        child: Icon(Icons.close, size: 15),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'Сейчас: ${_kmh(info.speedKmh)}',
                  style: const TextStyle(
                      fontSize: 11, fontWeight: FontWeight.w700),
                ),
                Text(
                  age,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 10.5,
                      color: info.stale
                          ? Colors.red.shade700
                          : const Color(0xFF5B7288)),
                ),
                if (info.maxSpeedKmh > 0)
                  Text(
                    'Максимум за сутки: ${info.maxSpeedKmh.toStringAsFixed(0)} км/ч',
                    style: const TextStyle(
                        fontSize: 10, color: Color(0xFF5B7288)),
                  ),
                if (onOpenCard != null)
                  Align(
                    alignment: Alignment.centerRight,
                    child: SizedBox(
                      height: 26,
                      child: TextButton(
                        onPressed: onOpenCard,
                        style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 6)),
                        child: const Text('Карточка',
                            style: TextStyle(fontSize: 11)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const Icon(Icons.arrow_drop_down, size: 22, color: Colors.white),
      ],
    );
  }
}
