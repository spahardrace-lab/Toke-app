import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config.dart';
import '../data/toke_data.dart';
import '../models/models.dart';

enum MapLayerType { osm, satellite, topo }

/// Состояние приложения: команды, КП, журнал, симуляция,
/// офлайн-очередь судейских отметок и синхронизация с Supabase.
class AppState extends ChangeNotifier {
  final List<Checkpoint> checkpoints = TokeData.checkpoints;
  List<Team> teams = TokeData.seedTeams();
  List<String> logEntries = [
    "03.03 19:20 — Северяне: приход на КП КИЖИ (судья)",
    "03.03 17:40 — Северяне: ночёвка (SMS от команды)",
    "03.03 15:02 — Ветер.ок: уход с КП Пяльма-1",
  ];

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
  Map<String, List<LatLng>> liveTracks = {};
  Timer? _liveTimer;
  /// Активные таймеры на КП: ключ "cpId_teamId" -> время прихода
  Map<String, DateTime> activeCpTimers = {};
  Timer? _uiTickTimer;

  AppState() {
    _loadQueue();
    _uiTickTimer =
        Timer.periodic(const Duration(seconds: 1), (_) => notifyListeners());
    if (AppConfig.isOnlineEnabled) {
      fetchLiveFromSupabase();
      _liveTimer = Timer.periodic(
          const Duration(seconds: 15), (_) => fetchLiveFromSupabase());
    }
  }

