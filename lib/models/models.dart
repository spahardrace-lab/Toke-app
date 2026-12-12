import 'package:latlong2/latlong.dart';

/// Выбранная картографическая подложка карты.
enum MapLayerType { offlineRoads, offlineRelief, topo, osm, satellite }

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
  String status; // На дистанции / Финиш / SOS / Сход
  /// Последний КП, сохранённый при сходе; обновляется при последующих новых приходах.
  int? withdrawalCpId;
  String? withdrawalTime;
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
    this.withdrawalCpId,
    this.withdrawalTime,
    List<Visit>? visits,
    List<NightStop>? nights,
  })  : visits = visits ?? [],
        nights = nights ?? [];

  String get title =>
      startNumber > 0 ? "$name ($startNumber)" : name;

  /// В карточке команды два имени через запятую: «Фамилия Имя, Фамилия Имя».
  List<String> get memberNames => members
      .split(RegExp(r'[,;|\n]+'))
      .map((name) => name.trim())
      .where((name) => name.isNotEmpty)
      .toList();

  /// Короткая нейтральная подпись для индивидуальной GPS-метки.
  String memberSurname(int index) {
    final names = memberNames;
    if (index < 0 || index >= names.length) return "Участник ${index + 1}";
    final fullName = names[index];
    if (fullName.toLowerCase().startsWith('участник ') ||
        fullName.toLowerCase().startsWith('участница ')) {
      return "Участник ${index + 1}";
    }
    return fullName.split(RegExp(r'\s+')).first;
  }
}
