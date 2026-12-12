import 'package:latlong2/latlong.dart';

/// Контрольный пункт
class Checkpoint {
  final int id;
  final String name;
  final String shortName;
  final bool serviced; // true = есть судья (зелёный), false = без судьи (голубой)
  final LatLng position;
  final int km; // расстояние от старта по маршруту

  const Checkpoint({
    required this.id,
    required this.name,
    required this.shortName,
    required this.serviced,
    required this.position,
    required this.km,
  });
}

/// Отметка судьи на КП: приход / уход
class Visit {
  final int cpId;
  String? arrival;
  String? departure;
  String? comment;

  Visit({required this.cpId, this.arrival, this.departure, this.comment});
}

/// Ночёвка команды (точка на треке, как SMS от команды)
class NightStop {
  final LatLng position;
  final String arrival;
  final String departure;
  final String label;

  NightStop({
    required this.position,
    required this.arrival,
    required this.departure,
    required this.label,
  });
}

/// Команда
class Team {
  final String id;
  final String name;
  final String members;
  final int colorValue; // ARGB
  double progress; // 0.0 = КП1, 20.0 = КП21
  String status; // На дистанции / Финиш
  final List<Visit> visits;
  final List<NightStop> nights;

  Team({
    required this.id,
    required this.name,
    required this.members,
    required this.colorValue,
    required this.progress,
    required this.status,
    required this.visits,
    required this.nights,
  });

  int get kmPassed => (progress / 20 * 357).round();
  int get currentCpIndex => progress.floor().clamp(0, 20);
}