  Future<void> _loadQueue() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('toke_pending_queue');
      if (raw != null) {
        pendingQueue = List<Map<String, dynamic>>.from(jsonDecode(raw));
        notifyListeners();
        if (AppConfig.isOnlineEnabled && pendingQueue.isNotEmpty) {
          syncPending();
        }
      }
    } catch (_) {}
  }

  Future<void> _saveQueue() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('toke_pending_queue', jsonEncode(pendingQueue));
    } catch (_) {}
  }

  void setMapLayer(MapLayerType layer) {
    mapLayer = layer;
    notifyListeners();
  }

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

  String get clockLabel {
    final total = 10 * 60 + raceMinutes;
    final day = 3 + (total ~/ (24 * 60));
    final hh = (total % (24 * 60)) ~/ 60;
    final mm = total % 60;
    return "${day.toString().padLeft(2, '0')}.03 ${hh.toString().padLeft(2, '0')}:${mm.toString().padLeft(2, '0')}";
  }

  LatLng teamPosition(Team t) {
    final live = liveTracks[t.id];
    if (live != null && live.isNotEmpty) return live.last;
    final p = t.progress.clamp(0.0, 20.0);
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
    t.progress = t.progress > (cpId - 1) ? t.progress : (cpId - 1).toDouble();
    if (cpId == 21) t.status = "Финиш ✅";
    logEntries.insert(0,
        "$now — ${t.name}: ${isArrival ? 'приход' : 'уход'} на КП ${c.name}${comment != null && comment.isNotEmpty ? ' • $comment' : ''}");

    // Сохраняем в офлайн-очередь и пытаемся отправить в Supabase
    pendingQueue.add({
      'type': 'visit',
      'team_id': teamId,
      'cp_id': cpId,
      'is_arrival': isArrival,
      'time_label': now,
      'comment': comment ?? '',
      'created_at': DateTime.now().toIso8601String(),
    });
    await _saveQueue();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) {
      await syncPending();
    }
  }

  Future<void> addNight(String teamId) async {
    final t = teams.firstWhere((e) => e.id == teamId);
    final pos = teamPosition(t);
    final nightPos = LatLng(pos.latitude + 0.02, pos.longitude + 0.02);
    t.nights.add(NightStop(
      position: nightPos,
      arrival: clockLabel,
      departure: "—",
      label: "Ночёвка ${t.nights.length + 1}",
    ));
    logEntries.insert(0, "$clockLabel — ${t.name}: ночёвка (точка на треке)");

    pendingQueue.add({
      'type': 'night',
      'team_id': teamId,
      'lat': nightPos.latitude,
      'lng': nightPos.longitude,
      'time_label': clockLabel,
      'created_at': DateTime.now().toIso8601String(),
    });
    await _saveQueue();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) {
      await syncPending();
    }
  }

  Future<void> addTrackPoint({
    required String teamId,
    required String imei,
    required double lat,
    required double lng,
  }) async {
    logEntries.insert(
        0, "$clockLabel — GPS [$teamId]: ${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}");
    pendingQueue.add({
      'type': 'track',
      'team_id': teamId,
      'imei': imei,
      'lat': lat,
      'lng': lng,
      'recorded_at': DateTime.now().toIso8601String(),
    });
    await _saveQueue();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) {
      await syncPending();
    }
  }

  Future<void> syncPending() async {
    if (!AppConfig.isOnlineEnabled || pendingQueue.isEmpty || syncing) return;
    syncing = true;
    notifyListeners();
    final remaining = <Map<String, dynamic>>[];
    for (final item in pendingQueue) {
      try {
        final table = item['type'] == 'night'
            ? 'nights'
            : item['type'] == 'track'
                ? 'tracks'
                : 'visits';
        final body = Map<String, dynamic>.from(item)..remove('type');
        final res = await http.post(
          Uri.parse('${AppConfig.supabaseUrl}/rest/v1/$table'),
          headers: {
            'apikey': AppConfig.supabaseAnonKey,
            'Authorization': 'Bearer ${AppConfig.supabaseAnonKey}',
            'Content-Type': 'application/json',
            'Prefer': 'return=minimal',
          },
          body: jsonEncode(body),
        );
        if (res.statusCode < 200 || res.statusCode >= 300) {
          remaining.add(item);
        }
      } catch (_) {
        remaining.add(item);
      }
    }
    pendingQueue = remaining;
    await _saveQueue();
    syncing = false;
    lastSyncStatus = pendingQueue.isEmpty
        ? 'Синхронизировано ✅'
        : 'Осталось в очереди: ${pendingQueue.length}';
    notifyListeners();
  }

  void toggleSimulation() {
    if (_simTimer != null) {
      _simTimer!.cancel();
      _simTimer = null;
    } else {
      _simTimer = Timer.periodic(const Duration(milliseconds: 1600), (_) {
        raceMinutes += 23;
        for (final t in teams) {
          if (t.status.startsWith("Финиш")) continue;
          final speed = t.id == "severyane"
              ? 0.22
              : t.id == "veterok"
                  ? 0.19
                  : t.id == "ginger"
                      ? 0.17
                      : 0.12;
          t.progress = (t.progress + speed).clamp(0.0, 20.0);
          if (t.progress >= 20.0) t.status = "Финиш ✅";
          final cpIdx = t.progress.floor() + 1;
          if (cpIdx >= 1 && cpIdx <= checkpoints.length) {
            final c = checkpoints[cpIdx - 1];
            final has = t.visits.any((v) => v.cpId == c.id);
            if (c.serviced && !has) {
              t.visits.add(
                  Visit(cpId: c.id, arrival: clockLabel, departure: clockLabel));
              logEntries.insert(0,
                  "$clockLabel — ${t.name}: авто-отметка на КП ${c.name} (симуляция GPS)");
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
    logEntries = ["Демо сброшено к состоянию на вечер 03.03"];
    notifyListeners();
  }

  Future<void> fetchLiveFromSupabase() async {
    if (!AppConfig.isOnlineEnabled) return;
    try {
      final res = await http.get(
        Uri.parse(
            '${AppConfig.supabaseUrl}/rest/v1/tracks?select=team_id,lat,lng&order=recorded_at.asc&limit=2000'),
        headers: {
          'apikey': AppConfig.supabaseAnonKey,
          'Authorization': 'Bearer ${AppConfig.supabaseAnonKey}',
        },
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final List data = jsonDecode(res.body);
        final map = <String, List<LatLng>>{};
        for (final row in data) {
          final tid = row['team_id'] as String?;
          final lat = (row['lat'] as num?)?.toDouble();
          final lng = (row['lng'] as num?)?.toDouble();
          if (tid != null && lat != null && lng != null) {
            map.putIfAbsent(tid, () => []).add(LatLng(lat, lng));
          }
        }
        liveTracks = map;
        notifyListeners();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _simTimer?.cancel();
    _liveTimer?.cancel();
    _uiTickTimer?.cancel();
    super.dispose();
  }
}
