import 'dart:async';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import '../data/toke_data.dart';
import '../models/models.dart';

/// Состояние приложения: команды, КП, журнал, симуляция.
/// В боевом варианте здесь же будет синхронизация с Supabase/Firebase.
class AppState extends ChangeNotifier {
  final List<Checkpoint> checkpoints = TokeData.checkpoints;
  List<Team> teams = TokeData.seedTeams();
  List<String> logEntries = [
    "03.03 19:20 — Северяне: приход на КП КИЖИ (судья)",
    "03.03 17:40 — Северяне: ночёвка (SMS от команды)",
    "03.03 15:02 — Ветер.ок: уход с КП Пяльма-1",
  ];

  String? selectedTeamId;
  int raceMinutes = 9 * 60 + 40; // демо-часы от 03.03 10:00
  Timer? _simTimer;
  bool get simulating => _simTimer != null;

  String get clockLabel {
    final total = 10 * 60 + raceMinutes;
    final day = 3 + (total ~/ (24 * 60));
    final hh = (total % (24 * 60)) ~/ 60;
    final mm = total % 60;
    return "${day.toString().padLeft(2, '0')}.03 ${hh.toString().padLeft(2, '0')}:${mm.toString().padLeft(2, '0')}";
  }

  LatLng teamPosition(Team t) {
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
    final pts = <LatLng>[];
    final upto = t.progress.floor().clamp(0, checkpoints.length - 1);
    for (int i = 0; i <= upto; i++) {
      pts.add(checkpoints[i].position);
    }
    pts.add(teamPosition(t));
    return pts;
  }

  void selectTeam(String? id) {
    selectedTeamId = id;
    notifyListeners();
  }

  void addVisit({required int cpId, required String teamId, required bool isArrival, String? comment}) {
    final t = teams.firstWhere((e) => e.id == teamId);
    final c = checkpoints.firstWhere((e) => e.id == cpId);
    final now = clockLabel;
    Visit? v;
    for (final x in t.visits) {
      if (x.cpId == cpId) v = x;
    }
    v ??= Visit(cpId: cpId);
    if (v != null && !t.visits.contains(v)) t.visits.add(v);
    if (isArrival) {
      v.arrival = now;
    } else {
      v.departure = now;
    }
    if (comment != null && comment.isNotEmpty) v.comment = comment;
    t.progress = t.progress > (cpId - 1) ? t.progress : (cpId - 1).toDouble();
    if (cpId == 21) t.status = "Финиш ✅";
    logEntries.insert(0, "$now — ${t.name}: ${isArrival ? 'приход' : 'уход'} на КП ${c.name}${comment != null && comment.isNotEmpty ? ' • $comment' : ''}");
    notifyListeners();
  }

  void addNight(String teamId) {
    final t = teams.firstWhere((e) => e.id == teamId);
    final pos = teamPosition(t);
    t.nights.add(NightStop(
      position: LatLng(pos.latitude + 0.02, pos.longitude + 0.02),
      arrival: clockLabel,
      departure: "—",
      label: "Ночёвка ${t.nights.length + 1}",
    ));
    logEntries.insert(0, "$clockLabel — ${t.name}: ночёвка (точка на треке)");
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
              t.visits.add(Visit(cpId: c.id, arrival: clockLabel, departure: clockLabel));
              logEntries.insert(0, "$clockLabel — ${t.name}: авто-отметка на КП ${c.name} (симуляция GPS)");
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
    selectedTeamId = null;
    logEntries = ["Демо сброшено к состоянию на вечер 03.03"];
    notifyListeners();
  }

  @override
  void dispose() {
    _simTimer?.cancel();
    super.dispose();
  }
}
