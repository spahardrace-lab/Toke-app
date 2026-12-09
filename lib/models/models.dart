import 'package:latlong2/latlong.dart';

/// Контрольный пункт (редактируемый: имя, км, координаты, обслуживание)
class Checkpoint {
  int id;
  String name;
  String shortName;
  bool serviced; // true = есть судья, false = необслуживаемый
  int km; // расстояние от старта по маршруту
  int stopMin; // обязательная остановка, минут (0 = нет)
  double lat;
  double lng;

  Checkpoint({
    required this.id,
    required this.name,
    required this.shortName,
    required this.serviced,
    required this.km,
    required this.lat,
    required this.lng,
    this.stopMin = 0,
  });

  LatLng get position => LatLng(lat, lng);
}

/// Отметка судьи на КП: приход / уход
class Visit {
  final int cpId;
  String? arrival;
  String? departure;
  String? comment;

  Visit({required this.cpId, this.arrival, this.departure, this.comment});
}

/// Ночёвка команды (точка на треке, приходит от гонщика)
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

/// Команда (редактируемая: название, участники, номер, цвет)
class Team {
  String id; // = код команды, он же team_id в базе
  String name;
  String members;
  int colorValue; // ARGB
  int startNumber;
  /// Категория зачёта: fem / mix / male. Место в общем зачёте от неё не зависит,
  /// но по ней считается отдельный протокол (женские, смешанные, мужские).
  String cat;
  double progress; // позиция на маршруте, 0 = старт
  String status; // На дистанции / Финиш / SOS
  final List<Visit> visits;
  final List<NightStop> nights;

  Team({
    required this.id,
    required this.name,
    this.members = "",
    required this.colorValue,
    required this.progress,
    this.status = "На дистанции",
    this.startNumber = 0,
    this.cat = 'mix',
    List<Visit>? visits,
    List<NightStop>? nights,
  })  : visits = visits ?? [],
        nights = nights ?? [];

  String get title =>
      startNumber > 0 ? "$name ($startNumber)" : name;
}
