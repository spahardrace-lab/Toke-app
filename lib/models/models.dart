import 'package:latlong2/latlong.dart';

/// Выбранная картографическая подложка карты.
enum MapLayerType { offlineRoads, offlineRelief, topo, osm, satellite }

/// Участник гонки — отдельный человек, а не строчка текста в команде.
///
/// Зачем отдельно: штаб сначала вносит общий список участников, потом
/// распределяет их по командам галочками. Человек может перейти из одной
/// команды в другую — [id] при этом не меняется, поэтому история, GPS-точки
/// и сообщения остаются привязанными к нему.
class Person {
  /// Постоянный код человека. Не меняется при переходе в другую команду.
  final String id;
  String name;
  /// Телефон/IMEI устройства, если участник ходит со своим телефоном.
  String imei;

  Person({required this.id, required this.name, this.imei = ''});

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'imei': imei};

  factory Person.fromJson(Map<String, dynamic> row) => Person(
        id: (row['id'] ?? '').toString(),
        name: (row['name'] ?? '').toString(),
        imei: (row['imei'] ?? '').toString(),
      );
}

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

/// Отметка судьи на КП: приход / уход.
///
/// Время хранится в двух видах:
///  * [time] — то, что реально стоит в ведомости (МСК, чч:мм);
///  * [manual] — время поставил человек, а не часы. Такое время можно
///    спокойно править: судья записал пятёрку команд, а точное время
///    выставил позже.
class Visit {
  final int cpId;
  String? arrival;
  String? departure;
  String? comment;
  bool arrivalManual;
  bool departureManual;

  /// Кто поставил отметку: имя судьи из профиля устройства (или КП/роль,
  /// если имя не задано). Нужно, чтобы штаб видел, чей это приход —
  /// «другой судья снял отметку» больше не выглядит как своя.
  String? arrivalJudge;
  String? departureJudge;

  Visit({
    required this.cpId,
    this.arrival,
    this.departure,
    this.comment,
    this.arrivalManual = false,
    this.departureManual = false,
    this.arrivalJudge,
    this.departureJudge,
  });

  Map<String, dynamic> toJson() => {
        'cp_id': cpId,
        'arrival': arrival,
        'departure': departure,
        'comment': comment,
        'arrival_manual': arrivalManual,
        'departure_manual': departureManual,
        'arrival_judge': arrivalJudge,
        'departure_judge': departureJudge,
      };

  factory Visit.fromJson(Map<String, dynamic> row) => Visit(
        cpId: (row['cp_id'] as num?)?.toInt() ?? 0,
        arrival: row['arrival']?.toString(),
        departure: row['departure']?.toString(),
        comment: row['comment']?.toString(),
        arrivalManual: row['arrival_manual'] == true,
        departureManual: row['departure_manual'] == true,
        arrivalJudge: row['arrival_judge']?.toString(),
        departureJudge: row['departure_judge']?.toString(),
      );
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

/// Тема сообщения гонщика штабу — от неё зависит значок и цвет в штабе.
enum RiderMessageKind {
  /// «Сломались»: оранжевый восклицательный знак.
  broken,

  /// «Случилось серьёзное»: полынья, заболел участник — красный.
  emergency,

  /// «Остановились»: информирование об остановке — зелёный.
  stopped,

  /// Обычный комментарий.
  info;

  String get label => switch (this) {
        RiderMessageKind.broken => 'Сломались',
        RiderMessageKind.emergency => 'Серьёзное',
        RiderMessageKind.stopped => 'Остановка',
        RiderMessageKind.info => 'Информация',
      };

  String get icon => switch (this) {
        RiderMessageKind.broken => '!',
        RiderMessageKind.emergency => '!!',
        RiderMessageKind.stopped => '■',
        RiderMessageKind.info => 'i',
      };

  /// Числовой код для базы: тот же, что видит телефон в очереди отправки.
  String get code => switch (this) {
        RiderMessageKind.broken => 'broken',
        RiderMessageKind.emergency => 'emergency',
        RiderMessageKind.stopped => 'stopped',
        RiderMessageKind.info => 'info',
      };

  static RiderMessageKind fromCode(String? raw) => switch (raw) {
        'broken' => RiderMessageKind.broken,
        'emergency' => RiderMessageKind.emergency,
        'stopped' => RiderMessageKind.stopped,
        _ => RiderMessageKind.info,
      };
}

/// Сообщение в чате «команда ↔ штаб»: один поток для обоих направлений.
class RiderMessage {
  final String id;
  final String teamId;
  final String text;
  final bool fromStaff;
  final DateTime sentAt;
  final RiderMessageKind kind;
  /// Срочное сообщение штаба: ждёт «Принял» от этой команды.
  final bool needsAck;
  final bool acked;
  final bool recalled;
  final int memberIndex;

