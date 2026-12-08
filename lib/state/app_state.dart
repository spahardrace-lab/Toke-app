import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../data/toke_data.dart';
import '../models/models.dart';

enum MapLayerType { osm, satellite, topo, dark }

/// Тип судейской записи так, как она лежит в Supabase (таблица `events`).
///   0 — приход на КП, 1 — уход с КП, 2 — ночёвка, 3 — SOS, 4 — ручная отметка
class JudgeEvent {
  final int? id;
  final String teamId;
  final int cpId;
  final int kind;
  final String timeLabel;
  final String comment;
  final double? lat;
  final double? lng;
  final String? imei;
  final String createdAt;

  JudgeEvent({
    this.id,
    required this.teamId,
    required this.cpId,
    required this.kind,
    required this.timeLabel,
    this.comment = '',
    this.lat,
    this.lng,
    this.imei,
    this.createdAt = '',
  });

  factory JudgeEvent.fromRow(Map<String, dynamic> r) => JudgeEvent(
        id: (r['id'] as num?)?.toInt(),
        teamId: (r['team_id'] ?? '').toString(),
        cpId: (r['cp_id'] as num?)?.toInt() ?? 0,
        kind: (r['kind'] as num?)?.toInt() ?? 4,
        timeLabel: (r['time_label'] ?? '').toString(),
        comment: (r['comment'] ?? '').toString(),
        lat: (r['lat'] as num?)?.toDouble(),
        lng: (r['lng'] as num?)?.toDouble(),
        imei: r['imei']?.toString(),
        createdAt: (r['created_at'] ?? '').toString(),
      );

  String get tag => kind == 0
      ? 'приход'
      : kind == 1
          ? 'уход'
          : kind == 2
              ? 'ночёвка'
              : kind == 3
                  ? '🆘 SOS'
                  : 'отметка';
}

/// Состояние приложения: команды, КП, журнал, симуляция,
/// офлайн-очередь, двусторонняя синхронизация с Supabase и правки справочников.
class AppState extends ChangeNotifier {
  /// Справочники берём из TokeData, но держим «живыми» — их можно править.
  List<Checkpoint> checkpoints = List<Checkpoint>.from(TokeData.checkpoints);
  List<Team> teams = TokeData.seedTeams();

  /// Журнал: только значимые события (приход/уход/SOS/ночёвка/ошибки).
  List<String> logEntries = [];

  /// Последние записи, пришедшие из облака (для вкладки «Связь»)
  List<JudgeEvent> incomingEvents = [];
  DateTime? lastIncomingAt;
  int remoteTeamsCount = 0;
  int remoteCpsCount = 0;

  Set<String> selectedTeamIds = {};
  int raceMinutes = 9 * 60 + 40;
  Timer? _simTimer;
  bool get simulating => _simTimer != null;

  MapLayerType mapLayer = MapLayerType.satellite;
  bool judgeUnlocked = false;

  /// null = главный судья (все КП), иначе ID конкретного КП
  int? judgeCpId;

  List<Map<String, dynamic>> pendingQueue = [];
  bool syncing = false;
  String? lastSyncStatus;
  int sentCount = 0;
  int receivedCount = 0;

  Map<String, List<LatLng>> liveTracks = {};
  /// Курсор по id: забираем из базы только записи новее этого номера.
  int _tracksCursor = 0;
  int _eventsCursor = 0;
  Timer? _liveTimer;

  /// Активные таймеры на КП: ключ "cpId:teamId" -> время прихода
  Map<String, DateTime> activeCpTimers = {};
  Timer? _uiTickTimer;

  /// GPS-трекер гонщика (переживает уход со вкладки)
  bool riderTracking = false;
  double? riderLastLat;
  double? riderLastLng;
  int riderPoints = 0;
  String riderTeamId = "";
  String riderImei = "";

  AppState() {
    _loadLocal();
    _uiTickTimer =
        Timer.periodic(const Duration(seconds: 1), (_) => notifyListeners());
    if (AppConfig.isOnlineEnabled) {
      pullFromCloud();
      // 60 секунд — компромисс: свежесть треков и трафик.
      // Меняется здесь одной цифрой.
      _liveTimer = Timer.periodic(
          const Duration(seconds: AppConfig.pollSeconds),
          (_) => pullFromCloud());
    }
  }

  // ───────────────────────── локальное хранилище ─────────────────────────