  const RiderMessage({
    required this.id,
    required this.teamId,
    required this.text,
    required this.fromStaff,
    required this.sentAt,
    this.kind = RiderMessageKind.info,
    this.needsAck = false,
    this.acked = false,
    this.recalled = false,
    this.memberIndex = 0,
  });

  RiderMessage copyWith({
    String? text,
    bool? needsAck,
    bool? acked,
    bool? recalled,
  }) =>
      RiderMessage(
        id: id,
        teamId: teamId,
        text: text ?? this.text,
        fromStaff: fromStaff,
        sentAt: sentAt,
        kind: kind,
        needsAck: needsAck ?? this.needsAck,
        acked: acked ?? this.acked,
        recalled: recalled ?? this.recalled,
        memberIndex: memberIndex,
      );
}

/// Разбор текста гонщика: «[[emergency]] полынья» → (тип, «полынья»).
/// Без пометки — обычный комментарий.
(RiderMessageKind, String) parseRiderMessage(String raw) {
  final text = raw.trim();
  final m = RegExp(r'^\[\[(\w+)\]\]\s*(.*)$', dotAll: false).firstMatch(text);
  if (m != null) {
    final kind = RiderMessageKind.fromCode(m.group(1));
    final rest = (m.group(2) ?? '').trim();
    if (rest.isNotEmpty) return (kind, rest);
  }
  return (RiderMessageKind.info, text);
}

/// Команда (редактируемая: название, участники, номер, цвет)
class Team {
  String id; // = код команды, он же team_id в базе
  String name;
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

  /// Участники команды (коды людей из общего списка штаба).
  /// Раньше было текстовым полем «Участник 1, Участник 2» — теперь это ссылки.
  final List<String> memberIds;

  /// Только для самой первой версии: имена, ещё не превращённые в людей.
  /// Нужен один раз — при обновлении с 1.10.8, чтобы прежние составы
  /// не потерялись. В интерфейсе не показывается.
  String legacyMembers;

  /// Текстовый состав «Иванов, Петров» — формат базы и старых выгрузок.
  /// Для команд на людей (memberIds) здесь может быть пусто: имена тогда
  /// берутся через memberNames(people).
  String get members => legacyMembers;
  set members(String value) => legacyMembers = value;

  Team({
    required this.id,
    required this.name,
    required this.colorValue,
    required this.progress,
    this.status = "На дистанции",
    this.startNumber = 0,
    this.cat = 'mix',
    this.withdrawalCpId,
    this.withdrawalTime,
    List<Visit>? visits,
    List<NightStop>? nights,
    List<String>? memberIds,
    String? members,
  })  : visits = visits ?? [],
        nights = nights ?? [],
        legacyMembers = members ?? '',
        // Всегда изменяемый список: состав правят и на телефоне штаба,
        // и при приёме из базы.
        memberIds = List<String>.from(memberIds ?? const <String>[]);

  String get title => startNumber > 0 ? "$name ($startNumber)" : name;
}

/// Подписи участников команды.
///
/// Живут здесь, а не в AppState, чтобы отчёты, ведомости и тесты могли
/// получить имена из команды и общего списка людей, не поднимая всё состояние.
extension TeamMembers on Team {
  /// Имена участников по порядку. Люди берутся из общего списка [people]:
  /// если участник из команды убран, но человек остался в списке — его
  /// здесь не будет, а его история останется в базе.
  List<String> memberNames(List<Person> people) {
    final byId = {for (final p in people) p.id: p.name};
    final names = memberIds
        .map((id) => byId[id] ?? '')
        .where((name) => name.isNotEmpty)
        .toList();
    if (names.isNotEmpty) return names;
    // Сборка до 1.10.9: состав лежал строкой «Иванов, Петров».
    return legacyMembers
        .split(RegExp(r'[,;|\n]+'))
        .map((name) => name.trim())
        .where((name) => name.isNotEmpty)
        .toList();
  }

  /// «Иванов Иван, Петров Пётр» — одна строка для печати и базы.
  String membersLabel(List<Person> people) => memberNames(people).join(', ');

  /// Короткая подпись для GPS-метки отдельного участника.
  String memberSurname(List<Person> people, int index) {
    final names = memberNames(people);
    if (index < 0 || index >= names.length) return "Участник ${index + 1}";
    return names[index].split(RegExp(r'\s+')).first;
  }
}

/// Способ ввода времени на КП: сейчас или вручную.
enum TimeInputMode { now, manual }

/// Что делаем с отметкой «приход / уход» на КП.
///
/// Нужно потому, что судья на КП физически не успевает ставить время
/// пяти подошедшим командам: он записывает их «пришли», а точное время
/// выставляет позже, когда разберётся, кто откуда шёл.
enum VisitAction {
  /// Записать приход.
  arrival,

  /// Записать уход.
  departure,

  /// Приход и уход одним действием.
  both,

  /// Поправить уже записанное время (приход или уход).
  correct,
}