  Future<void> _loadLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      final rawQueue = prefs.getString('toke_pending_queue');
      if (rawQueue != null) {
        pendingQueue = List<Map<String, dynamic>>.from(jsonDecode(rawQueue));
      }

      final rawTeams = prefs.getString('toke_teams_v2');
      if (rawTeams != null) {
        final rows = (jsonDecode(rawTeams) as List).cast<Map<String, dynamic>>();
        if (rows.isNotEmpty) {
          teams = rows.map(_teamFromRow).toList();
        }
      }

      final rawCps = prefs.getString('toke_cps_v2');
      if (rawCps != null) {
        final rows = (jsonDecode(rawCps) as List).cast<Map<String, dynamic>>();
        if (rows.isNotEmpty) checkpoints = rows.map(_cpFromRow).toList();
      }

      final rawLog = prefs.getString('toke_log_v2');
      if (rawLog != null) {
        logEntries = List<String>.from(jsonDecode(rawLog));
      }
      if (logEntries.isEmpty) {
        logEntries = [
          "Готово к работе. Журнал пока пуст — здесь будут приходы, уходы и SOS.",
        ];
      }

      notifyListeners();
      if (AppConfig.isOnlineEnabled && pendingQueue.isNotEmpty) syncPending();
    } catch (_) {}
  }

  Future<void> _saveLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('toke_pending_queue', jsonEncode(pendingQueue));
      await prefs.setString(
          'toke_teams_v2', jsonEncode(teams.map(_teamToRow).toList()));
      await prefs.setString(
          'toke_cps_v2', jsonEncode(checkpoints.map(_cpToRow).toList()));
      await prefs.setString('toke_log_v2', jsonEncode(logEntries));
    } catch (_) {}
  }

  Future<void> _saveQueue() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('toke_pending_queue', jsonEncode(pendingQueue));
    } catch (_) {}
  }

  Map<String, dynamic> _teamToRow(Team t) => {
        'id': t.id,
        'name': t.name,
        'members': t.members,
        'start_number': t.startNumber,
        'color': t.colorValue,
        'progress': t.progress,
        'status': t.status,
      };

  Team _teamFromRow(Map<String, dynamic> r) => Team(
        id: r['id'].toString(),
        name: (r['name'] ?? '').toString(),
        members: (r['members'] ?? '').toString(),
        startNumber: (r['start_number'] as num?)?.toInt() ?? 0,
        colorValue: (r['color'] as num?)?.toInt() ?? 0xFF0E4A7A,
        progress: (r['progress'] as num?)?.toDouble() ?? 0,
        status: (r['status'] ?? 'На дистанции').toString(),
      );

  Map<String, dynamic> _cpToRow(Checkpoint c) => {
        'id': c.id,
        'name': c.name,
        'short': c.shortName,
        'km': c.km,
        'serviced': c.serviced,
        'stop': c.stopMin,
        'lat': c.lat,
        'lng': c.lng,
      };

  Checkpoint _cpFromRow(Map<String, dynamic> r) => Checkpoint(
        id: (r['id'] as num).toInt(),
        name: (r['name'] ?? '').toString(),
        shortName: (r['short'] ?? '').toString(),
        km: (r['km'] as num?)?.toInt() ?? 0,
        serviced: r['serviced'] == true,
        stopMin: (r['stop'] as num?)?.toInt() ?? 0,
        lat: (r['lat'] as num?)?.toDouble() ?? 0,
        lng: (r['lng'] as num?)?.toDouble() ?? 0,
      );

  // ───────────────────────────── карта / слои ─────────────────────────────

  void setMapLayer(MapLayerType layer) {
    mapLayer = layer;
    notifyListeners();
  }

  // ─────────────────────────────── судья ───────────────────────────────

  bool unlockJudge(String pin) {
    final p = pin.trim();
    if (p == AppConfig.masterJudgePin) {
      judgeUnlocked = true;
      judgeCpId = null;
      notifyListeners();
      return true;
    }
    if (AppConfig.cpPins.containsKey(p)) {
      judgeUnlocked = true;
      judgeCpId = AppConfig.cpPins[p];
      notifyListeners();
      return true;
    }
    return false;
  }

  void lockJudge() {
    judgeUnlocked = false;
    judgeCpId = null;
    notifyListeners();
  }

  List<Checkpoint> get servicedCheckpoints =>
      checkpoints.where((c) => c.serviced).toList();

  String get clockLabel {
    final total = 10 * 60 + raceMinutes;
    final day = 3 + (total ~/ (24 * 60));
    final hh = (total % (24 * 60)) ~/ 60;
    final mm = total % 60;
    return "${day.toString().padLeft(2, '0')}.03 ${hh.toString().padLeft(2, '0')}:${mm.toString().padLeft(2, '0')}";
  }

  /// Позиция команды: живой GPS из базы, иначе интерполяция по маршруту.
  LatLng teamPosition(Team t) {
    final live = liveTracks[t.id];
    if (live != null && live.isNotEmpty) return live.last;
    if (checkpoints.isEmpty) return const LatLng(62.0, 35.0);
    final maxP = (checkpoints.length - 1).toDouble();
    final p = t.progress.clamp(0.0, maxP);
    final i = p.floor();
    final f = p - i;
    if (i >= checkpoints.length - 1) return checkpoints.last.position;
    final a = checkpoints[i].position;
    final b = checkpoints[i + 1].position;
    return LatLng(a.latitude + (b.latitude - a.latitude) * f,
        a.longitude + (b.longitude - a.longitude) * f);
  }

  List<LatLng> teamTrack(Team t) {
    final live = liveTracks[t.id];
    if (live != null && live.isNotEmpty) return live;
    final pts = <LatLng>[];
    final upto = t.progress.floor().clamp(0, checkpoints.length - 1);
    for (int i = 0; i <= upto; i++) {
      pts.add(checkpoints[i].position);
    }
    pts.add(teamPosition(t));
    return pts;
  }

  /// Километры команды по ближайшему пройденному КП (реальный маршрут).
  int kmFor(Team t) {
    if (checkpoints.isEmpty) return 0;
    final idx = t.progress.floor().clamp(0, checkpoints.length - 1);
    return checkpoints[idx].km;
  }

  /// КП, к которому команда едет следующей.
  Checkpoint nextCp(Team t) {
    if (checkpoints.isEmpty) {
      return Checkpoint(
          id: 0, name: "—", shortName: "—", serviced: false, km: 0, lat: 0, lng: 0);
    }
    final idx = (t.progress.floor() + 1).clamp(0, checkpoints.length - 1);
    return checkpoints[idx];
  }

  void toggleTeamFilter(String id) {
    if (selectedTeamIds.contains(id)) {
      selectedTeamIds.remove(id);
    } else {
      selectedTeamIds.add(id);
    }
    notifyListeners();
  }

  void clearTeamFilter() {
    selectedTeamIds.clear();
    notifyListeners();
  }

  // ───────────────────────── отметки судьи ─────────────────────────

  Future<void> addVisit({
    required int cpId,
    required String teamId,
    required bool isArrival,
    String? comment,
  }) async {
    final t = teams.firstWhere((e) => e.id == teamId);
    final c = checkpoints.firstWhere((e) => e.id == cpId);
    final now = clockLabel;
    Visit? v;
    for (final x in t.visits) {
      if (x.cpId == cpId) v = x;
    }
    v ??= Visit(cpId: cpId);
    if (!t.visits.contains(v)) t.visits.add(v);
    if (isArrival) {
      v.arrival = now;
      activeCpTimers['${cpId}_$teamId'] = DateTime.now();
    } else {
      v.departure = now;
      activeCpTimers.remove('${cpId}_$teamId');
    }
    if (comment != null && comment.isNotEmpty) v.comment = comment;

    final targetIdx = checkpoints.indexWhere((e) => e.id == cpId);
    if (targetIdx > t.progress) t.progress = targetIdx.toDouble();
    if (checkpoints.isNotEmpty && targetIdx == checkpoints.length - 1) {
      t.status = "Финиш ✅";
    }

    logEntries.insert(0,
        "$now — ${t.title}: ${isArrival ? 'приход' : 'уход'} на КП ${c.name}${comment != null && comment.isNotEmpty ? ' • $comment' : ''}");
    _trimLog();

    pendingQueue.add({
      'team_id': teamId,
      'cp_id': cpId,
      'kind': isArrival ? 0 : 1,
      'time_label': now,
      'comment': comment ?? '',
      'lat': c.lat,
      'lng': c.lng,
      'created_at': DateTime.now().toIso8601String(),
    });
    await _saveLocal();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) await syncPending();
  }

  Future<void> addNight(String teamId) async {
    final t = teams.firstWhere((e) => e.id == teamId);
    final pos = teamPosition(t);
    t.nights.add(NightStop(
      position: pos,
      arrival: clockLabel,
      departure: "—",
      label: "Ночёвка ${t.nights.length + 1}",
    ));
    logEntries.insert(0, "$clockLabel — ${t.title}: ночёвка (точка на треке)");
    _trimLog();

    pendingQueue.add({
      'team_id': teamId,
      'cp_id': 0,
      'kind': 2,
      'time_label': clockLabel,
      'comment': 'ночёвка',
      'lat': pos.latitude,
      'lng': pos.longitude,
      'created_at': DateTime.now().toIso8601String(),
    });
    await _saveLocal();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) await syncPending();
  }

  Future<void> addTrackPoint({
    required String teamId,
    required String imei,
    required double lat,
    required double lng,
  }) async {
    pendingQueue.add({
      'team_id': teamId,
      'cp_id': 0,
      'kind': 5, // GPS-точка
      'time_label': clockLabel,
      'comment': '',
      'lat': lat,
      'lng': lng,
      'imei': imei,
      'created_at': DateTime.now().toIso8601String(),
    });
    // Локально сразу показываем трек, чтобы не ждать облака
    liveTracks.putIfAbsent(teamId, () => []).add(LatLng(lat, lng));
    await _saveQueue();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) await syncPending();
  }

  Future<void> sendSos({
    required String teamId,
    required double lat,
    required double lng,
  }) async {
    final t = teams.firstWhere((e) => e.id == teamId);
    final msg = "🆘 SOS! ${t.title}";
    logEntries.insert(0,
        "$clockLabel — $msg (${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)})");
    _trimLog();
    t.status = "🆘 SOS!";
    pendingQueue.add({
      'team_id': teamId,
      'cp_id': 0,
      'kind': 3,
      'time_label': clockLabel,
      'comment': msg,
      'lat': lat,
      'lng': lng,
      'created_at': DateTime.now().toIso8601String(),
    });
    await _saveLocal();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) await syncPending();
  }

  /// Номер последней записи в базе — чтобы не забирать одно и то же дважды.
  int _lastEventId = 0;

  /// Отметить событие прочитанным (судья нажал «Принять»).
  Future<void> ackEvent(int eventId) async {
    if (!AppConfig.isOnlineEnabled) return;
    try {
      await http.patch(
        Uri.parse('$_eventsUrl?id=eq.$eventId'),
        headers: {
          ..._supabaseHeaders(json: true),
          'Prefer': 'return=minimal',
        },
        body: jsonEncode({'acked': true}),
      );
    } catch (_) {}
  }

  void _trimLog() {
    if (logEntries.length > 200) {
      logEntries = logEntries.sublist(0, 200);
    }
  }

  /// Убрать автоматические ошибки связи из журнала (кнопка «Очистить»).
  void clearLog() {
    logEntries = ["Журнал очищен"];
    notifyListeners();
    _saveLocal();
  }

  // ───────────────────── команды: добавление / правка ─────────────────────

  Future<void> addTeam({
    required String name,
    String members = "",
    int startNumber = 0,
  }) async {
    final base = name.trim().isEmpty ? "Команда" : name.trim();
    final id = _slug(base) +
        (startNumber > 0 ? "-$startNumber" : "") +
        (teams.any((t) => t.id == _slug(base)) ? "-${teams.length + 1}" : "");
    final color =
        TokeData.teamColors[teams.length % TokeData.teamColors.length];
    teams.add(Team(
      id: id,
      name: base,
      members: members,
      startNumber: startNumber,
      colorValue: color,
      progress: 0,
      status: "На дистанции",
    ));
    logEntries.insert(0, "$clockLabel — добавлена команда ${teams.last.title}");
    notifyListeners();
    await _saveLocal();
  }

  Future<void> updateTeam(
    String id, {
    String? name,
    String? members,
    int? startNumber,
    int? colorValue,
    String? status,
  }) async {
    final t = teams.firstWhere((e) => e.id == id);
    if (name != null && name.trim().isNotEmpty) t.name = name.trim();
    if (members != null) t.members = members;
    if (startNumber != null) t.startNumber = startNumber;
    if (colorValue != null) t.colorValue = colorValue;
    if (status != null) t.status = status;
    notifyListeners();
    await _saveLocal();
  }

  Future<void> deleteTeam(String id) async {
    teams.removeWhere((t) => t.id == id);
    selectedTeamIds.remove(id);
    notifyListeners();
    await _saveLocal();
  }

  /// Ручной сдвиг прогресса (если GPS от команды ещё не пришёл).
  Future<void> setTeamProgress(String id, double progress) async {
    final t = teams.firstWhere((e) => e.id == id);
    t.progress = progress.clamp(0.0, (checkpoints.length - 1).toDouble());
    notifyListeners();
    await _saveLocal();
  }

  String _slug(String s) {
    const map = {
      'а': 'a', 'б': 'b', 'в': 'v', 'г': 'g', 'д': 'd', 'е': 'e', 'ё': 'e',
      'ж': 'zh', 'з': 'z', 'и': 'i', 'й': 'y', 'к': 'k', 'л': 'l', 'м': 'm',
      'н': 'n', 'о': 'o', 'п': 'p', 'р': 'r', 'с': 's', 'т': 't', 'у': 'u',
      'ф': 'f', 'х': 'h', 'ц': 'c', 'ч': 'ch', 'ш': 'sh', 'щ': 'sch', 'ъ': '',
      'ы': 'y', 'ь': '', 'э': 'e', 'ю': 'yu', 'я': 'ya', ' ': '-',
    };
    final out = StringBuffer();
    for (final ch in s.toLowerCase().split('')) {
      out.write(map[ch] ?? (RegExp(r'[a-z0-9-]').hasMatch(ch) ? ch : ''));
    }
    final v = out.toString().replaceAll(RegExp(r'-+'), '-');
    return v.isEmpty ? 'team-${DateTime.now().millisecondsSinceEpoch % 10000}' : v;
  }

  // ─────────────────────── КП: добавление / правка ───────────────────────

  Future<void> addCheckpoint({
    required String name,
    String shortName = "",
    required int km,
    required bool serviced,
    required double lat,
    required double lng,
    int stopMin = 0,
  }) async {
    final id = checkpoints.isEmpty
        ? 1
        : checkpoints
                .map((c) => c.id)
                .reduce((a, b) => a > b ? a : b) +
            1;
    checkpoints.add(Checkpoint(
      id: id,
      name: name.trim().isEmpty ? "КП $id" : name.trim(),
      shortName: shortName.trim().isEmpty ? "КП $id" : shortName.trim(),
      km: km,
      serviced: serviced,
      stopMin: stopMin,
      lat: lat,
      lng: lng,
    ));
    checkpoints.sort((a, b) => a.km.compareTo(b.km));
    logEntries.insert(0, "$clockLabel — добавлен КП $id «${name.trim()}»");
    notifyListeners();
    await _saveLocal();
  }

  Future<void> updateCheckpoint(
    int id, {
    String? name,
    String? shortName,
    int? km,
    bool? serviced,
    int? stopMin,
    double? lat,
    double? lng,
  }) async {
    final c = checkpoints.firstWhere((e) => e.id == id);
    if (name != null && name.trim().isNotEmpty) c.name = name.trim();
    if (shortName != null && shortName.trim().isNotEmpty) {
      c.shortName = shortName.trim();
    }
    if (km != null) c.km = km;
    if (serviced != null) c.serviced = serviced;
    if (stopMin != null) c.stopMin = stopMin;
    if (lat != null) c.lat = lat;
    if (lng != null) c.lng = lng;
    checkpoints.sort((a, b) => a.km.compareTo(b.km));
    notifyListeners();
    await _saveLocal();
  }

  Future<void> deleteCheckpoint(int id) async {
    checkpoints.removeWhere((c) => c.id == id);
    notifyListeners();
    await _saveLocal();
  }

  Future<void> resetDirectories() async {
    checkpoints = List<Checkpoint>.from(TokeData.checkpoints);
    teams = TokeData.seedTeams();
    selectedTeamIds.clear();
    activeCpTimers.clear();
    notifyListeners();
    await _saveLocal();
  }

  // ─────────────────────────── обмен с облаком ───────────────────────────

  Map<String, String> _supabaseHeaders({bool json = false}) {
    final h = <String, String>{'apikey': AppConfig.supabaseAnonKey};
    if (!AppConfig.supabaseAnonKey.startsWith('sb_publishable_')) {
      h['Authorization'] = 'Bearer ${AppConfig.supabaseAnonKey}';
    }
    if (json) {
      h['Content-Type'] = 'application/json';
      h['Prefer'] = 'return=minimal';
    }
    return h;
  }

  String get _eventsUrl => '${AppConfig.supabaseUrl}/rest/v1/events';
  String get _teamsUrl => '${AppConfig.supabaseUrl}/rest/v1/teams';
  String get _cpsUrl => '${AppConfig.supabaseUrl}/rest/v1/checkpoints';

  Future<void> syncPending() async {
    if (!AppConfig.isOnlineEnabled || pendingQueue.isEmpty || syncing) return;
    syncing = true;
    notifyListeners();
    final remaining = <Map<String, dynamic>>[];
    String? lastErr;
    for (final item in pendingQueue) {
      try {
        final res = await http.post(
          Uri.parse(_eventsUrl),
          headers: _supabaseHeaders(json: true),
          body: jsonEncode(item),
        );
        if (res.statusCode < 200 || res.statusCode >= 300) {
          remaining.add(item);
          lastErr = 'HTTP ${res.statusCode}: ${res.body}';
        } else {
          sentCount++;
        }
      } catch (e) {
        remaining.add(item);
        lastErr = 'Сеть: $e';
      }
    }
    pendingQueue = remaining;
    await _saveQueue();
    syncing = false;
    if (pendingQueue.isEmpty) {
      lastSyncStatus = 'Отправлено ✅ ($sentCount)';
    } else {
      lastSyncStatus = 'Не ушло ${pendingQueue.length}: ${lastErr ?? ""}';
      logEntries.insert(0, "$clockLabel — связь: $lastSyncStatus");
      _trimLog();
    }
    notifyListeners();
  }

  /// Забираем из облака: треки, отметки других судей, состав команд, КП.
  Future<void> pullFromCloud() async {
    if (!AppConfig.isOnlineEnabled) return;
    try {
      // 1) GPS-треки — ТОЛЬКО новые точки (id больше курсора).
      //    Иначе каждые 15 секунд качались бы все 2000 точек заново (~150 КБ).
      final resTracks = await http.get(
        Uri.parse('$_eventsUrl?select=id,team_id,lat,lng&kind=eq.5'
            '&id=gt.$_tracksCursor&order=id.asc&limit=500'),
        headers: _supabaseHeaders(),
      );
      if (resTracks.statusCode >= 200 && resTracks.statusCode < 300) {
        final List data = jsonDecode(resTracks.body);
        for (final row in data.cast<Map<String, dynamic>>()) {
          final id = (row['id'] as num?)?.toInt() ?? 0;
          final tid = row['team_id'] as String?;
          final lat = (row['lat'] as num?)?.toDouble();
          final lng = (row['lng'] as num?)?.toDouble();
          if (id > _tracksCursor) _tracksCursor = id;
          if (tid != null && lat != null && lng != null) {
            final list = liveTracks.putIfAbsent(tid, () => []);
            // не дублируем одну и ту же точку
            if (list.isEmpty ||
                list.last.latitude != lat ||
                list.last.longitude != lng) {
              list.add(LatLng(lat, lng));
              if (list.length > 4000) list.removeRange(0, list.length - 4000);
            }
          }
        }
      }

      // 2) Отметки судей и SOS
      final resEvents = await http.get(
        Uri.parse('$_eventsUrl?select=*&kind=in.(0,1,2,3,4)'
            '&id=gt.$_eventsCursor&order=id.asc&limit=100'),
        headers: _supabaseHeaders(),
      );
      if (resEvents.statusCode >= 200 && resEvents.statusCode < 300) {
        final List data = jsonDecode(resEvents.body);
        final events = data
            .cast<Map<String, dynamic>>()
            .map(JudgeEvent.fromRow)
            .toList();
        incomingEvents = events;
        lastIncomingAt = DateTime.now();
        receivedCount += events.length;
        for (final e in events) {
          final id = e.id ?? 0;
          if (id > _eventsCursor) _eventsCursor = id;
        }
        final maxId = events
            .map((e) => e.id ?? 0)
            .fold<int>(0, (a, b) => a > b ? a : b);
        if (maxId > _lastEventId) _lastEventId = maxId;
        _applyRemote(events);
      }

      // 3) Состав команд (если главный судья вёл его на другом телефоне)
      final resTeams = await http.get(
        Uri.parse('$_teamsUrl?select=*'),
        headers: _supabaseHeaders(),
      );
      if (resTeams.statusCode >= 200 && resTeams.statusCode < 300) {
        final List data = jsonDecode(resTeams.body);
        remoteTeamsCount = data.length;
        for (final row in data.cast<Map<String, dynamic>>()) {
          final id = row['id'].toString();
          if (teams.any((t) => t.id == id)) continue;
          teams.add(Team(
            id: id,
            name: (row['name'] ?? id).toString(),
            members: (row['members'] ?? '').toString(),
            startNumber: (row['start_number'] as num?)?.toInt() ?? 0,
            colorValue:
                (row['color'] as num?)?.toInt() ?? TokeData.teamColors[0],
            progress: 0,
            status: "На дистанции",
          ));
        }
      }

      // 4) Справочник КП (если его правили на другом телефоне)
      final resCps = await http.get(
        Uri.parse('$_cpsUrl?select=*'),
        headers: _supabaseHeaders(),
      );
      if (resCps.statusCode >= 200 && resCps.statusCode < 300) {
        final List data = jsonDecode(resCps.body);
        remoteCpsCount = data.length;
        if (data.isNotEmpty) {
          checkpoints = data
              .cast<Map<String, dynamic>>()
              .map(_cpFromRow)
              .toList()
            ..sort((a, b) => a.km.compareTo(b.km));
        }
      }

      notifyListeners();
    } catch (e) {
      lastSyncStatus = 'Приём: $e';
      notifyListeners();
    }
  }

  Set<String> _appliedKeys = {};

  void _applyRemote(List<JudgeEvent> events) {
    for (final ev in events) {
      final key = '${ev.teamId}|${ev.cpId}|${ev.kind}|${ev.timeLabel}|${ev.comment}';
      if (_appliedKeys.contains(key)) continue;
      _appliedKeys.add(key);

      Team? team;
      for (final t in teams) {
        if (t.id == ev.teamId) team = t;
      }
      if (team == null) continue;

      final idx = checkpoints.indexWhere((c) => c.id == ev.cpId);

      switch (ev.kind) {
        case 0: // приход
        case 1: // уход
          if (idx < 0) break;
          Visit? v;
          for (final x in team.visits) {
            if (x.cpId == ev.cpId) v = x;
          }
          v ??= Visit(cpId: ev.cpId);
          if (!team.visits.contains(v)) team.visits.add(v);
          if (ev.kind == 0) {
            v.arrival ??= ev.timeLabel;
          } else {
            v.departure ??= ev.timeLabel;
          }
          if (idx > team.progress) team.progress = idx.toDouble();
          if (idx == checkpoints.length - 1) team.status = "Финиш ✅";
          final cpName = checkpoints[idx].name;
          logEntries.insert(0,
              "${ev.timeLabel} — ${team.title}: ${ev.kind == 0 ? 'приход' : 'уход'} на КП $cpName (судья)");
          _trimLog();
          break;
        case 2: // ночёвка
          if (ev.lat != null && ev.lng != null) {
            if (!team.nights.any((n) =>
                n.arrival == ev.timeLabel)) {
              team.nights.add(NightStop(
                position: LatLng(ev.lat!, ev.lng!),
                arrival: ev.timeLabel,
                departure: "—",
                label: "Ночёвка ${team.nights.length + 1}",
              ));
              logEntries.insert(
                  0, "${ev.timeLabel} — ${team.title}: ночёвка (гонщик)");
              _trimLog();
            }
          }
          break;
        case 3: // SOS
          team.status = "🆘 SOS!";
          logEntries.insert(0,
              "${ev.timeLabel} — 🆘 SOS! ${team.title}${ev.lat != null ? ' (${ev.lat!.toStringAsFixed(4)}, ${ev.lng!.toStringAsFixed(4)})' : ''}");
          _trimLog();
          if (ev.lat != null && ev.lng != null) {
            liveTracks.putIfAbsent(team.id, () => []).add(LatLng(ev.lat!, ev.lng!));
          }
          break;
        case 4: // ручная отметка
          logEntries.insert(0, "${ev.timeLabel} — ${team.title}: ${ev.comment}");
          _trimLog();
          break;
      }
    }
  }

  /// Отправить справочник команд и КП в облако (кнопка в «Связь»).
  Future<void> pushDirectories() async {
    if (!AppConfig.isOnlineEnabled) return;
    syncing = true;
    notifyListeners();
    String? err;
    for (final t in teams) {
      try {
        final res = await http.post(
          Uri.parse('$_teamsUrl?on_conflict=id'),
          headers: {..._supabaseHeaders(json: true), 'Prefer': 'resolution=merge-duplicates'},
          body: jsonEncode(_teamToRow(t)),
        );
        if (res.statusCode >= 300) err = 'команды HTTP ${res.statusCode}';
      } catch (e) {
        err = 'команды: $e';
      }
    }
    for (final c in checkpoints) {
      try {
        final res = await http.post(
          Uri.parse('$_cpsUrl?on_conflict=id'),
          headers: {..._supabaseHeaders(json: true), 'Prefer': 'resolution=merge-duplicates'},
          body: jsonEncode(_cpToRow(c)),
        );
        if (res.statusCode >= 300) err = 'КП HTTP ${res.statusCode}';
      } catch (e) {
        err = 'КП: $e';
      }
    }
    syncing = false;
    lastSyncStatus = err == null
        ? 'Справочники загружены ✅ (${teams.length} команд, ${checkpoints.length} КП)'
        : 'Ошибка: $err';
    logEntries.insert(0, "$clockLabel — $lastSyncStatus");
    _trimLog();
    notifyListeners();
  }

  // ───────────────────────────── симуляция ─────────────────────────────

  void toggleSimulation() {
    if (_simTimer != null) {
      _simTimer!.cancel();
      _simTimer = null;
    } else {
      _simTimer = Timer.periodic(const Duration(milliseconds: 1600), (_) {
        raceMinutes += 23;
        final maxP = (checkpoints.length - 1).toDouble();
        for (final t in teams) {
          if (t.status.startsWith("Финиш")) continue;
          final speed = t.id == "severyane"
              ? 0.22
              : t.id == "veterok"
                  ? 0.19
                  : t.id == "ginger"
                      ? 0.17
                      : 0.12;
          t.progress = (t.progress + speed).clamp(0.0, maxP);
          if (t.progress >= maxP) t.status = "Финиш ✅";
          final cpIdx = t.progress.floor() + 1;
          if (cpIdx >= 0 && cpIdx < checkpoints.length) {
            final c = checkpoints[cpIdx];
            final has = t.visits.any((v) => v.cpId == c.id);
            if (c.serviced && !has) {
              t.visits.add(
                  Visit(cpId: c.id, arrival: clockLabel, departure: clockLabel));
              logEntries.insert(0,
                  "$clockLabel — ${t.title}: авто-отметка на КП ${c.name} (симуляция)");
              _trimLog();
            }
          }
        }
        notifyListeners();
      });
    }
    notifyListeners();
  }

  void resetDemo() {
    _simTimer?.cancel();
    _simTimer = null;
    teams = TokeData.seedTeams();
    raceMinutes = 9 * 60 + 40;
    selectedTeamIds.clear();
    activeCpTimers.clear();
    logEntries = ["Симуляция сброшена"];
    notifyListeners();
  }

  // ───────────────────── GPS-трекер гонщика (в фоне) ─────────────────────

  Timer? _riderTimer;

  Future<String?> startRiderTracking(
      {required String teamId, required String imei}) async {
    LocationPermission perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      return "Нет разрешения на GPS — включите геолокацию для приложения";
    }
    riderTeamId = teamId;
    riderImei = imei;
    riderTracking = true;
    riderPoints = 0;
    notifyListeners();
    await _recordRiderPoint();
    _riderTimer = Timer.periodic(
        const Duration(seconds: AppConfig.riderIntervalSeconds),
        (_) => _recordRiderPoint());
    return null;
  }

  void stopRiderTracking() {
    _riderTimer?.cancel();
    _riderTimer = null;
    riderTracking = false;
    notifyListeners();
  }

  Future<void> _recordRiderPoint() async {
    try {
      final pos = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high);
      riderLastLat = pos.latitude;
      riderLastLng = pos.longitude;
      riderPoints++;
      notifyListeners();
      await addTrackPoint(
        teamId: riderTeamId,
        imei: riderImei,
        lat: pos.latitude,
        lng: pos.longitude,
      );
    } catch (e) {
      logEntries.insert(0, "$clockLabel — GPS: ошибка $e");
      _trimLog();
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _simTimer?.cancel();
    _liveTimer?.cancel();
    _uiTickTimer?.cancel();
    _riderTimer?.cancel();
    super.dispose();
  }
}
