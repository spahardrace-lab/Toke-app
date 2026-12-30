import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geolocator_android/geolocator_android.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../data/race_profile.dart';
import '../data/toke_data.dart';
import '../data/track_log.dart';
import '../models/models.dart';
import 'gps_filter.dart';
import 'track_window.dart';

/// Результат дневной выгрузки GPS-трека.
class DailyTrackExport {
  final String gpx;
  final double kilometers;
  final int pointCount;
  final Map<int, double> memberKilometers;
  /// Максимальная скорость за выгруженный день, км/ч (0 — данных нет).
  final double maxSpeedKmh;

  const DailyTrackExport({
    required this.gpx,
    required this.kilometers,
    required this.pointCount,
    required this.memberKilometers,
    this.maxSpeedKmh = 0,
  });
}

/// Одна строка выноски на карте: кто, как быстро и когда была точка.
class MapFixInfo {
  /// Фамилия участника (или подпись команды для сводки).
  final String who;
  /// Номер участника в составе (0 — первый телефон). Для команды в целом 0.
  final int memberIndex;
  /// Скорость сейчас, км/ч; null — посчитать нельзя (одна точка, пауза).
  final double? speedKmh;
  /// Максимум за текущие сутки, км/ч (0 — не было данных).
  final double maxSpeedKmh;
  /// Время последнего GPS-фикса.
  final DateTime? at;
  /// Сколько минут назад был фикс (null — время неизвестно).
  final int? minutesAgo;
  /// Последняя точка этого телефона — по ней рисуем отдельную метку.
  final LatLng? position;

  const MapFixInfo({
    required this.who,
    this.memberIndex = 0,
    this.speedKmh,
    this.maxSpeedKmh = 0,
    this.at,
    this.minutesAgo,
    this.position,
  });

  /// Точка не двигалась дольше 5 минут — та же отсечка, что у значка команды.
  bool get stale => (minutesAgo ?? 999) >= 5;
}

class StaffNotice {
  final String id;
  final String teamId;
  final String text;
  final String timeLabel;
  final bool urgent;
  /// Текст правился после отправки (штаб внёс изменения).
  bool edited;
  /// Штаб отозвал сообщение — подтверждение уже не требуется.
  bool recalled;

  StaffNotice({
    required this.id,
    required this.teamId,
    required this.text,
    required this.timeLabel,
    required this.urgent,
    this.edited = false,
    this.recalled = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'team_id': teamId,
        'text': text,
        'time_label': timeLabel,
        'urgent': urgent,
        'edited': edited,
        'recalled': recalled,
      };

  factory StaffNotice.fromJson(Map<String, dynamic> row) => StaffNotice(
        id: (row['id'] ?? '').toString(),
        teamId: (row['team_id'] ?? '').toString(),
        text: (row['text'] ?? '').toString(),
        timeLabel: (row['time_label'] ?? '').toString(),
        urgent: row['urgent'] == true,
        edited: row['edited'] == true,
        recalled: row['recalled'] == true,
      );
}

/// Тип записи так, как она лежит в Supabase (таблица `events`).
///   0 — приход на КП, 1 — уход с КП, 2 — ночёвка, 3 — 🆘 SOS,
///   4 — SOS СНЯТ, 5 — GPS-точка, 6 — комментарий гонщика штабу, 7 — сход,
///   8 — единый старт гонки, 9 — команда стартовала с КП1,
///   10 — сообщение штаба, 11 — подтверждение срочного сообщения гонщиком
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

  /// Кто поставил отметку (колонка events.judge_name). Пусто у старых записей.
  final String judgeName;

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
    this.judgeName = '',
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
        judgeName: (r['judge_name'] ?? '').toString(),
      );

  /// kind 5 — GPS-точка, kind 6 — комментарий гонщика.
  String get tag => kind == 0
      ? 'приход'
      : kind == 1
          ? 'уход'
          : kind == 2
              ? 'ночёвка'
              : kind == 3
                  ? '🆘 SOS'
                  : kind == 4
                      ? 'SOS снят'
                      : kind == 6
                          ? 'комментарий'
                          : kind == 7
                              ? 'сход'
                              : kind == 8
                                  ? 'общий старт'
                                  : kind == 9
                                      ? 'старт команды'
                                      : kind == 10
                                          ? 'сообщение штаба'
                                          : kind == 11
                                              ? 'сообщение принято'
                                              : 'точка трека';
}

/// Роль устройства: у каждой роли свой набор экранов и данных.
enum AppRole { rider, judge, staff, spectator }

extension AppRoleInfo on AppRole {
  String get label => switch (this) {
        AppRole.rider => 'Гонщик',
        AppRole.judge => 'Судья КП',
        AppRole.staff => 'Штаб',
        AppRole.spectator => 'Зритель',
      };
  String get hint => switch (this) {
        AppRole.rider => 'GPS, километраж и связь со штабом',
        AppRole.judge => 'отметки на своём КП',
        AppRole.staff => 'всё: скорости, переходы, тревоги',
        AppRole.spectator => 'общая картина без служебного',
      };
  IconData get icon => switch (this) {
        AppRole.rider => Icons.my_location,
        AppRole.judge => Icons.gavel,
        AppRole.staff => Icons.dashboard,
        AppRole.spectator => Icons.visibility,
      };
}

/// Состояние приложения: команды, КП, журнал, симуляция,
/// офлайн-очередь, двусторонняя синхронизация с Supabase и правки справочников.
class AppState extends ChangeNotifier {
  /// Активная подложка карты; выбор хранится на устройстве.
  MapLayerType mapLayer = MapLayerType.offlineRoads;

  Future<void> setMapLayer(MapLayerType layer) async {
    if (mapLayer == layer) return;
    mapLayer = layer;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('toke_map_layer', layer.name);
    } catch (_) {}
  }

  /// Справочники берём из TokeData, но держим «живыми» — их можно править.
  List<Checkpoint> checkpoints = List<Checkpoint>.from(TokeData.checkpoints);
  List<Team> teams = TokeData.seedTeams();

  /// Когда и где прозвучал активный SOS: команда → метка времени и точка.
  /// Нужно, чтобы баннер «СОС» сразу показывал время и координаты, а не
  /// заставлял искать их по журналу.
  final Map<String, String> sosAt = {};
  final Map<String, List<double>> sosPos = {};

  String? sosTimeFor(String teamId) => sosAt[teamId];
  List<double>? sosPositionFor(String teamId) => sosPos[teamId];

  /// Подпись того, кто ставит отметку: имя из профиля устройства, иначе
  /// привязанный КП, иначе роль. Так в ведомости видно, чей это приход.
  String judgeSignatureForMark() {
    final name = stewardName.trim();
    if (name.isNotEmpty) return name;
    final locked = judgeCpId;
    if (locked != null) {
      final cp = checkpoints.where((c) => c.id == locked).toList();
      if (cp.isNotEmpty) {
        final label = cp.first.shortName.trim().isNotEmpty
            ? cp.first.shortName.trim()
            : cp.first.name;
        return 'Судья $label';
      }
      return 'Судья КП $locked';
    }
    return role == AppRole.staff ? 'Штаб' : 'Главный судья';
  }

  /// Журнал: только значимые события (приход/уход/SOS/ночёвка/ошибки).
  List<String> logEntries = [];

  /// Последние записи, пришедшие из облака (для вкладки «Связь»)
  List<JudgeEvent> incomingEvents = [];
  final List<StaffNotice> staffNotices = [];
  final Map<String, Set<String>> noticeAckTeams = {};
  final Set<String> _soundedSosKeys = {};

  // ── чат «гонщик ↔ штаб»: один поток сообщений обеих сторон ──
  final List<RiderMessage> riderMessages = [];
  /// Идентификаторы отозванных сообщений штаба.
  final Set<String> recalledNotices = {};

  // ── фокус карты на команде (кнопка «Показать на карте») ──
  String? mapFocusTeamId;
  int mapFocusSeq = 0;

  // ── режимы записи трекера ──
  bool _preciseTracking = false;
  double _speedForTest = 0.0;

  // ── связь с базой ──
  /// false — тестовый/офлайн-режим: конструктор не запускает опрос и очередь.
  bool onlineOverride;
  bool netOk = true;
  DateTime? netRestoredAt;

  // ── расхождение часов телефона и сервера (секунд, сервер − телефон) ──
  int? clockSkewSeconds;
  bool _skewLogged = false;

  // ── дата первого дня гонки, выставленная организатором ──
  DateTime? raceStartDate;
  /// Когда сход был снят вручную: старые события kind 7 его не возвращают.
  final Map<String, DateTime> _withdrawalLiftedAt = {};

  // ── закреплённая роль и мастер-телефон штаба ──
  AppRole? pinnedRole;
  bool askMasterConfirm = true;
  bool masterPromptHandled = false;

  // ── общий список участников штаба ──
  final List<Person> people = [];

  // ── рамки расписания гонки (минуты от полуночи МСК) ──
  bool _schedEnabled = true;
  int _schedOpen = 10 * 60;
  int _schedClose = 10 * 60 + 30;
  int _schedMoveFrom = 7 * 60;
  int _schedMoveTo = 20 * 60;
  DateTime? lastIncomingAt;
  int remoteTeamsCount = 0;
  int remoteCpsCount = 0;

  Set<String> selectedTeamIds = {};
  int raceMinutes = 9 * 60 + 40;
  Timer? _simTimer;
  bool get simulating => _simTimer != null;

  bool judgeUnlocked = false;

  /// null = главный судья (все КП), иначе ID конкретного КП
  int? judgeCpId;

  /// Боевой режим: время берётся с реальных часов, симуляция запрещена.
  bool liveMode = true;

  /// Роль этого устройства. Меняет набор экранов и видимые данные.
  AppRole role = AppRole.judge;

  /// Для роли «Гонщик»: за какой командой закреплено устройство.
  String? myTeamId;
  /// Номер Волонтёра/Судьи — подпись каждой отметки (кто записал).
  String stewardName = '';

  /// Настройки мероприятия: название гонки и PIN организатора.
  RaceProfile raceProfile = const RaceProfile();

  /// Разблокирован ли вход организатора в этой сессии (PIN введён верно).
  bool organizerUnlocked = false;

  /// Название гонки для печати и шапок.
  String get raceTitle => raceProfile.safeTitle;

  /// Можно ли ходить в сеть: рабочий режим и разрешение сети.
  bool get canUseNetwork => onlineOverride;

  /// Последняя запись судьи — для сообщения «Записано …» и отмены.
  String? lastRecordInfo;

  List<Map<String, dynamic>> pendingQueue = [];
  bool syncing = false;
  String? lastSyncStatus;
  int sentCount = 0;
  int receivedCount = 0;

  /// Журналы треков: команда → точки с временем фикса. Одна линия на команду
  /// (когда участник один) и одна на участника (когда их двое).
  final Map<String, TrackLog> trackLogs = {};

  /// Точки трека команды без времени — только для просмотра и совместимости.
  /// Время фикса живёт в [trackLogs]; писать сюда напрямую нельзя.
  Map<String, List<LatLng>> get liveTracks =>
      {for (final e in trackLogs.entries) e.key: e.value.points};

  /// Фильтр GPS-выбросов («звёзд»): последняя принятая точка
  /// и счётчик отбраковок по ключу «teamId:memberIndex».
  final GpsTrackGuard _gpsGuard = GpsTrackGuard();
  /// Раздельные линии обоих участников: команда → номер участника → журнал.
  final Map<String, Map<int, TrackLog>> memberTrackLogs = {};

  /// Те же линии без времени — для просмотра и совместимости.
  Map<String, Map<int, List<LatLng>>> get liveMemberTracks => {
        for (final team in memberTrackLogs.entries)
          team.key: {
            for (final member in team.value.entries)
              member.key: member.value.points
          }
      };
  /// Команды, у которых пользователь очистил только нарисованную линию.
  final Set<String> clearedTrackDisplay = {};

  /// С какого момента показывать трек команды (ручное «начать новый трек»).
  /// Хранится в prefs: после перезапуска старые линии не возвращаются.
  final Map<String, DateTime> trackVisibleFrom = {};

  /// «Каждый день новый трек»: в 00:00 линия начинается заново.
  bool dailyTrackReset = true;

  /// Максимальная скорость за текущие сутки, км/ч: команда → участник.
  final Map<String, Map<int, double>> memberMaxSpeedKmh = {};

  /// Максимальная скорость своего участника (экран всадника), км/ч.
  double riderMaxSpeedKmh = 0;

  /// Текущая скорость своего участника, км/ч — видно, почему точки чаще.
  double riderSpeedKmh = 0;

  /// Сутки, к которым относится текущий максимум скорости.
  String? _maxSpeedDay;
  final Map<String, Map<int, LatLng>> lastMemberFix = {};
  /// Время последнего фикса каждого отдельного участника.
  final Map<String, Map<int, DateTime>> lastMemberFixAt = {};

  /// Когда от команды последний раз приходила точка трека (по данным базы).
  /// Нужно, чтобы на карте видеть: метка стоит там, где команда БЫЛА,
  /// или где она есть сейчас.
  Map<String, DateTime> lastFixAt = {};

  /// Точка считается устаревшей, если от команды молчание дольше этого.
  static const Duration fixStaleAfter = Duration(minutes: 5);

  /// Сколько минут молчит трекер команды (null — не было ни одной точки).
  int? fixAgeMinutes(String teamId) {
    final at = lastFixAt[teamId];
    if (at == null) return null;
    return DateTime.now().difference(at).inMinutes;
  }

  /// Есть ли у команды свежая точка. Нет точек вовсе — тоже «нет данных».
  bool hasFreshFix(String teamId) {
    final age = fixAgeMinutes(teamId);
    return age != null && age < fixStaleAfter.inMinutes;
  }
  /// Курсор по id: забираем из базы только записи новее этого номера.
  int _tracksCursor = 0;
  int _eventsCursor = 0;
  int? _sosAlertBaselineId;
  DateTime? _dirsFetchedAt;
  Timer? _liveTimer;
  Timer? _queueTimer;
  Timer? _raceWindowTimer;

  static const Duration startWindow = Duration(minutes: 30);
  DateTime? raceStartAt;
  final Map<String, DateTime> teamStartTimes = {};
  final Map<String, JudgeEvent> _pendingWithdrawals = {};
  bool _closingStartWindow = false;

  /// Активные таймеры на КП: ключ "cpId_teamId" -> время прихода
  Map<String, DateTime> activeCpTimers = {};

  // ── отклик на отметку и авто-бэкап ведомости ──
  /// Системный щелчок + вибро после успешной отметки (можно выключить).
  bool markFeedbackEnabled = true;
  /// Авто-бэкап ведомости в Supabase (событие kind=13) после отметок.
  bool backupEnabled = true;
  /// Отправлять GPS-точки бойца в облако (kind5); локальный трек считается всегда.
  bool uploadTrackEnabled = true;
  DateTime? lastBackupAt;
  DateTime? _lastBackupAttempt;

  /// GPS-трекер гонщика (переживает уход со вкладки)
  bool riderTracking = false;
  double? riderLastLat;
  double? riderLastLng;
  int riderPoints = 0;
  String riderTeamId = "";
  String riderImei = "";
  int riderMemberIndex = 0;
  /// Фактический GPS-километраж с первого включения трекера для участника.
  double riderDistanceKm = 0;
  String? _odometerTeamId;
  int _odometerMemberIndex = 0;

  String _odometerPref(String teamId, int member, String field) =>
      'toke_rider_odo_${Uri.encodeComponent(teamId)}_${member}_$field';

  /// Подгрузить сохранённый GPS-одометр для выбранного телефона/участника.
  Future<void> loadRiderOdometer({required String teamId, required int memberIndex}) async {
    final prefs = await SharedPreferences.getInstance();
    _odometerTeamId = teamId;
    _odometerMemberIndex = memberIndex;
    riderDistanceKm = prefs.getDouble(_odometerPref(teamId, memberIndex, 'km')) ?? 0;
    notifyListeners();
  }

  AppState({bool onlineOverride = true}) : onlineOverride = onlineOverride {
    _loadLocal();
    _resumeLater();
    _raceWindowTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      _checkStartWindow();
    });
    // Сеть поднимается после чтения настроек (см. _loadLocal), чтобы первый
    // опрос базы шёл уже с готовыми справочниками.
  }

  /// Запуск работы с базой: первый опрос, таймеры опроса и досылки очереди.
  void _startCloud() {
    if (!AppConfig.isOnlineEnabled || !canUseNetwork) return;
    if (_liveTimer != null) return; // уже запущено
    pullFromCloud();
    // 60 секунд — компромисс: свежесть треков и трафик.
    // Меняется здесь одной цифрой.
    _liveTimer = Timer.periodic(
        const Duration(seconds: AppConfig.pollSeconds),
        (_) => pullFromCloud());
    // офлайн-очередь пробуем досылать чаще, чем опрашиваем базу
    _queueTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (pendingQueue.isNotEmpty) syncPending();
    });
  }

  // ───────────────────────── локальное хранилище ─────────────────────────

  /// После запуска приложения: если трекер был включён — продолжаем писать.
  Future<void> _resumeLater() async {
    await Future.delayed(const Duration(seconds: 3));
    final err = await resumeRiderIfNeeded();
    if (err != null) {
      lastSyncStatus = err;
      notifyListeners();
    }
  }

  Future<void> _loadLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      final savedLayer = prefs.getString('toke_map_layer');
      mapLayer = MapLayerType.values.firstWhere(
        (layer) => layer.name == savedLayer,
        orElse: () => MapLayerType.offlineRoads,
      );
      // Окно показа трека: ручная отсечка + режим «каждый день новый».
      dailyTrackReset = prefs.getBool('toke_track_daily_reset') ?? true;
      final rawVisibleFrom = prefs.getString('toke_track_visible_from');
      if (rawVisibleFrom != null) {
        try {
          final decoded = jsonDecode(rawVisibleFrom) as Map<String, dynamic>;
          for (final e in decoded.entries) {
            final at = DateTime.tryParse(e.value.toString());
            if (at != null) trackVisibleFrom[e.key] = at;
          }
        } catch (_) {}
      }
      // Максимум скорости текущих суток.
      final rawMax = prefs.getString('toke_max_speed_v1');
      if (rawMax != null) {
        try {
          final decoded = jsonDecode(rawMax) as Map<String, dynamic>;
          final day = decoded['day']?.toString();
          final today = TrackWindow.dayKey(DateTime.now());
          if (day == today) {
            _maxSpeedDay = day;
            final data = (decoded['data'] as Map?) ?? {};
            for (final team in data.entries) {
              final per = (team.value as Map?) ?? {};
              final map = <int, double>{};
              for (final m in per.entries) {
                final idx = int.tryParse(m.key.toString());
                final v = (m.value as num?)?.toDouble();
                if (idx != null && v != null) map[idx] = v;
              }
              memberMaxSpeedKmh[team.key.toString()] = map;
            }
            riderMaxSpeedKmh = memberMaxSpeedKmh[riderTeamId]?[riderMemberIndex] ?? 0;
          }
        } catch (_) {}
      }

      final savedEventCursor = prefs.getInt('toke_events_cursor');
      // Курсор на диске НЕ восстанавливаем: после перезапуска история
      // проигрывается с нуля, иначе старые отметки не доезжают (см. restart).
      final savedSosBaseline = prefs.getInt('toke_sos_alert_baseline_id');
      if (savedSosBaseline != null) {
        _sosAlertBaselineId = savedSosBaseline;
      } else if (savedEventCursor != null) {
        _sosAlertBaselineId = savedEventCursor;
      }

      final savedRaceStart = prefs.getString('toke_race_start_at');
      if (savedRaceStart != null) {
        final parsed = DateTime.tryParse(savedRaceStart)?.toUtc();
        if (parsed != null && (raceStartAt == null || parsed.isBefore(raceStartAt!))) {
          raceStartAt = parsed;
        }
      }
      final rawTeamStarts = prefs.getString('toke_team_start_times');
      if (rawTeamStarts != null) {
        final decoded = jsonDecode(rawTeamStarts) as Map<String, dynamic>;
        teamStartTimes.addAll(decoded.map((id, value) => MapEntry(
            id, DateTime.tryParse(value.toString())?.toUtc() ?? DateTime.now().toUtc())));
      }

      final savedFeedback = prefs.getBool('toke_mark_feedback');
      if (savedFeedback != null) markFeedbackEnabled = savedFeedback;
      final savedBackup = prefs.getBool('toke_backup_visits');
      if (savedBackup != null) backupEnabled = savedBackup;
      final savedUpload = prefs.getBool('toke_upload_track');
      if (savedUpload != null) uploadTrackEnabled = savedUpload;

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
        final loaded = List<String>.from(jsonDecode(rawLog));
        final cleaned = <String>[];
        var i = 0;
        while (i < loaded.length) {
          var j = i;
          while (j < loaded.length && loaded[j] == loaded[i]) j++;
          if (j - i < 2) cleaned.add(loaded[i]);
          i = j;
        }
        logEntries = cleaned;
      }
      final rawNotices = prefs.getString('toke_staff_notices');
      if (rawNotices != null) {
        staffNotices
          ..clear()
          ..addAll((jsonDecode(rawNotices) as List)
              .cast<Map<String, dynamic>>()
              .map(StaffNotice.fromJson));
      }
      final rawNoticeAcks = prefs.getString('toke_notice_acks');
      if (rawNoticeAcks != null) {
        final decodedAcks = jsonDecode(rawNoticeAcks) as Map<String, dynamic>;
        noticeAckTeams.addAll(decodedAcks.map((id, value) => MapEntry(
            id, Set<String>.from((value as List).map((teamId) => teamId.toString())))));
      }
      final rawPeople = prefs.getString('toke_people_v2');
      if (rawPeople != null) {
        people
          ..clear()
          ..addAll((jsonDecode(rawPeople) as List)
              .cast<Map<String, dynamic>>()
              .map(Person.fromJson));
      }
      final schedEnabled = prefs.getBool('toke_sched_enabled');
      if (schedEnabled != null) _schedEnabled = schedEnabled;
      _schedOpen = prefs.getInt('toke_sched_open') ?? _schedOpen;
      _schedClose = prefs.getInt('toke_sched_close') ?? _schedClose;
      _schedMoveFrom = prefs.getInt('toke_sched_move_from') ?? _schedMoveFrom;
      _schedMoveTo = prefs.getInt('toke_sched_move_to') ?? _schedMoveTo;
      final raceDateRaw = prefs.getString('toke_race_date');
      if (raceDateRaw != null) {
        final d = DateTime.tryParse(raceDateRaw);
        if (d != null) raceStartDate = DateTime(d.year, d.month, d.day);
      }
      final pinRaw = prefs.getString('toke_pinned_role');
      if (pinRaw != null) {
        for (final r in AppRole.values) {
          if (r.name == pinRaw) pinnedRole = r;
        }
      }
      masterPromptHandled = prefs.getBool('toke_master_prompt_done') ?? false;
      _preciseTracking = prefs.getBool('toke_precise_tracking') ?? false;
      try {
        final rawSosAt = prefs.getString('toke_sos_at');
        if (rawSosAt != null) {
          sosAt.addAll(Map<String, String>.from(
              jsonDecode(rawSosAt).map((k, v) => MapEntry(k.toString(), v.toString()))));
        }
        final rawSosPos = prefs.getString('toke_sos_pos');
        if (rawSosPos != null) {
          for (final e in (jsonDecode(rawSosPos) as Map).entries) {
            final list = (e.value as List).map((v) => (v as num).toDouble()).toList();
            if (list.length >= 2) sosPos[e.key.toString()] = list;
          }
        }
      } catch (_) {}
      final rawSosAlerts = prefs.getString('toke_sounded_sos_keys');
      if (rawSosAlerts != null) {
        _soundedSosKeys.addAll(List<String>.from(jsonDecode(rawSosAlerts)));
      }
      final roleRaw = prefs.getString('toke_role_v1');
      // Только из сохранённого: пустые настройки не должны сбрасывать
      // роль, выставленную после старта (вход, тест).
      if (roleRaw != null) {
        role = AppRole.values.firstWhere((r) => r.name == roleRaw,
            orElse: () => AppRole.judge);
      }
      rememberLogin = prefs.getBool('toke_remember_login') ?? (roleRaw == null);
      if (rememberLogin && roleRaw != null) {
        _loggedIn = true;
        if (role == AppRole.staff || role == AppRole.judge) {
          judgeUnlocked = true;
          judgeCpId = role == AppRole.judge
              ? prefs.getInt('toke_judge_cp_id')
              : null;
        }
      }
      myTeamId = prefs.getString('toke_my_team');
      riderWasOn = prefs.getBool('toke_rider_on') == true;
      riderPaused = prefs.getBool('toke_rider_paused') == true;
      final mode = prefs.getString('toke_mode_v3');
      liveMode = mode != 'demo';
      stewardName = prefs.getString('toke_steward') ?? '';
      final rawProfile = prefs.getString('toke_race_profile');
      if (rawProfile != null) {
        raceProfile =
            (RaceProfile.parse(rawProfile) ?? const RaceProfile()).normalized();
      }
      if (logEntries.isEmpty) {
        logEntries = [
          "Готово к работе. Журнал пока пуст — здесь будут приходы, уходы и SOS.",
        ];
      }

      _restorePendingWithdrawals();
      _restoreTeamStartMarks();
    } catch (_) {
      // Чтение настроек могло упасть — работаем на значениях по умолчанию.
    } finally {
      // Настройки прочитаны (или чтение упало) — можно показывать интерфейс.
      ready = true;
      notifyListeners();
    }
    try {
      if (canUseNetwork) _startCloud();
      if (AppConfig.isOnlineEnabled && canUseNetwork &&
          pendingQueue.isNotEmpty) syncPending();
      _checkStartWindow();
    } catch (_) {}
  }

  Future<void> _saveLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // снимок: очередь может пополниться прямо сейчас
      await prefs.setString(
          'toke_pending_queue',
          jsonEncode(List<Map<String, dynamic>>.from(pendingQueue)));
      await prefs.setString(
          'toke_teams_v2', jsonEncode(teams.map(_teamLocalToRow).toList()));
      await prefs.setString(
          'toke_cps_v2', jsonEncode(checkpoints.map(_cpToRow).toList()));
      await prefs.setString('toke_log_v2', jsonEncode(logEntries));
      await prefs.setString('toke_staff_notices',
          jsonEncode(staffNotices.take(500).map((notice) => notice.toJson()).toList()));
      await prefs.setString('toke_notice_acks', jsonEncode(
          noticeAckTeams.map((id, teamIds) => MapEntry(id, teamIds.toList()))));
      await prefs.setString('toke_sos_at', jsonEncode(sosAt));
      await prefs.setString(
          'toke_sos_pos', jsonEncode(sosPos.map((k, v) => MapEntry(k, v))));
      await prefs.setString('toke_sounded_sos_keys',
          jsonEncode(_soundedSosKeys.toList().take(300).toList()));
      await prefs.setInt('toke_events_cursor', _eventsCursor);
      if (_sosAlertBaselineId != null) {
        await prefs.setInt('toke_sos_alert_baseline_id', _sosAlertBaselineId!);
      }
      if (raceStartAt != null) {
        await prefs.setString('toke_race_start_at', raceStartAt!.toUtc().toIso8601String());
      }
      await prefs.setString('toke_team_start_times', jsonEncode(
          teamStartTimes.map((id, time) => MapEntry(id, time.toUtc().toIso8601String()))));
    } catch (_) {}
  }

  Future<void> _saveQueue() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // снимок: очередь может пополниться прямо сейчас
      await prefs.setString(
          'toke_pending_queue',
          jsonEncode(List<Map<String, dynamic>>.from(pendingQueue)));
    } catch (_) {}
  }

  Map<String, dynamic> _teamLocalToRow(Team t) => {
        ..._teamToRow(t),
        'withdrawal_cp_id': t.withdrawalCpId,
        'withdrawal_time': t.withdrawalTime,
      };

  Map<String, dynamic> _teamToRow(Team t) => {
        'id': t.id,
        'name': t.name,
        'members': t.members,
        'start_number': t.startNumber,
        'cat': t.cat,
        'color': t.colorValue,
        'progress': t.progress,
        'status': t.status,
      };

  Team _teamFromRow(Map<String, dynamic> r) => Team(
        id: r['id'].toString(),
        name: (r['name'] ?? '').toString(),
        members: (r['members'] ?? '').toString(),
        startNumber: (r['start_number'] as num?)?.toInt() ?? 0,
        cat: _normCat(r['cat']),
        colorValue: (r['color'] as num?)?.toInt() ?? 0xFF0E4A7A,
        progress: (r['progress'] as num?)?.toDouble() ?? 0,
        status: (r['status'] ?? 'На дистанции').toString(),
        withdrawalCpId: (r['withdrawal_cp_id'] as num?)?.toInt(),
        withdrawalTime: r['withdrawal_time']?.toString(),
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
  // Базовая карта загружена в приложение: для подложки не нужен VPN/интернет.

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

  /// Вход по паролю для выбранной роли.
  /// Возвращает null при успехе, иначе текст ошибки.
  /// Зритель входит без пароля. Судья — по PIN своего КП (или мастер-PIN).
  Future<String?> loginAs(AppRole r, String password) async {
    final p = password.trim();
    if (r == AppRole.spectator) {
      await setRole(AppRole.spectator);
      return null;
    }
    if (r == AppRole.staff) {
      if (p != AppConfig.staffPassword && p != AppConfig.masterJudgePin) {
        return 'Неверный пароль штаба';
      }
      judgeUnlocked = true;
      judgeCpId = null;
      await setRole(AppRole.staff);
      return null;
    }
    if (r == AppRole.rider) {
      if (p == AppConfig.riderPassword) {
        await setRole(AppRole.rider);
        return null;
      }
      return 'Неверный пароль гонщика';
    }
    // Судья КП: PIN конкретного КП или мастер-PIN
    if (p == AppConfig.masterJudgePin) {
      judgeUnlocked = true;
      judgeCpId = null;
      await setRole(AppRole.judge);
      return null;
    }
    if (AppConfig.cpPins.containsKey(p)) {
      judgeUnlocked = true;
      judgeCpId = AppConfig.cpPins[p];
      await setRole(AppRole.judge);
      return null;
    }
    return 'Неверный PIN. Судья вводит PIN своего КП, мастер-PIN — только главный судья.';
  }

  /// Мгновенный локальный сброс сессии: вызывается до записи в хранилище,
  /// поэтому экран входа появляется сразу, а не после обращения к диску.
  void logoutLocal() {
    _loggedIn = false;
    _odometerTeamId = null;
    judgeUnlocked = false;
    judgeCpId = null;
    role = AppRole.spectator;
    notifyListeners();
  }

  /// Выход: сбрасывает роль и доступ, возвращает на экран входа.
  Future<void> logout() async {
    // Сначала переключаем UI, не ждём доступности хранилища телефона.
    _loggedIn = false;
    rememberLogin = false;
    judgeUnlocked = false;
    judgeCpId = null;
    role = AppRole.spectator;
    notifyListeners();
    // Выход должен сработать даже если чтение/запись настроек временно упала.
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('toke_role_v1');
      await prefs.remove('toke_remember_login');
      await prefs.remove('toke_judge_cp_id');
    } catch (_) {}
  }

  /// Была ли уже выполнена авторизация (иначе показываем экран входа).
  bool get needsLogin => !_loggedIn;

  /// Локальные настройки прочитаны. До этого экран входа не показываем,
  /// иначе при запомненном входе мелькает «выберите роль».
  bool ready = false;
  bool _loggedIn = false;
  bool rememberLogin = true;

  /// Запоминаем доверенную сессию и роль, но никогда не сохраняем пароль/PIN.
  Future<void> markLoggedIn({bool? remember}) async {
    if (remember != null) rememberLogin = remember;
    _loggedIn = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('toke_remember_login', rememberLogin);
      // Роль закрепляется при каждом входе: экран входа потом спросит
      // только пароль, а не список ролей (выбор — у мастера).
      await prefs.setString('toke_pinned_role', role.name);
      if (rememberLogin) {
        await prefs.setString('toke_role_v1', role.name);
        if (role == AppRole.judge && judgeCpId != null) {
          await prefs.setInt('toke_judge_cp_id', judgeCpId!);
        } else {
          await prefs.remove('toke_judge_cp_id');
        }
      } else {
        await prefs.remove('toke_judge_cp_id');
      }
    } catch (_) {}
  }

  void lockJudge() {
    judgeUnlocked = false;
    judgeCpId = null;
    notifyListeners();
  }

  List<Checkpoint> get servicedCheckpoints =>
      checkpoints.where((c) => c.serviced).toList();

  /// Сейчас по Москве (UTC+3) — независимо от часового пояса телефона
  /// и от того, что в нём выставлено вручную.
  DateTime get moscowNow => DateTime.now()
      .toUtc()
      .add(const Duration(hours: 3))
      .subtract(Duration(seconds: clockSkewSeconds ?? 0));

  /// Время события для записи в базу и журнал.
  /// В боевом режиме — реальное МОСКОВСКОЕ время, в демо — виртуальные часы гонки.
  String get liveClockLabel {
    if (!liveMode) return clockLabel;
    final d = moscowNow;
    return "${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')} "
        "${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:"
        "${d.second.toString().padLeft(2, '0')}";
  }

  /// Метка времени для журнала: в боевом режиме — реальное МСК-время,
  /// в демо — виртуальные часы гонки (так и было задумано: журнал не врёт).
  String get logStamp => liveClockLabel;

  /// Тестовый/серверный вход: заголовок Date ответа (RFC 1123) →
  /// расхождение часов телефона и сервера (сервер − телефон, секунд).
  void applyServerTimeHeaderForTest(String header) {
    final server = _parseRfc1123(header);
    clockSkewSeconds =
        server == null ? null : server.difference(DateTime.now().toUtc()).inSeconds;
    notifyListeners();
  }

  DateTime? _parseRfc1123(String raw) {
    final m = RegExp(
            r'^\w{3}, (\d{2}) (\w{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2}) GMT$')
        .firstMatch(raw.trim());
    if (m == null) return null;
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final mo = months.indexOf(m.group(2)!);
    if (mo < 0) return null;
    return DateTime.utc(
        int.parse(m.group(3)!),
        mo + 1,
        int.parse(m.group(1)!),
        int.parse(m.group(4)!),
        int.parse(m.group(5)!),
        int.parse(m.group(6)!));
  }

  /// Заголовок Date из ответа базы: подтягиваем часы телефона по серверу
  /// и пишем в журнал один раз за сеанс (чтобы не засорять лог).
  void _syncSkewFromHeader(String? raw) {
    if (raw == null) return;
    final server = _parseRfc1123(raw);
    if (server == null) return;
    final skew = server.difference(DateTime.now().toUtc()).inSeconds;
    if (skew.abs() < 60 || clockSkewSeconds == skew) return;
    clockSkewSeconds = skew;
    if (!_skewLogged) {
      _skewLogged = true;
      logEntries.insert(
          0,
          '$liveClockLabel — время отметок подтянуто по серверу. '
          'Поправьте дату и время в настройках телефона.');
      _trimLog();
      notifyListeners();
    }
  }

  /// Предупреждение о сбитых часах (пусто — всё в порядке).
  String get clockSkewWarning {
    final skew = clockSkewSeconds;
    if (skew == null || skew.abs() < 60) return '';
    final mins = skew.abs() ~/ 60;
    final sign = skew > 0 ? '+' : '-';
    final now = moscowNow;
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    return 'Время устройства не по серверу: расхождение $sign$mins мин. '
        'Журнал может смещаться — сверьте часы. МСК (сейчас $hh:$mm).';
  }

  /// Метка времени для базы: ISO-8601 с явным смещением +03:00.
  /// (moscowNow — это UTC, сдвинутый на 3 часа, поэтому «Z» заменяем на +03:00.)
  String get stampIso =>
      moscowNow.toIso8601String().replaceFirst('Z', '+03:00');

  /// Полная проверка: МСК-время, секунды и расхождение с поясом телефона.
  String get moscowNowFull {
    final d = moscowNow;
    return "${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')} "
        "${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:"
        "${d.second.toString().padLeft(2, '0')}";
  }

  /// Часовой пояс телефона — для предупреждения в настройках.
  String get deviceZoneLabel {
    final off = DateTime.now().timeZoneOffset;
    final sign = off.isNegative ? '-' : '+';
    final h = off.inHours.abs();
    final m = off.inMinutes.abs() % 60;
    return "UTC$sign$h${m > 0 ? ':${m.toString().padLeft(2, '0')}' : ''} "
        "(${DateTime.now().timeZoneName})";
  }

  /// true, если пояс телефона не московский — тогда судье показываем предупреждение.
  bool get zoneLooksWrong => DateTime.now().timeZoneOffset.inMinutes != 180;

  /// Что показывать как «сейчас» в интерфейсе: МСК-время в боевом режиме.
  String get nowLabel => liveMode ? liveClockLabel : clockLabel;

  String get clockLabel {
    final total = 10 * 60 + raceMinutes;
    final day = 3 + (total ~/ (24 * 60));
    final hh = (total % (24 * 60)) ~/ 60;
    final mm = total % 60;
    return "${day.toString().padLeft(2, '0')}.03 ${hh.toString().padLeft(2, '0')}:${mm.toString().padLeft(2, '0')}";
  }

  /// Запись трека сейчас идёт (для интерфейса).
  bool get trackIsRecording => riderTracking;

  /// Режим максимальной точности трекера.
  bool get preciseTracking => _preciseTracking;

  /// Тестовый ввод текущей скорости (0 — стоим, 5 — едем).
  void setSpeedForTest(double metersPerSecond) {
    _speedForTest = metersPerSecond;
    notifyListeners();
  }

  Future<void> setPreciseTracking(bool enabled) async {
    _preciseTracking = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('toke_precise_tracking', enabled);
    } catch (_) {}
    notifyListeners();
  }

  /// Интервал записи точек: точный режим → точнее всех, движение → чаще
  /// стоянки; но даже самый редкий режим чаще порога «нет данных».
  int get pointIntervalSeconds => preciseTracking
      ? AppConfig.precisePointSeconds
      : (_speedForTest >= AppConfig.riderMediumSpeedMps
          ? AppConfig.movingPointSeconds
          : AppConfig.idlePointSeconds);

  int get pollIntervalSeconds => preciseTracking
      ? AppConfig.precisePollSeconds
      : (_speedForTest >= AppConfig.riderMediumSpeedMps
          ? AppConfig.movingPollSeconds
          : AppConfig.idlePollSeconds);

  /// Порог «команда пропала» — точка должна идти чаще, чем он наступает.
  int get fixSilenceMinutes => 10;

  /// Просьба карты показать команду: карта следит за счётчиком [mapFocusSeq].
  Future<void> requestMapFocus(String teamId) async {
    mapFocusTeamId = teamId;
    mapFocusSeq++;
    notifyListeners();
  }

  /// Меню «⋮» в шапке (выход, смена роли) доступно всем: у гонщика
  /// шапочных кнопок нет, но тупика быть не должно — «⋮» всегда есть.
  bool get canLogout => true;

  /// Один раз за установку: «Это телефон штаба?» (см. main._maybeAskMaster).
  void markMasterPromptHandled(bool handled) {
    masterPromptHandled = handled;
    () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('toke_master_prompt_done', handled);
      } catch (_) {}
    }();
  }

  Future<void> setMasterDevice(bool isMaster) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('toke_master_device', isMaster);
    } catch (_) {}
    logEntries.insert(
        0, '$logStamp — телефон штаба: ${isMaster ? 'мастер' : 'обычный'}');
    _trimLog();
    notifyListeners();
  }

  /// Точка последнего полученного GPS-фикса одного участника.
  /// Не усредняем трекеры команды: это две независимые GPS-позиции.
  LatLng teamPosition(Team t) {
    final fixes = lastMemberFix[t.id];
    if (fixes != null && fixes.isNotEmpty) {
      final times = lastMemberFixAt[t.id] ?? const <int, DateTime>{};
      var selected = fixes.entries.first;
      for (final entry in fixes.entries.skip(1)) {
        final currentAt = times[entry.key];
        final selectedAt = times[selected.key];
        if (currentAt != null &&
            (selectedAt == null || currentAt.isAfter(selectedAt))) {
          selected = entry;
        }
      }
      return selected.value;
    }
    final live = trackLogs[t.id];
    if (live != null && live.isNotEmpty) return live.points.last;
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

  List<List<LatLng>> teamMemberTracks(Team t) =>
      (memberTrackLogs[t.id]?.values ?? const <TrackLog>[])
          .where((line) => line.isNotEmpty)
          .map((line) => line.points)
          .toList();

  /// Линии участников, нарезанные на куски: карта рисует их отдельными
  /// полилиниями, поэтому паузы и прыжки не превращаются в прямые.
  List<List<List<LatLng>>> teamMemberTrackSegments(Team t) =>
      (memberTrackLogs[t.id]?.values ?? const <TrackLog>[])
          .where((line) => line.isNotEmpty)
          .map((line) => line.segments())
          .toList();

  List<LatLng> teamTrack(Team t) {
    final live = trackLogs[t.id];
    if (live != null && live.isNotEmpty) return live.points;
    final pts = <LatLng>[];
    final upto = t.progress.floor().clamp(0, checkpoints.length - 1);
    for (int i = 0; i <= upto; i++) {
      pts.add(checkpoints[i].position);
    }
    pts.add(teamPosition(t));
    return pts;
  }

  /// Куски линии команды для карты (с разрывами на паузах и прыжках).
  List<List<LatLng>> teamTrackSegments(Team t) {
    final live = trackLogs[t.id];
    if (live != null && live.isNotEmpty) return live.segments();
    return [teamTrack(t)];
  }

  /// Только для тестов: положить готовую линию трека без GPS-службы.
  @visibleForTesting
  void setTrackForTest(String teamId, List<LatLng> points,
      {DateTime? at}) {
    final log = trackLogs.putIfAbsent(teamId, () => TrackLog());
    log.clear();
    for (final point in points) {
      log.add(point.latitude, point.longitude, at: at);
    }
  }

  /// Последний КП, подтверждённый приходом. Для схода хранится и локально,
  /// и в событии kind=7, чтобы значение переживало перезапуск и синхронизацию.
  Checkpoint? lastTakenCheckpointFor(Team team) {
    if (checkpoints.isEmpty) return null;
    var lastIndex = -1;
    if (team.withdrawalCpId != null) {
      lastIndex = checkpoints.indexWhere((c) => c.id == team.withdrawalCpId);
    }
    for (final visit in team.visits) {
      if (visit.arrival == null) continue;
      final index = checkpoints.indexWhere((c) => c.id == visit.cpId);
      if (index > lastIndex) lastIndex = index;
    }
    if (lastIndex >= 0) return checkpoints[lastIndex];
    // A position estimate/manual progress is not a confirmed arrival.
    return null;
  }

  bool isWithdrawn(Team team) =>
      team.withdrawalCpId != null && !team.status.startsWith('Финиш');

  /// Единая подпись статуса для таблицы, карты, штаба и результатов.
  String statusLabel(Team team) {
    final cp = lastTakenCheckpointFor(team);
    final withdrawal = cp == null
        ? 'Сход'
        : 'Сход • КП ${cp.shortName.isNotEmpty ? cp.shortName : cp.name} (${cp.km} км)';
    if (team.status.contains('SOS')) {
      return team.withdrawalCpId == null
          ? team.status
          : '${team.status} • $withdrawal';
    }
    if (team.status.startsWith('Финиш')) return team.status;
    if (team.withdrawalCpId != null) return withdrawal;
    return team.status;
  }

  /// Километры команды по последнему подтверждённому КП.
  /// Для участника со сходом берём сохранённый КП, а не его текущую GPS-метку.
  int kmFor(Team t) {
    if (checkpoints.isEmpty) return 0;
    if (t.withdrawalCpId != null) {
      final saved = checkpoints.where((c) => c.id == t.withdrawalCpId).toList();
      if (saved.isNotEmpty) return saved.first.km;
    }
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

  /// Проверка перед записью: чего не хватает и что выглядит подозрительно.
  /// Возвращает null, если записывать можно.
  String? checkVisit({required int cpId, required String teamId, required bool isArrival}) {
    final c = checkpoints.firstWhere((e) => e.id == cpId, orElse: () => checkpoints.first);
    final t = teams.where((e) => e.id == teamId).toList();
    if (t.isEmpty) return "Команда не выбрана.";
    final team = t.first;
    Visit? v;
    for (final x in team.visits) {
      if (x.cpId == cpId) v = x;
    }
    if (isArrival) {
      if (v?.arrival != null) {
        return "ПОВТОР: у команды ${team.title} приход на КП ${c.name} "
            "уже записан в ${v!.arrival}.";
      }
    } else {
      // Финишный КП: уход там не ставится вообще. Команда пришла на финиш —
      // и всё, дальше её маршрут не измеряется. Раньше «Уход» на финише
      // записывался и путал ведомость (лишняя строка в итогах).
      if (checkpoints.isNotEmpty && cpId == checkpoints.last.id) {
        return "Финишный КП: уход не ставится, фиксируется только приход "
            "команды ${team.title}.";
      }
      if (v?.arrival == null) {
        return "Команда ${team.title} ещё не отмечена на приход в КП ${c.name}. "
            "Сначала «Приход».";
      }
      final visit = v;
      if (visit != null && visit.departure != null) {
        // Уход, записанный РАНЬШЕ текущего прихода, — остаток прошлого
        // захода на КП (команда приходит на КП второй раз). Он не должен
        // блокировать выпуск: блокируем только «свежий» уход.
        final dep = _parseStamp(visit.departure!);
        final arr =
            visit.arrival == null ? null : _parseStamp(visit.arrival!);
        if (dep == null || arr == null || !dep.isBefore(arr)) {
          return "ПОВТОР: уход команды ${team.title} с КП ${c.name} "
              "уже записан в ${visit.departure}.";
        }
      }
    }
    return null;
  }

  /// Мягкое предупреждение (записать можно, но судья должен подтвердить).
  String? warnVisit({required int cpId, required String teamId}) {
    final t = teams.where((e) => e.id == teamId).toList();
    if (t.isEmpty) return null;
    final c = checkpoints.firstWhere((e) => e.id == cpId, orElse: () => checkpoints.first);
    if (t.first.status.startsWith("Финиш") && cpId != checkpoints.last.id) {
      return "Команда ${t.first.title} уже на финише, а отметка ставится на КП ${c.name}.";
    }
    return null;
  }

  /// «Приход + уход» одним действием — когда команда уже уехала.
  Future<void> addVisitBoth({required int cpId, required String teamId, String? comment}) async {
    final block = checkVisit(cpId: cpId, teamId: teamId, isArrival: true);
    if (block == null) {
      await addVisit(cpId: cpId, teamId: teamId, isArrival: true, comment: comment);
    }
    await addVisit(cpId: cpId, teamId: teamId, isArrival: false, comment: comment);
  }

  /// Сколько команд не закрыли приход на этом КП (для предупреждения судье).
  int openArrivalsCount(int cpId) {
    var n = 0;
    for (final t in teams) {
      Visit? v;
      for (final x in t.visits) {
        if (x.cpId == cpId) v = x;
      }
      if (v?.arrival != null && v?.departure == null) n++;
    }
    return n;
  }

  Future<void> addVisit({
    required int cpId,
    required String teamId,
    required bool isArrival,
    String? comment,
  }) async {
    final problem = checkVisit(cpId: cpId, teamId: teamId, isArrival: isArrival);
    if (problem != null) {
      lastSyncStatus = problem;
      logEntries.insert(0, "$liveClockLabel — ОТКАЗ: $problem");
      _trimLog();
      notifyListeners();
      return;
    }

    final t = teams.firstWhere((e) => e.id == teamId);
    final c = checkpoints.firstWhere((e) => e.id == cpId);
    final now = liveClockLabel;
    // Автор отметки: имя судьи с этого устройства. Пишется и в визит,
    // и в базу (events.judge_name), чтобы штаб видел, кто снял отметку.
    final author = judgeSignatureForMark();
    final who = author.isEmpty ? '' : ' • $author';
    Visit? v;
    for (final x in t.visits) {
      if (x.cpId == cpId) v = x;
    }
    v ??= Visit(cpId: cpId);
    if (!t.visits.contains(v)) t.visits.add(v);
    if (isArrival) {
      v.arrival = now;
      // Новый приход открывает свежий визит: уход, записанный раньше
      // него, — остаток прошлого захода на КП и не должен его пережить
      // (баг 24.12: «Выпустить» упирался в уход от прошлого визита).
      final oldDep = v.departure == null ? null : _parseStamp(v.departure!);
      final newArr = _parseStamp(now);
      if (oldDep != null && newArr != null && oldDep.isBefore(newArr)) {
        v.departure = null;
      }
      activeCpTimers['${cpId}_$teamId'] = DateTime.now();
    } else {
      v.departure = now;
      v.departureJudge = author;
      activeCpTimers.remove('${cpId}_$teamId');
    }
    if (comment != null && comment.isNotEmpty) v.comment = comment;

    final targetIdx = checkpoints.indexWhere((e) => e.id == cpId);
    if (targetIdx > t.progress) t.progress = targetIdx.toDouble();
    if (isArrival && t.withdrawalCpId != null) {
      final savedIndex = checkpoints.indexWhere((e) => e.id == t.withdrawalCpId);
      if (targetIdx > savedIndex) t.withdrawalCpId = cpId;
    }
    if (checkpoints.isNotEmpty && targetIdx == checkpoints.length - 1) {
      t.status = "Финиш ✅";
    }

    _markFeedback();
    _maybeAutoBackup();
    lastRecordInfo = "$now — ${t.title}, КП ${c.name}: "
        "${isArrival ? 'приход' : 'уход'}$who";
    logEntries.insert(0,
        "$now — ${t.title}: ${isArrival ? 'приход' : 'уход'} на КП ${c.name}$who${comment != null && comment.isNotEmpty ? ' • $comment' : ''}");
    _trimLog();

    pendingQueue.add({
      'team_id': teamId,
      'cp_id': cpId,
      'kind': isArrival ? 0 : 1,
      'time_label': now,
      'comment': comment ?? '',
      'lat': c.lat,
      'lng': c.lng,
      'judge_name': author,
      'created_at': stampIso,
    });
    await _saveLocal();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) await syncPending();
  }

  /// Разбор ручной отметки: 'чч:мм', 'чч:мм:сс', 'дд.мм чч:мм[:сс]'
  /// (московская стена) → мгновение UTC. Мусор → null.
  DateTime? _parseStamp(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return null;
    final now = moscowNow;
    final dm = RegExp(r'^(\d{1,2})\.(\d{1,2})\s+(.+)$').firstMatch(s);
    if (dm != null) {
      final d = int.tryParse(dm.group(1)!);
      final mo = int.tryParse(dm.group(2)!);
      if (d == null || mo == null || d < 1 || d > 31 || mo < 1 || mo > 12) {
        return null;
      }
      final t = _parseTimeOnly(dm.group(3)!);
      if (t == null) return null;
      return DateTime.utc(now.year, mo, d, t.$1, t.$2, t.$3)
          .subtract(const Duration(hours: 3));
    }
    final t = _parseTimeOnly(s);
    if (t == null) return null;
    final wall = DateTime.utc(now.year, now.month, now.day, t.$1, t.$2, t.$3);
    // После полуночи введённое «23:46» означает ВЧЕРА, а не сегодняшний
    // вечер (иначе ручная правка в00:xx уходит в будущее на сутки).
    final adjusted = wall.difference(now) > const Duration(hours: 18)
        ? wall.subtract(const Duration(days: 1))
        : wall;
    return adjusted.subtract(const Duration(hours: 3));
  }

  (int, int, int)? _parseTimeOnly(String s) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})(?::(\d{2}))?$').firstMatch(s.trim());
    if (m == null) return null;
    final h = int.parse(m.group(1)!);
    final mi = int.parse(m.group(2)!);
    final se = m.group(3) == null ? 0 : int.parse(m.group(3)!);
    if (h > 23 || mi > 59 || se > 59) return null;
    return (h, mi, se);
  }

  /// Мгновение прихода по подписи — отсчёт выпуска идёт от него,
  /// а не от открытия экрана.
  DateTime? arrivalMoment(String label) => _parseStamp(label);

  /// Ручная отметка времени на КП. null — успех, иначе текст отказа.
  Future<String?> recordVisitTime({
    required int cpId,
    required String teamId,
    required bool isArrival,
    required String timeLabel,
    bool allowCorrect = false,
  }) async {
    final t = teams.where((e) => e.id == teamId).toList();
    final c = checkpoints.where((e) => e.id == cpId).toList();
    if (t.isEmpty || c.isEmpty) return 'команда или КП не найдены';
    final team = t.first;
    final cp = c.first;
    if (team.withdrawalCpId != null) {
      return 'сход — отметки не ставятся, сначала снимите сход';
    }
    final parsed = _parseStamp(timeLabel);
    if (parsed == null) {
      return 'Непонятное время "$timeLabel" — нужен формат чч:мм '
          'или дд.мм чч:мм';
    }
    Visit? v;
    for (final x in team.visits) {
      if (x.cpId == cpId) v = x;
    }
    final current =
        v == null ? null : (isArrival ? v.arrival : v.departure);
    if (current != null && current.isNotEmpty && !allowCorrect) {
      return 'уже записано $current — правка только с разрешением';
    }
    if (!isArrival) {
      final arr = v?.arrival;
      if (arr != null && arr.isNotEmpty) {
        final a = _parseStamp(arr);
        if (a != null && parsed.isBefore(a)) {
          return 'уход раньше прихода — не записано';
        }
      }
    }
    v ??= Visit(cpId: cpId);
    if (!team.visits.contains(v)) team.visits.add(v);
    final String label;
    if (timeLabel.contains('.')) {
      label = timeLabel.trim();
    } else {
      final msk = parsed.add(const Duration(hours: 3));
      label =
          '${msk.day.toString().padLeft(2, '0')}.${msk.month.toString().padLeft(2, '0')} '
          '${timeLabel.trim()}';
    }
    if (isArrival) {
      v.arrival = label;
      v.arrivalManual = true;
      activeCpTimers['${cpId}_$teamId'] = DateTime.now();
    } else {
      v.departure = label;
      activeCpTimers.remove('${cpId}_$teamId');
    }
    final targetIdx = checkpoints.indexWhere((e) => e.id == cpId);
    if (targetIdx > team.progress) team.progress = targetIdx.toDouble();
    if (isArrival && team.withdrawalCpId != null) {
      final savedIndex =
          checkpoints.indexWhere((e) => e.id == team.withdrawalCpId);
      if (targetIdx > savedIndex) team.withdrawalCpId = cpId;
    }
    if (checkpoints.isNotEmpty && targetIdx == checkpoints.length - 1) {
      team.status = 'Финиш ✅';
    }
    final who =
        stewardName.trim().isEmpty ? '' : ' • ${stewardName.trim()}';
    _markFeedback();
    _maybeAutoBackup();
    lastRecordInfo =
        '$label — ${team.title}, КП ${cp.name}: ${isArrival ? 'приход' : 'уход'} (вручную)$who';
    logEntries.insert(
        0,
        '$label — ${team.title}: ${isArrival ? 'приход' : 'уход'} на КП '
        '${cp.name} (вручную)$who');
    _trimLog();
    pendingQueue.add({
      'team_id': teamId,
      'cp_id': cpId,
      'kind': isArrival ? 0 : 1,
      'time_label': label,
      'comment': '',
      'lat': cp.lat,
      'lng': cp.lng,
      'created_at': stampIso,
    });
    await _saveLocal();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) await syncPending();
    return null;
  }

  /// Снять сход вручную: команда снова на дистанции. На другие телефоны
  /// уходит kind 12; старые записи kind 7 сход больше не возвращают.
  Future<String?> reopenTeam(String teamId) async {
    final found = teams.where((team) => team.id == teamId).toList();
    if (found.isEmpty) return 'команда не найдена';
    final team = found.first;
    team.withdrawalCpId = null;
    team.withdrawalTime = null;
    if (!team.status.contains('SOS') && !team.status.startsWith('Финиш')) {
      team.status = 'На дистанции';
    }
    _withdrawalLiftedAt[teamId] = DateTime.now().toUtc();
    final label = liveClockLabel;
    lastSyncStatus = 'Сход снят: ${team.title} снова на дистанции';
    logEntries.insert(0, '$label — ${team.title}: сход снят вручную');
    _trimLog();
    pendingQueue.add({
      'team_id': teamId,
      'cp_id': 0,
      'kind': 12,
      'time_label': label,
      'comment': 'сход снят',
      'created_at': stampIso,
    });
    await _saveLocal();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) await syncPending();
    return null;
  }

  Checkpoint? get startCheckpoint {
    if (checkpoints.isEmpty) return null;
    for (final cp in checkpoints) {
      if (cp.shortName.toLowerCase().contains('старт') ||
          cp.name.toLowerCase().contains('старт')) return cp;
    }
    return checkpoints.first;
  }

  bool get raceStarted => raceStartAt != null;
  int get startOpenMinutes => _schedOpen;
  int get startCloseMinutes => _schedClose;
  bool get scheduleEnabled => _schedEnabled;

  /// Минут от полуночи по Москве — окна расписания считаются от них,
  /// а не «от нажатия кнопки».
  int moscowMinutesOfDay() {
    final d = moscowNow;
    return d.hour * 60 + d.minute;
  }

  String _hhmm(int m) =>
      '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

  String get startOpenLabel => _hhmm(_schedOpen);
  String get startCloseLabel => _hhmm(_schedClose);
  String get moveWindowLabel => '${_hhmm(_schedMoveFrom)}–${_hhmm(_schedMoveTo)}';

  bool get movementAllowed =>
      !_schedEnabled ||
      (moscowMinutesOfDay() >= _schedMoveFrom &&
          moscowMinutesOfDay() < _schedMoveTo);

  /// До открытия старта (рамки включены).
  bool get startWindowNotYetOpen =>
      _schedEnabled && moscowMinutesOfDay() < _schedOpen;
  bool get startWindowClosed =>
      _schedEnabled && moscowMinutesOfDay() >= _schedClose;
  bool get startWindowOpen =>
      _schedEnabled &&
      moscowMinutesOfDay() >= _schedOpen &&
      moscowMinutesOfDay() < _schedClose;

  /// Крайний срок выхода: при выключенных рамках — 30 минут от объявленного
  /// старта, при включённых — время закрытия окна старта в день гонки.
  DateTime get startWindowDeadline {
    final started = raceStartAt;
    if (started == null) return DateTime.now().add(startWindow);
    if (!_schedEnabled) return started.add(startWindow);
    final msk = started.toUtc().add(const Duration(hours: 3));
    return DateTime.utc(msk.year, msk.month, msk.day, _schedClose ~/ 60,
            _schedClose % 60)
        .subtract(const Duration(hours: 3));
  }

  /// Правка рамок расписания с сохранением на телефоне.
  Future<void> setRaceSchedule({
    bool? enabled,
    int? startOpen,
    int? startClose,
    int? moveFrom,
    int? moveTo,
  }) async {
    if (enabled != null) _schedEnabled = enabled;
    if (startOpen != null && startOpen >= 0 && startOpen < 24 * 60) {
      _schedOpen = startOpen;
    }
    if (startClose != null && startClose >= 0 && startClose < 24 * 60) {
      _schedClose = startClose;
    }
    if (moveFrom != null && moveFrom >= 0 && moveFrom < 24 * 60) {
      _schedMoveFrom = moveFrom;
    }
    if (moveTo != null && moveTo >= 0 && moveTo < 24 * 60) {
      _schedMoveTo = moveTo;
    }
    // Закрытие раньше открытия бессмысленно — сдвигаем на полчаса.
    if (_schedClose <= _schedOpen) _schedClose = (_schedOpen + 30) % (24 * 60);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('toke_sched_enabled', _schedEnabled);
      await prefs.setInt('toke_sched_open', _schedOpen);
      await prefs.setInt('toke_sched_close', _schedClose);
      await prefs.setInt('toke_sched_move_from', _schedMoveFrom);
      await prefs.setInt('toke_sched_move_to', _schedMoveTo);
    } catch (_) {}
    notifyListeners();
  }
  String get raceStartLabel =>
      raceStartAt == null ? '—' : _moscowLabelFor(raceStartAt!);

  /// База нумерации дней: ручная дата → день объявленного старта →
  /// первая отметка. Ручная дата главнее — организатор задаёт её руками.
  DateTime get raceBaseDate =>
      raceStartDate ?? _raceStartDay() ?? _firstVisitDate() ?? DateTime.now();

  DateTime? _raceStartDay() {
    final at = raceStartAt;
    if (at == null) return null;
    final msk = at.toUtc().add(const Duration(hours: 3));
    return DateTime(msk.year, msk.month, msk.day);
  }

  DateTime? _firstVisitDate() {
    DateTime? min;
    for (final t in teams) {
      for (final v in t.visits) {
        final s = (v.arrival ?? '').trim();
        final m = RegExp(r'^(\d{1,2})\.(\d{1,2}) ').firstMatch(s);
        if (m == null) continue;
        final d = int.tryParse(m.group(1)!);
        final mo = int.tryParse(m.group(2)!);
        if (d == null || mo == null || d < 1 || d > 31 || mo < 1 || mo > 12) {
          continue;
        }
        final day = DateTime(moscowNow.year, mo, d);
        if (min == null || day.isBefore(min)) min = day;
      }
    }
    return min;
  }

  /// Номер дня для отметки 'дд.мм …': 1 — первый день. Даты раньше базы
  /// и отметки без даты — вне нумерации (null).
  int? dayNumberFor(String stamp) {
    final m = RegExp(r'^(\d{1,2})\.(\d{1,2}) ').firstMatch(stamp.trim());
    if (m == null) return null;
    final d = int.tryParse(m.group(1)!);
    final mo = int.tryParse(m.group(2)!);
    if (d == null || mo == null || d < 1 || d > 31 || mo < 1 || mo > 12) {
      return null;
    }
    final day = DateTime(moscowNow.year, mo, d);
    DateTime base;
    if (raceStartDate != null) {
      base = raceStartDate!;
    } else if (_raceStartDay() != null) {
      base = _raceStartDay()!;
    } else {
      final first = _firstVisitDate();
      if (first == null) return null;
      base = first;
    }
    final diff = day.difference(base).inDays;
    if (diff < 0) return null;
    return diff + 1;
  }

  /// Подпись отметки: в многодневке — 'Д2 · 16.12 09:00', без даты — как есть.
  String markLabel(String stamp) {
    final day = dayNumberFor(stamp);
    return day == null ? stamp : 'Д$day · $stamp';
  }

  /// В отметках две и более даты — гонка многодневная.
  bool get multiDay {
    final dates = <String>{};
    for (final t in teams) {
      for (final v in t.visits) {
        final s = (v.arrival ?? '').trim();
        final m = RegExp(r'^(\d{1,2}\.\d{1,2}) ').firstMatch(s);
        if (m != null) dates.add(m.group(1)!);
      }
    }
    return dates.length >= 2;
  }

  /// Дата первого дня вручную; null — снова автоподсчёт по отметкам.
  /// На другие телефоны уходит событие kind 14.
  Future<void> setRaceStartDate(DateTime? date) async {
    raceStartDate =
        date == null ? null : DateTime(date.year, date.month, date.day);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (raceStartDate == null) {
        await prefs.remove('toke_race_date');
      } else {
        await prefs.setString(
            'toke_race_date', raceStartDate!.toIso8601String());
      }
    } catch (_) {}
    final raw = raceStartDate == null
        ? ''
        : '${raceStartDate!.year.toString().padLeft(4, '0')}-'
            '${raceStartDate!.month.toString().padLeft(2, '0')}-'
            '${raceStartDate!.day.toString().padLeft(2, '0')}';
    pendingQueue.add({
      'team_id': '',
      'cp_id': 0,
      'kind': 14,
      'time_label': liveClockLabel,
      'comment': 'TOKE_RACE_DATE:$raw',
      'created_at': stampIso,
    });
    logEntries.insert(
        0,
        '$logStamp — дата первого дня: '
        '${raceStartDate == null ? 'автоподсчёт' : raw}');
    _trimLog();
    await _saveLocal();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) await syncPending();
  }

  bool teamHasStarted(String teamId) => teamStartTimes.containsKey(teamId);
  String teamStartLabel(String teamId) {
    final instant = teamStartTimes[teamId];
    return instant == null ? '—' : _moscowLabelFor(instant);
  }

  void _restorePendingWithdrawals() {
    for (final entry in _pendingWithdrawals.entries) {
      final matches = teams.where((item) => item.id == entry.key).toList();
      final cp = checkpoints.where((item) => item.id == entry.value.cpId).toList();
      if (matches.isEmpty || cp.isEmpty) continue;
      final team = matches.first;
      if (team.status.startsWith('Финиш')) continue;
      final lifted = _withdrawalLiftedAt[entry.key];
      final created = DateTime.tryParse(entry.value.createdAt)?.toUtc();
      if (lifted != null && created != null && !created.isAfter(lifted)) {
        continue; // сход уже снят позже этой записи
      }
      team.withdrawalCpId = entry.value.cpId;
      team.withdrawalTime = entry.value.timeLabel;
      if (!team.status.contains('SOS')) team.status = 'Сход';
    }
  }

  void _restoreTeamStartMarks() {
    if (raceStartAt != null) {
      for (final team in teams) {
        if (!teamHasStarted(team.id) && team.withdrawalCpId == null &&
            !team.status.contains('SOS') && !team.status.startsWith('Финиш')) {
          team.status = 'Ожидает старта';
        }
      }
    }
    final cp = startCheckpoint;
    if (cp == null) return;
    final startIndex = checkpoints.indexWhere((item) => item.id == cp.id);
    for (final entry in teamStartTimes.entries) {
      final matches = teams.where((item) => item.id == entry.key).toList();
      if (matches.isEmpty) continue;
      final team = matches.first;
      Visit? visit;
      for (final item in team.visits) {
        if (item.cpId == cp.id) visit = item;
      }
      visit ??= Visit(cpId: cp.id);
      if (!team.visits.contains(visit)) team.visits.add(visit);
      visit.departure ??= _moscowLabelFor(entry.value);
      if (startIndex >= 0 && startIndex > team.progress) {
        team.progress = startIndex.toDouble();
      }
      if (team.withdrawalCpId == null && !team.status.contains('SOS') &&
          !team.status.startsWith('Финиш')) team.status = 'На дистанции';
    }
  }

  String get startWindowStatus {
    final started = raceStartAt;
    if (started == null) return 'Общий старт ещё не объявлен';
    final remaining = started.add(startWindow).difference(DateTime.now().toUtc());
    if (remaining.isNegative || remaining == Duration.zero) return 'Окно старта закрыто';
    final seconds = remaining.inSeconds;
    return 'До закрытия окна: ${(seconds ~/ 60).toString().padLeft(2, '0')}:'
        '${(seconds % 60).toString().padLeft(2, '0')}';
  }

  bool _canManageRaceStart() =>
      role == AppRole.staff || (role == AppRole.judge && judgeUnlocked);

  String _moscowLabelFor(DateTime instant) {
    final d = instant.toUtc().add(const Duration(hours: 3));
    return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')} '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:'
        '${d.second.toString().padLeft(2, '0')}';
  }

  String _moscowIsoFor(DateTime instant) =>
      instant.toUtc().add(const Duration(hours: 3)).toIso8601String()
          .replaceFirst('Z', '+03:00');

  /// Объявить единый официальный старт для всех команд и открыть окно выхода 30 минут.
  Future<bool> startRace() async {
    if (!_canManageRaceStart() || raceStartAt != null || teams.isEmpty) return false;
    final cp = startCheckpoint;
    if (cp == null) return false;
    final instant = DateTime.now().toUtc();
    final label = _moscowLabelFor(instant);
    final startIndex = checkpoints.indexWhere((item) => item.id == cp.id);
    raceStartAt = instant;
    for (final team in teams) {
      if (startIndex >= 0) team.progress = startIndex.toDouble();
      if (!team.status.contains('SOS') &&
          !team.status.startsWith('Финиш') &&
          team.withdrawalCpId == null &&
          !teamHasStarted(team.id)) {
        team.status = 'Ожидает старта';
      }
      pendingQueue.add({
        'team_id': team.id,
        'cp_id': cp.id,
        'kind': 8,
        'time_label': label,
        'comment': 'RACE_START:${instant.toIso8601String()}',
        'lat': cp.lat,
        'lng': cp.lng,
        'created_at': _moscowIsoFor(instant),
      });
    }
    logEntries.insert(0, '$label — ОБЩИЙ СТАРТ гонки. Окно выхода — 30 минут.');
    _trimLog();
    await _saveLocal();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) await syncPending();
    return true;
  }

  /// Судья фиксирует фактический выход команды от стартового КП.
  /// Отметка выхода команды. НЕ зависит от объявленного общего старта:
  /// работает всегда, а рамки времени (если включены) — по московским часам.
  /// [timeLabel] — ручное время ('чч:мм' или 'дд.мм чч:мм'), без него
  /// берутся текущие часы (и обязательно окно расписания).
  Future<bool> markTeamStarted(String teamId, {String? timeLabel}) async {
    if (!_canManageRaceStart()) {
      lastSyncStatus = 'Нет прав на отметку старта — нужна роль штаба или судьи.';
      notifyListeners();
      return false;
    }
    if (teamHasStarted(teamId)) {
      lastSyncStatus = 'Команда уже стартовала в ${teamStartLabel(teamId)}';
      notifyListeners();
      return false;
    }
    final found = teams.where((team) => team.id == teamId).toList();
    final cp = startCheckpoint;
    if (found.isEmpty || cp == null) {
      lastSyncStatus = 'Не удалось записать старт: нет стартового КП.';
      notifyListeners();
      return false;
    }
    final team = found.first;
    if (team.status.startsWith('Финиш')) {
      lastSyncStatus = 'Команда уже финишировала — старт ей не записывается.';
      notifyListeners();
      return false;
    }
    if (team.withdrawalCpId != null) {
      lastSyncStatus = 'Отказ старта: команда в сходе — сначала снимите '
          'сход, потом отметьте старт.';
      logEntries.insert(
          0, '$liveClockLabel — ОТКАЗ СТАРТА: ${team.title} в сходе');
      _trimLog();
      notifyListeners();
      return false;
    }
    DateTime startInstant;
    if (timeLabel != null) {
      final parsed = _parseStamp(timeLabel);
      if (parsed == null) {
        lastSyncStatus =
            'Непонятное время старта "$timeLabel" — нужен формат чч:мм.';
        logEntries.insert(0,
            '$liveClockLabel — ОТКАЗ СТАРТА: время "$timeLabel" не разобрано');
        _trimLog();
        notifyListeners();
        return false;
      }
      startInstant = parsed;
    } else {
      if (_schedEnabled && !startWindowOpen) {
        lastSyncStatus =
            'Отказ старта: сейчас вне окна $startOpenLabel–$startCloseLabel по Москве.';
        logEntries.insert(
            0,
            '$liveClockLabel — ОТКАЗ СТАРТА: вне окна '
            '$startOpenLabel–$startCloseLabel');
        _trimLog();
        notifyListeners();
        return false;
      }
      startInstant = DateTime.now().toUtc();
    }
    final label = _moscowLabelFor(startInstant);
    teamStartTimes[teamId] = startInstant;
    Visit? visit;
    for (final item in team.visits) {
      if (item.cpId == cp.id) visit = item;
    }
    visit ??= Visit(cpId: cp.id);
    if (!team.visits.contains(visit)) team.visits.add(visit);
    visit.departure = label;
    final startIndex = checkpoints.indexWhere((item) => item.id == cp.id);
    if (startIndex >= 0 && startIndex > team.progress) {
      team.progress = startIndex.toDouble();
    }
    if (!team.status.contains('SOS')) team.status = 'На дистанции';
    _markFeedback();
    _maybeAutoBackup();
    lastRecordInfo = '$label — ${team.title}: СТАРТ с КП ${cp.shortName}';
    logEntries.insert(0, lastRecordInfo!);
    _trimLog();
    pendingQueue.add({
      'team_id': teamId,
      'cp_id': cp.id,
      'kind': 9,
      'time_label': label,
      'comment': timeLabel == null
          ? 'Команда стартовала в течение 30-минутного окна'
          : 'Команда стартовала, время вручную: $timeLabel',
      'lat': cp.lat,
      'lng': cp.lng,
      'created_at': _moscowIsoFor(startInstant),
    });
    await _saveLocal();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) await syncPending();
    return true;
  }

  /// Правка уже записанного старта ручным временем («Поправить время старта»).
  /// null — успех, иначе текст отказа.
  Future<String?> correctTeamStart(String teamId, String timeLabel) async {
    if (!_canManageRaceStart()) {
      return 'Нет прав на отметку старта — нужна роль штаба или судьи.';
    }
    if (!teamHasStarted(teamId)) {
      return 'Старт ещё не записан — отметьте «Стартовала».';
    }
    final parsed = _parseStamp(timeLabel);
    if (parsed == null) {
      return 'Непонятное время "$timeLabel" — нужен формат чч:мм '
          'или дд.мм чч:мм';
    }
    final team = teams.firstWhere((e) => e.id == teamId);
    final cp = startCheckpoint;
    teamStartTimes[teamId] = parsed;
    final label = _moscowLabelFor(parsed);
    if (cp != null) {
      Visit? visit;
      for (final item in team.visits) {
        if (item.cpId == cp.id) visit = item;
      }
      visit ??= Visit(cpId: cp.id);
      if (!team.visits.contains(visit)) team.visits.add(visit);
      visit.departure = label;
    }
    _markFeedback();
    _maybeAutoBackup();
    lastRecordInfo = '$label — ${team.title}: старт поправлен (вручную)';
    logEntries.insert(0, lastRecordInfo!);
    _trimLog();
    pendingQueue.add({
      'team_id': teamId,
      'cp_id': cp?.id ?? 0,
      'kind': 9,
      'time_label': label,
      'comment': 'Команда стартовала, время вручную: $timeLabel',
      'lat': cp?.lat,
      'lng': cp?.lng,
      'created_at': _moscowIsoFor(parsed),
    });
    await _saveLocal();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) await syncPending();
    return null;
  }

  Future<void> _checkStartWindow() async {
    final started = raceStartAt;
    if (started == null) return;
    if (!_schedEnabled) return; // рамки выключены — автосхода нет
    if (_canManageRaceStart() &&
        !_closingStartWindow &&
        !DateTime.now().toUtc().isBefore(startWindowDeadline)) {
      final cp = startCheckpoint;
      if (cp != null) {
        _closingStartWindow = true;
        final deadline = started.add(startWindow);
        try {
          for (final team in List<Team>.from(teams)) {
            if (!teamHasStarted(team.id) &&
                team.withdrawalCpId == null &&
                !team.status.startsWith('Финиш')) {
              await markTeamWithdrawal(
                team.id,
                atCheckpoint: cp,
                eventTime: deadline,
                reason: 'Автоматический сход: не стартовала в течение 30 минут',
                syncImmediately: false,
              );
            }
          }
          if (AppConfig.isOnlineEnabled && pendingQueue.isNotEmpty) {
            await syncPending();
          }
        } finally {
          _closingStartWindow = false;
        }
      }
    }
    notifyListeners();
  }

  /// Фиксирует сход и последний КП с подтверждённым приходом.
  /// Будущие отметки не блокируются; если команда позднее возьмёт следующий КП,
  /// сохранённая точка результата продвинется вместе с реальной отметкой.
  Future<bool> markTeamWithdrawal(
    String teamId, {
    Checkpoint? atCheckpoint,
    DateTime? eventTime,
    String? reason,
    bool syncImmediately = true,
  }) async {
    if (role != AppRole.staff && role != AppRole.judge) return false;
    if (role == AppRole.judge && !judgeUnlocked) return false;
    final found = teams.where((team) => team.id == teamId).toList();
    if (found.isEmpty) return false;
    final team = found.first;
    if (team.status.startsWith('Финиш') || team.withdrawalCpId != null) return false;
    final cp = atCheckpoint ?? lastTakenCheckpointFor(team);
    if (cp == null) return false;

    final now = eventTime == null ? liveClockLabel : _moscowLabelFor(eventTime);
    team.withdrawalCpId = cp.id;
    team.withdrawalTime = now;
    if (!team.status.contains('SOS')) team.status = 'Сход';
    final detail = 'последний КП ${cp.shortName.isNotEmpty ? cp.shortName : cp.name} (${cp.km} км)';
    final reasonText = reason == null ? '' : ' • $reason';
    lastRecordInfo = '$now — ${team.title}: СХОД, $detail$reasonText';
    logEntries.insert(0, lastRecordInfo!);
    _trimLog();
    pendingQueue.add({
      'team_id': teamId,
      'cp_id': cp.id,
      'kind': 7,
      'time_label': now,
      'comment': 'Сход с дистанции; $detail$reasonText',
      'lat': cp.lat,
      'lng': cp.lng,
      'created_at': eventTime == null ? stampIso : _moscowIsoFor(eventTime),
    });
    await _saveLocal();
    notifyListeners();
    if (AppConfig.isOnlineEnabled && syncImmediately) await syncPending();
    return true;
  }

  /// Отменить последнюю свою отметку (в течение 2 минут, только в боевом режиме).
  Future<bool> undoLastVisit() async {
    final info = lastRecordInfo;
    if (info == null) return false;
    // ищем самую свежую отметку в очереди — её и откатываем
    for (var i = pendingQueue.length - 1; i >= 0; i--) {
      final q = pendingQueue[i];
      final kind = (q['kind'] as num?)?.toInt() ?? -1;
      if (kind != 0 && kind != 1) continue;
      final cpId = (q['cp_id'] as num?)?.toInt() ?? 0;
      final teamId = (q['team_id'] ?? '').toString();
      final t = teams.where((e) => e.id == teamId).toList();
      if (t.isEmpty) continue;
      Visit? v;
      for (final x in t.first.visits) {
        if (x.cpId == cpId) v = x;
      }
      if (v != null) {
        if (kind == 0) {
          v.arrival = null;
          activeCpTimers.remove('${cpId}_$teamId');
        } else {
          v.departure = null;
        }
      }
      pendingQueue.removeAt(i);
      lastRecordInfo = null;
      logEntries.insert(0, "$liveClockLabel — ОТМЕНА: ${q['time_label']} "
          "${t.first.title}, КП $cpId");
      _trimLog();
      await _saveLocal();
      notifyListeners();
      return true;
    }
    return false;
  }

  Future<void> addNight(String teamId) async {
    final t = teams.firstWhere((e) => e.id == teamId);
    final pos = teamPosition(t);
    t.nights.add(NightStop(
      position: pos,
      arrival: liveClockLabel,
      departure: "—",
      label: "Ночёвка ${t.nights.length + 1}",
    ));
    logEntries.insert(0, "$liveClockLabel — ${t.title}: ночёвка (точка на треке)");
    _trimLog();

    pendingQueue.add({
      'team_id': teamId,
      'cp_id': 0,
      'kind': 2,
      'time_label': liveClockLabel,
      'comment': 'ночёвка',
      'lat': pos.latitude,
      'lng': pos.longitude,
      'created_at': stampIso,
    });
    await _saveLocal();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) await syncPending();
  }

  /// Только для тестов: прогоняет точку через тот же расчёт одометра,
  /// что и живой GPS, не поднимая фоновую службу геолокации.
  @visibleForTesting
  Future<void> addRiderFixForTest({
    required String teamId,
    required int memberIndex,
    required double lat,
    required double lng,
    DateTime? at,
  }) =>
      addTrackPoint(
        teamId: teamId,
        imei: 'test',
        lat: lat,
        lng: lng,
        memberIndex: memberIndex,
        fixAt: at,
      );

  Future<bool> addTrackPoint({
    required String teamId,
    required String imei,
    required double lat,
    required double lng,
    int memberIndex = 0,
    DateTime? fixAt,
    double? accuracyM,
    double? speedMps,
    double? headingDeg,
    double? altitudeM,
  }) async {
    final pointAt = fixAt ?? DateTime.now();
    // Фильтр выбросов: кривую точку не пишем ни в базу, ни в трек.
    if (!_gpsGuard.accept('$teamId:$memberIndex',
        lat: lat, lng: lng, at: pointAt, accuracyM: accuracyM)) {
      logEntries.insert(
          0,
          "$liveClockLabel — GPS: точка отброшена (точность "
          "${accuracyM?.toStringAsFixed(0) ?? '?'} м или прыжок от последней)");
      _trimLog();
      notifyListeners();
      return false;
    }
    // Максимальная скорость: считаем по уже отфильтрованной точке.
    await _noteSpeed(teamId, memberIndex, speedMps);
    final prefs = await SharedPreferences.getInstance();
    final odoKmKey = _odometerPref(teamId, memberIndex, 'km');
    final odoLatKey = _odometerPref(teamId, memberIndex, 'lat');
    final odoLngKey = _odometerPref(teamId, memberIndex, 'lng');
    final odoAtKey = _odometerPref(teamId, memberIndex, 'at');
    var distanceKm = prefs.getDouble(odoKmKey) ?? 0;
    final previousLat = prefs.getDouble(odoLatKey);
    final previousLng = prefs.getDouble(odoLngKey);
    final previousAt = DateTime.tryParse(prefs.getString(odoAtKey) ?? '');
    if (previousLat != null && previousLng != null && previousAt != null) {
      final gap = pointAt.difference(previousAt);
      // Не соединяем прямой линией длинные паузы между отдельными этапами.
      if (!gap.isNegative && gap <= const Duration(minutes: 3)) {
        distanceKm += const Distance(roundResult: false).as(
          LengthUnit.Kilometer,
          LatLng(previousLat, previousLng),
          LatLng(lat, lng),
        );
      }
    }
    await prefs.setDouble(odoKmKey, distanceKm);
    await prefs.setDouble(odoLatKey, lat);
    await prefs.setDouble(odoLngKey, lng);
    await prefs.setString(odoAtKey, pointAt.toIso8601String());
    if (_odometerTeamId == teamId && _odometerMemberIndex == memberIndex) {
      riderDistanceKm = distanceKm;
    }
    if (uploadTrackEnabled)
      pendingQueue.add({
      'team_id': teamId,
      'cp_id': 0,
      'kind': 5, // GPS-точка
      'time_label': liveClockLabel,
      'comment': '',
      'lat': lat,
      'lng': lng,
      'imei': imei,
      'member_index': memberIndex,
      // Время самого GPS-фикса отдельно от времени постановки точки в очередь.
      'fix_at': pointAt.toIso8601String(),
      'accuracy_m': accuracyM,
      'speed_mps': speedMps,
      // Максимум за сутки на момент точки — штаб видит его из базы.
      'max_speed_kmh': memberMaxSpeed(teamId, memberIndex) > 0
          ? double.parse(
              memberMaxSpeed(teamId, memberIndex).toStringAsFixed(1))
          : null,
      'heading_deg': headingDeg,
      'altitude_m': altitudeM,
      'created_at': stampIso,
    });
    // Локально сразу показываем трек, чтобы не ждать облака
    final point = LatLng(lat, lng);
    clearedTrackDisplay.remove(teamId);
    trackLogs.putIfAbsent(teamId, () => TrackLog())
        .add(lat, lng, at: pointAt);
    memberTrackLogs.putIfAbsent(teamId, () => {})
        .putIfAbsent(memberIndex, () => TrackLog())
        .add(lat, lng, at: pointAt);
    lastMemberFix.putIfAbsent(teamId, () => {})[memberIndex] = point;
    lastMemberFixAt.putIfAbsent(teamId, () => {})[memberIndex] = pointAt;
    lastFixAt[teamId] = pointAt;
    await _saveQueue();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) await syncPending();
    return true;
  }

  Future<void> sendRiderComment({
    required String teamId,
    required int memberIndex,
    required String comment,
    RiderMessageKind kind = RiderMessageKind.info,
    bool fromStaff = false,
  }) async {
    final text = comment.trim();
    if (text.isEmpty) return;
    final team = teams.where((t) => t.id == teamId).toList();
    if (team.isEmpty) return;
    final point = lastMemberFix[teamId]?[memberIndex];
    final lat = point?.latitude ??
        (riderTeamId == teamId && riderMemberIndex == memberIndex ? riderLastLat : null);
    final lng = point?.longitude ??
        (riderTeamId == teamId && riderMemberIndex == memberIndex ? riderLastLng : null);
    // В базу уходит пометка: '[штаб] …' — чтобы старые сборки не приняли
    // ответ штаба за гонщика; тип сообщения — '[[kind]] …'.
    final tagged = kind == RiderMessageKind.info
        ? text
        : '[[${kind.code}]] $text';
    final payload = fromStaff ? '[штаб] $tagged' : tagged;
    pendingQueue.add({
      'team_id': teamId,
      'cp_id': 0,
      'kind': 6, // комментарий гонщика штабу
      'time_label': liveClockLabel,
      'comment': payload,
      'lat': lat,
      'lng': lng,
      'imei': riderTeamId == teamId ? riderImei : null,
      'member_index': memberIndex,
      'created_at': stampIso,
    });
    riderMessages.add(RiderMessage(
      id: 'l${DateTime.now().microsecondsSinceEpoch}',
      teamId: teamId,
      text: text,
      fromStaff: fromStaff,
      sentAt: DateTime.now().toUtc(),
      kind: kind,
      memberIndex: memberIndex,
    ));
    logEntries.insert(
        0,
        fromStaff
            ? '$logStamp — ШТАБ → ${team.first.title}: $text'
            : '$logStamp — ${team.first.title}: комментарий — $text');
    _trimLog();
    await _saveQueue();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) await syncPending();
  }

  List<StaffNotice> noticesForTeam(String teamId) => staffNotices
      .where((notice) => notice.teamId == teamId)
      .toList(growable: false);

  List<StaffNotice> get staffNoticeHistory {
    final unique = <String, StaffNotice>{};
    for (final notice in staffNotices) {
      unique.putIfAbsent(notice.id, () => notice);
    }
    return unique.values.toList(growable: false);
  }

  bool noticeAcknowledged(String messageId, String teamId) =>
      noticeAckTeams[messageId]?.contains(teamId) ?? false;

  int noticeAckCount(String messageId) => noticeAckTeams[messageId]?.length ?? 0;

  int noticeTargetCount(String messageId) => staffNotices
      .where((notice) => notice.id == messageId)
      .map((notice) => notice.teamId)
      .toSet()
      .length;

  /// Кто уже подтвердил срочное сообщение, а кто ещё нет.
  ({List<String> accepted, List<String> pending}) noticeReaders(
      String messageId) {
    final all = staffNotices
        .where((n) => n.id == messageId)
        .map((n) => n.teamId)
        .toSet()
        .toList();
    final acked = noticeAckTeams[messageId] ?? <String>{};
    final accepted = all.where(acked.contains).toList();
    final pending = all.where((t) => !acked.contains(t)).toList();
    return (accepted: accepted, pending: pending);
  }

  /// Кнопка «Принял»: срочное, не отозванное, ещё не подтверждённое.
  bool canAckNotice(String messageId, String teamId) {
    final list = staffNotices
        .where((n) => n.id == messageId && n.teamId == teamId)
        .toList();
    if (list.isEmpty) return false;
    if (!list.first.urgent || list.first.recalled) return false;
    return !noticeAcknowledged(messageId, teamId);
  }

  /// Команды, подтвердившие сообщение (для штаба — кто зелёный).
  List<Team> noticeAckedTeams(String messageId) {
    final acked = noticeAckTeams[messageId] ?? <String>{};
    final out = <Team>[];
    for (final t in teams) {
      if (acked.contains(t.id)) out.add(t);
    }
    return out;
  }

  /// Правка текста уже отправленного сообщения штаба.
  Future<String?> editStaffNotice(String messageId, String newText) async {
    final text = newText.trim();
    if (text.isEmpty) return 'пустой текст сообщения';
    final list = staffNotices.where((n) => n.id == messageId).toList();
    if (list.isEmpty) return 'сообщение не найдено';
    final body = text.length > 500 ? text.substring(0, 500) : text;
    final urgent = list.first.urgent;
    for (var i = 0; i < staffNotices.length; i++) {
      if (staffNotices[i].id != messageId) continue;
      final old = staffNotices[i];
      staffNotices[i] = StaffNotice(
        id: old.id,
        teamId: old.teamId,
        text: body,
        timeLabel: old.timeLabel,
        urgent: old.urgent,
        edited: true,
        recalled: old.recalled,
      );
    }
    for (final teamId in list.map((n) => n.teamId).toSet()) {
      pendingQueue.add({
        'team_id': teamId,
        'cp_id': 0,
        'kind': 10,
        'time_label': list.first.timeLabel,
        'comment': jsonEncode({
          'toke_notice': true,
          'id': messageId,
          'urgent': urgent,
          'text': body,
          'edited': true,
        }),
        'created_at': stampIso,
      });
    }
    logEntries.insert(0, '$logStamp — сообщение штаба изменено: $body');
    _trimLog();
    await _saveLocal();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) await syncPending();
    return null;
  }

  /// Отзыв сообщения штаба: подтверждение больше не требуется.
  Future<void> recallStaffNotice(String messageId) async {
    final list = staffNotices.where((n) => n.id == messageId).toList();
    if (list.isEmpty) return;
    recalledNotices.add(messageId);
    for (var i = 0; i < staffNotices.length; i++) {
      if (staffNotices[i].id != messageId) continue;
      final old = staffNotices[i];
      staffNotices[i] = StaffNotice(
        id: old.id,
        teamId: old.teamId,
        text: old.text,
        timeLabel: old.timeLabel,
        urgent: old.urgent,
        edited: old.edited,
        recalled: true,
      );
    }
    for (final teamId in list.map((n) => n.teamId).toSet()) {
      pendingQueue.add({
        'team_id': teamId,
        'cp_id': 0,
        'kind': 10,
        'time_label': list.first.timeLabel,
        'comment': jsonEncode({
          'toke_notice': true,
          'id': messageId,
          'urgent': list.first.urgent,
          'text': list.first.text,
          'recalled': true,
        }),
        'created_at': stampIso,
      });
    }
    logEntries.insert(0, '$logStamp — сообщение штаба отменено');
    _trimLog();
    await _saveLocal();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) await syncPending();
  }

  /// Один поток чата команды: сообщения штаба и гонщика вместе,
  /// свежие сверху (как в мессенджерах — список, а не «сколько-то»).
  List<RiderMessage> chatForTeam(String teamId) {
    final out = <RiderMessage>[];
    for (final n in staffNotices.where((n) => n.teamId == teamId)) {
      out.add(RiderMessage(
        id: n.id,
        teamId: teamId,
        text: n.text,
        fromStaff: true,
        sentAt: _parseStamp(n.timeLabel) ?? DateTime.now().toUtc(),
        needsAck: n.urgent &&
            !n.recalled &&
            !noticeAcknowledged(n.id, teamId),
        acked: noticeAcknowledged(n.id, teamId),
        recalled: n.recalled,
      ));
    }
    out.addAll(riderMessages.where((m) => m.teamId == teamId));
    out.sort((a, b) => b.sentAt.compareTo(a.sentAt));
    return out;
  }

  int chatCountForTeam(String teamId) => chatForTeam(teamId).length;

  /// Только сообщения самой команды (для счётчика в списке команд).
  int riderMessageCountFor(String teamId) => riderMessages
      .where((m) => m.teamId == teamId && !m.fromStaff)
      .length;

  /// Сообщение из базы — в общий чат. Своя отправка уже лежит локально:
  /// дубль отсекаем по тексту и близкому времени.
  void _absorbRemoteRiderMessage(JudgeEvent ev) {
    final raw = ev.comment;
    final fromStaff = raw.startsWith('[штаб] ');
    final body = fromStaff ? raw.substring('[штаб] '.length) : raw;
    final (kind, text) = parseRiderMessage(body);
    if (text.isEmpty) return;
    final at =
        DateTime.tryParse(ev.createdAt)?.toUtc() ?? DateTime.now().toUtc();
    final dup = riderMessages.any((m) =>
        m.teamId == ev.teamId &&
        m.text == text &&
        m.fromStaff == fromStaff &&
        m.sentAt.difference(at).abs() < const Duration(minutes: 10));
    if (dup) return;
    riderMessages.add(RiderMessage(
      id: 'r${ev.id ?? riderMessages.length}_${ev.teamId}',
      teamId: ev.teamId,
      text: text,
      fromStaff: fromStaff,
      sentAt: at,
      kind: kind,
    ));
  }

  Future<String?> sendStaffNotice(String message, {required bool urgent}) async {
    if (role != AppRole.staff || teams.isEmpty) return null;
    final text = message.trim();
    if (text.isEmpty) return null;
    final body = text.length > 500 ? text.substring(0, 500) : text;
    final now = DateTime.now().toUtc();
    final messageId = now.microsecondsSinceEpoch.toString();
    final label = liveClockLabel;
    final payload = jsonEncode({
      'toke_notice': true,
      'id': messageId,
      'urgent': urgent,
      'text': body,
    });
    for (final team in teams) {
      staffNotices.insert(0, StaffNotice(
        id: messageId,
        teamId: team.id,
        text: body,
        timeLabel: label,
        urgent: urgent,
      ));
      pendingQueue.add({
        'team_id': team.id,
        'cp_id': 0,
        'kind': 10,
        'time_label': label,
        'comment': payload,
        'created_at': _moscowIsoFor(now),
      });
    }
    if (staffNotices.length > 500) {
      staffNotices.removeRange(500, staffNotices.length);
    }
    logEntries.insert(0,
        '$label — ШТАБ → ВСЕМ ГОНЩИКАМ: ${urgent ? 'СРОЧНО: ' : ''}$body');
    _trimLog();
    await _saveLocal();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) await syncPending();
    return messageId;
  }

  Future<bool> acknowledgeStaffNotice({
    required String messageId,
    required String teamId,
  }) async {
    if (role == AppRole.judge) return false;
    if (!staffNotices.any((notice) => notice.id == messageId &&
            notice.teamId == teamId && notice.urgent) ||
        noticeAcknowledged(messageId, teamId) ||
        recalledNotices.contains(messageId)) return false;
    noticeAckTeams.putIfAbsent(messageId, () => <String>{}).add(teamId);
    pendingQueue.add({
      'team_id': teamId,
      'cp_id': 0,
      'kind': 11,
      'time_label': liveClockLabel,
      'comment': jsonEncode({'toke_notice_ack': true, 'id': messageId}),
      'created_at': stampIso,
    });
    await _saveLocal();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) await syncPending();
    return true;
  }

  Future<void> sendSos({
    required String teamId,
    required double lat,
    required double lng,
  }) async {
    final found = teams.where((e) => e.id == teamId).toList();
    if (found.isEmpty) return;
    final t = found.first;
    final msg = "🆘 SOS! ${t.title}";
    logEntries.insert(0,
        "$liveClockLabel — $msg (${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)})");
    _trimLog();
    t.status = "🆘 SOS!";
    sosAt[teamId] = liveClockLabel;
    sosPos[teamId] = [lat, lng];
    pendingQueue.add({
      'team_id': teamId,
      'cp_id': 0,
      'kind': 3,
      'time_label': liveClockLabel,
      'comment': msg,
      'lat': lat,
      'lng': lng,
      'created_at': stampIso,
    });
    await _saveLocal();
    notifyListeners();
    if (AppConfig.isOnlineEnabled) await syncPending();
  }

  /// Снять сигнал SOS (маленькая кнопка, чтобы не нажать случайно).
  Future<void> clearSos(String teamId) async {
    final t = teams.where((e) => e.id == teamId).toList();
    if (t.isEmpty) return;
    t.first.status = t.first.withdrawalCpId == null ? "На дистанции" : "Сход";
    sosAt.remove(teamId);
    sosPos.remove(teamId);
    logEntries.insert(0, "$liveClockLabel — ${t.first.title}: SOS СНЯТ");
    _trimLog();
    pendingQueue.add({
      'team_id': teamId,
      'cp_id': 0,
      'kind': 4,
      'time_label': liveClockLabel,
      'comment': 'SOS снят',
      'lat': null,
      'lng': null,
      'created_at': stampIso,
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

  /// Категория зачёта приводится к трём кодам: fem / mix / male.
  /// Принимаем и русские слова, если их впишут в поле вручную.
  static String _normCat(dynamic raw) {
    final c = (raw ?? '').toString().toLowerCase();
    if (RegExp(r'жен|fem|wom').hasMatch(c)) return 'fem';
    if (RegExp(r'муж|male|men').hasMatch(c)) return 'male';
    return 'mix';
  }

  /// Сколько команд в категории (для протокола и подписей).
  int countInCat(String cat) => cat == 'all'
      ? teams.length
      : teams.where((t) => t.cat == cat).length;

  Future<void> addTeam({
    required String name,
    String members = "",
    int startNumber = 0,
    String cat = 'mix',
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
      cat: _normCat(cat),
      colorValue: color,
      progress: 0,
      status: "На дистанции",
    ));
    logEntries.insert(0, "$logStamp — добавлена команда ${teams.last.title}");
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
    String? cat,
  }) async {
    final t = teams.firstWhere((e) => e.id == id);
    if (name != null && name.trim().isNotEmpty) t.name = name.trim();
    if (members != null) t.members = members;
    if (startNumber != null) t.startNumber = startNumber;
    if (cat != null) t.cat = _normCat(cat);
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

  // ───────────────────── общий список участников ─────────────────────

  Person? personById(String id) {
    for (final p in people) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Внести человека в общий список. Одинаковое имя (без учёта регистра)
  /// второй раз не создаёт дубль — возвращает уже существующего.
  Future<Person> addPerson(String name) async {
    final trimmed = name.trim();
    final lower = trimmed.toLowerCase();
    for (final p in people) {
      if (p.name.trim().toLowerCase() == lower) return p;
    }
    final person = Person(
      id: 'p${DateTime.now().microsecondsSinceEpoch}',
      name: trimmed,
    );
    people.add(person);
    await _savePeople();
    notifyListeners();
    return person;
  }

  Future<void> _savePeople() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          'toke_people_v2', jsonEncode(people.map((p) => p.toJson()).toList()));
    } catch (_) {}
  }

  /// Состав команды галочками: человек всегда в одной команде.
  Future<({int added})> setTeamMembers(String teamId, Set<String> ids) async {
    final list = teams.where((t) => t.id == teamId).toList();
    if (list.isEmpty) return (added: 0);
    final team = list.first;
    final before = Set<String>.from(team.memberIds);
    for (final other in teams) {
      if (other.id != teamId) other.memberIds.removeWhere(ids.contains);
    }
    team.memberIds.removeWhere((id) => !ids.contains(id));
    for (final id in ids) {
      if (!team.memberIds.contains(id)) team.memberIds.add(id);
    }
    final added = ids.where((id) => !before.contains(id)).length;
    await _saveLocal();
    notifyListeners();
    return (added: added);
  }

  /// Перевод человека в другую команду; код человека не меняется.
  Future<void> assignPersonToTeam(String personId, String teamId) async {
    for (final t in teams) {
      t.memberIds.remove(personId);
    }
    final list = teams.where((t) => t.id == teamId).toList();
    if (list.isNotEmpty && !list.first.memberIds.contains(personId)) {
      list.first.memberIds.add(personId);
    }
    await _saveLocal();
    notifyListeners();
  }

  String? teamOfPerson(String personId) {
    for (final t in teams) {
      if (t.memberIds.contains(personId)) return t.id;
    }
    return null;
  }

  /// Удалить можно только свободного (нигде не привязанного) человека.
  Future<bool> deletePerson(String personId) async {
    for (final t in teams) {
      if (t.memberIds.contains(personId)) return false;
    }
    if (!people.any((p) => p.id == personId)) return false;
    people.removeWhere((p) => p.id == personId);
    await _savePeople();
    notifyListeners();
    return true;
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


  // ─────────────── сетевые запросы с повтором (обрывы связи) ───────────────
  // На мобильной сети соединение часто рвётся (errno 103 / ECONNABORTED),
  // поэтому каждый запрос повторяем до 3 раз с нарастающей паузой.

  Future<http.Response?> _sendWithRetry(
    Future<http.Response> Function() run, {
    int attempts = 3,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    Object? lastErr;
    for (var i = 1; i <= attempts; i++) {
      try {
        final res = await run().timeout(timeout);
        _syncSkewFromHeader(res.headers['date']);
        if (res.statusCode < 500) {
          if (!netOk) {
            netOk = true;
            netRestoredAt = DateTime.now();
          }
          return res; // 4xx повторять бессмысленно
        }
        lastErr = 'HTTP ${res.statusCode}';
      } catch (e) {
        lastErr = e;
      }
      if (i < attempts) {
        await Future.delayed(Duration(milliseconds: 400 * i));
      }
    }
    networkError = lastErr.toString();
    netOk = false;
    return null;
  }

  Future<http.Response?> _get(String url, {Duration? timeout}) =>
      _sendWithRetry(
        () => http.get(Uri.parse(url), headers: _supabaseHeaders()),
        timeout: timeout ?? const Duration(seconds: 20),
      );

  Future<http.Response?> _post(String url, Map<String, dynamic> body) =>
      _sendWithRetry(() => http.post(
            Uri.parse(url),
            headers: _supabaseHeaders(json: true),
            body: jsonEncode(body),
          ));

  // ═══════════ отклик на отметку ═══════════

  /// Успешная отметка: системный щелчок и вибро. Без пакетов — только
  /// platform-каналы, в тестах возвращается null и ничего не ломает.
  Future<void> _markFeedback() async {
    if (!markFeedbackEnabled) return;
    try {
      // await обязателен: без него ошибка «нет Binding» в чистых dart-тестах
      // уходит в unhandled Future и роняет тест.
      await SystemSound.play(SystemSoundType.click);
      await HapticFeedback.mediumImpact();
    } catch (_) {}
  }

  Future<void> setMarkFeedback(bool v) async {
    markFeedbackEnabled = v;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('toke_mark_feedback', v);
    } catch (_) {}
  }

  Future<void> setUploadTrack(bool v) async {
    uploadTrackEnabled = v;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('toke_upload_track', v);
    } catch (_) {}
  }

  // ═══════════ авто-бэкап ведомости ═══════════

  /// После каждой успешной отметки (не чаще раза в минуту) копия ведомости
  /// уходит в Supabase отдельным событием kind=13. Таймеров нет — чтобы
  /// не висеть в тестах; throttle по времени.
  void _maybeAutoBackup() {
    if (!backupEnabled) return;
    if (!AppConfig.isOnlineEnabled || !canUseNetwork) return;
    final now = DateTime.now();
    if (_lastBackupAttempt != null &&
        now.difference(_lastBackupAttempt!) < const Duration(seconds: 60)) {
      return;
    }
    _lastBackupAttempt = now;
    // намеренно без await: ошибки ловятся внутри backupVisitsNow
    backupVisitsNow();
  }

  Future<void> setBackupEnabled(bool v) async {
    backupEnabled = v;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('toke_backup_visits', v);
    } catch (_) {}
  }

  String _visitsBackupJson() => jsonEncode({
        'saved_at': stampIso,
        'steward': stewardName,
        'teams': [
          for (final t in teams)
            {
              'id': t.id,
              'status': t.status,
              'progress': t.progress,
              'withdrawal_cp': t.withdrawalCpId,
              'withdrawal_time': t.withdrawalTime,
              'visits': [for (final v in t.visits) v.toJson()],
            },
        ],
      });

  /// Записать копию ведомости в базу. null = успех, иначе текст отказа.
  Future<String?> backupVisitsNow() async {
    if (!AppConfig.isOnlineEnabled || !canUseNetwork) {
      return 'нет связи с базой — бэкап не сделан';
    }
    try {
      final del = await _sendWithRetry(() => http.delete(
            Uri.parse('$_eventsUrl?team_id=eq.__backup__&kind=eq.13'),
            headers: _supabaseHeaders(),
          ));
      if (del == null || del.statusCode >= 300) {
        return 'бэкап не записался (старую копию не стёрло)';
      }
      final res = await _post(_eventsUrl, {
        'team_id': '__backup__',
        'kind': 13,
        'time_label': 'автобэкап ведомости',
        'comment': _visitsBackupJson(),
        'created_at': stampIso,
      });
      if (res == null || res.statusCode < 200 || res.statusCode >= 300) {
        return 'бэкап не записался${res == null ? '' : ' (HTTP ${res.statusCode})'}';
      }
      lastBackupAt = DateTime.now();
      notifyListeners();
      return null;
    } catch (e) {
      return 'бэкап не записался: $e';
    }
  }

  /// Вернуть ведомость из последней копии в базе. null = успех.
  Future<String?> restoreVisitsBackup() async {
    if (!AppConfig.isOnlineEnabled || !canUseNetwork) {
      return 'нет связи с базой';
    }
    try {
      final res = await _get('$_eventsUrl'
          '?team_id=eq.__backup__&kind=eq.13&order=created_at.desc&limit=1');
      if (res == null || res.statusCode < 200 || res.statusCode >= 300) {
        return 'бэкап не прочитался';
      }
      final List rows = jsonDecode(res.body);
      if (rows.isEmpty) return 'бэкапа в базе ещё нет';
      final comment = (rows.first['comment'] ?? '').toString();
      final data = jsonDecode(comment) as Map<String, dynamic>;
      final list =
          (data['teams'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      var n = 0;
      for (final row in list) {
        final id = row['id']?.toString();
        Team? found;
        for (final x in teams) {
          if (x.id == id) found = x;
        }
        final t = found;
        if (t == null) continue;
        t.visits.clear();
        final vs =
            (row['visits'] as List?)?.cast<Map<String, dynamic>>() ?? [];
        for (final v in vs) {
          t.visits.add(Visit.fromJson(v));
          n++;
        }
        t.withdrawalCpId = (row['withdrawal_cp'] as num?)?.toInt();
        t.withdrawalTime = row['withdrawal_time']?.toString();
        if (row['status'] != null) t.status = row['status'].toString();
        if (row['progress'] != null) {
          t.progress = (row['progress'] as num).toDouble();
        }
      }
      await _saveLocal();
      notifyListeners();
      if (n == 0) return 'в бэкапе нет отметок';
      return null;
    } catch (e) {
      return 'восстановление не удалось: $e';
    }
  }

  /// Стирание GPS-трека команды из базы. Без ответа сервера локальные
  /// данные не трогаем — иначе «после отвязки линия осталась».
  Future<String?> eraseTeamTrack(String teamId) async {
    if (!canUseNetwork || !AppConfig.isOnlineEnabled) {
      return 'нет связи — трек не стёрт';
    }
    try {
      final res = await _sendWithRetry(() => http.delete(
            Uri.parse('$_eventsUrl?team_id=eq.$teamId&kind=eq.5'),
            headers: _supabaseHeaders(),
          ));
      if (res == null) return networkError ?? 'нет ответа от сервера';
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return 'HTTP ${res.statusCode}: стирание трека отклонено';
      }
    } catch (e) {
      return '$e';
    }
    trackLogs.remove(teamId);
    memberTrackLogs.remove(teamId);
    clearedTrackDisplay.add(teamId);
    logEntries.insert(0, '$logStamp — трек команды $teamId стёрт');
    _trimLog();
    notifyListeners();
    return null;
  }

  /// Скрывает накопленную линию только в оперативной памяти. Данные events
  /// в Supabase не изменяются; новые GPS-точки снова появятся на карте.
  /// «Начать новый трек»: линия обнуляется и старые точки больше не
  /// подгружаются — ни сейчас, ни после перезапуска (отсечка живёт в prefs).
  /// В Supabase данные НЕ удаляются: их можно забрать экспортом GPX за день.
  Future<void> newTrack({Iterable<String>? teamIds}) async {
    final ids = (teamIds ?? teams.map((t) => t.id)).toList();
    if (ids.isEmpty) return;
    final now = DateTime.now();
    for (final id in ids) {
      trackVisibleFrom[id] = now;
      trackLogs[id]?.clear();
      memberTrackLogs[id]?.clear();
      clearedTrackDisplay.add(id);
      memberMaxSpeedKmh.remove(id);
    }
    riderMaxSpeedKmh = 0;
    await _persistTrackWindow();
    logEntries.insert(
        0, "$liveClockLabel — трек начат заново (${ids.length} ком.), старые точки скрыты");
    _trimLog();
    notifyListeners();
  }

  /// Совместимость: старое название кнопки «Очистить линии».
  Future<void> clearDisplayedTrack(String teamId) => newTrack(teamIds: [teamId]);

  /// Показать всю историю (снять ручную и ежедневную отсечку).
  Future<void> showFullTrackHistory({Iterable<String>? teamIds}) async {
    final ids = (teamIds ?? teams.map((t) => t.id)).toList();
    final epoch = DateTime.fromMillisecondsSinceEpoch(0);
    for (final id in ids) {
      trackVisibleFrom[id] = epoch;
      clearedTrackDisplay.remove(id);
    }
    dailyTrackReset = false;
    await _persistTrackWindow();
    logEntries.insert(0, "$liveClockLabel — показана вся история трека");
    _trimLog();
    notifyListeners();
  }

  /// Включить/выключить «каждый день новый трек».
  Future<void> setDailyTrackReset(bool value) async {
    dailyTrackReset = value;
    await _persistTrackWindow();
    notifyListeners();
  }

  /// С какого момента рисуем трек команды.
  DateTime trackCutoff(String teamId) => TrackWindow.cutoff(
        manual: trackVisibleFrom[teamId],
        daily: dailyTrackReset,
      );

  /// Видна ли точка трека (по времени GPS-фикса).
  bool isTrackPointVisible(String teamId, DateTime? at) =>
      TrackWindow.visible(trackCutoff(teamId), at);

  /// Максимальная скорость команды за сутки, км/ч (0 — данных нет).
  double teamMaxSpeedKmh(String teamId) {
    _ensureMaxSpeedDay();
    final perMember = memberMaxSpeedKmh[teamId];
    if (perMember == null || perMember.isEmpty) return 0;
    return perMember.values.reduce((a, b) => a > b ? a : b);
  }

  /// Максимальная скорость отдельного участника, км/ч.
  double memberMaxSpeed(String teamId, int memberIndex) {
    _ensureMaxSpeedDay();
    return memberMaxSpeedKmh[teamId]?[memberIndex] ?? 0;
  }

  /// Скорость «сейчас» по двум последним точкам трека, км/ч.
  /// null — точек мало, время неизвестно или получился «телепорт».
  double? fixSpeedKmh(TrackLog log, {DateTime? now}) {
    final fixes = log.fixes;
    if (fixes.length < 2) return null;
    final a = fixes[fixes.length - 2];
    final b = fixes.last;
    final aAt = a.at;
    final bAt = b.at;
    if (aAt == null || bAt == null) return null;
    final seconds = bAt.difference(aAt).inMilliseconds / 1000.0;
    if (seconds <= 0 || seconds > 180) return null;
    final meters = GpsFilter.metersBetween(a.lat, a.lng, b.lat, b.lng);
    final kmh = meters / seconds * 3.6;
    if (kmh > AppConfig.maxPlausibleSpeedKmh) return null;
    return kmh;
  }

  /// Строки выноски на карте по каждому участнику команды: фамилия,
  /// скорость сейчас, максимум за сутки и когда была последняя точка.
  List<MapFixInfo> teamMemberFixes(Team team, {DateTime? now}) {
    final clock = now ?? DateTime.now();
    final logs = memberTrackLogs[team.id] ?? const <int, TrackLog>{};
    final infos = <MapFixInfo>[];
    for (final entry in logs.entries) {
      final log = entry.value;
      if (log.fixes.isEmpty) continue;
      final at = log.fixes.last.at;
      final last = log.fixes.last;
      infos.add(MapFixInfo(
        who: team.memberSurname(people, entry.key),
        memberIndex: entry.key,
        speedKmh: fixSpeedKmh(log, now: clock),
        maxSpeedKmh: memberMaxSpeed(team.id, entry.key),
        at: at,
        minutesAgo: at == null ? null : clock.difference(at).inMinutes,
        position: LatLng(last.lat, last.lng),
      ));
    }
    infos.sort((a, b) => a.who.compareTo(b.who));
    return infos;
  }

  /// Данные выноски по одному участнику (null — у него нет точек трека).
  MapFixInfo? memberFixInfo(Team team, int memberIndex, {DateTime? now}) {
    for (final info in teamMemberFixes(team, now: now)) {
      if (info.memberIndex == memberIndex) return info;
    }
    return null;
  }

  /// Участники команды, у которых есть своя точка и свой телефон.
  /// Карта рисует по ним отдельные метки с фамилией.
  List<MapFixInfo> teamMemberMarkers(Team team, {DateTime? now}) {
    final infos = teamMemberFixes(team, now: now)
        .where((info) => info.position != null)
        .toList();
    // Один телефон в команде — отдельная метка не нужна: она ляжет ровно
    // на значок команды и будет только мешать.
    if (infos.length < 2) return const <MapFixInfo>[];
    return infos;
  }

  /// Скорость команды «сейчас» — по самому свежему телефону в составе.
  /// Если треков участников нет, считается по общей линии команды.
  double? teamSpeedNow(Team team) {
    final infos = teamMemberFixes(team);
    double? best;
    int? bestAge;
    for (final info in infos) {
      final speed = info.speedKmh;
      if (speed == null) continue;
      final age = info.minutesAgo;
      if (best == null || (age != null && (bestAge == null || age < bestAge))) {
        best = speed;
        bestAge = age;
      }
    }
    if (best != null) return best;
    final own = trackLogs[team.id];
    if (own == null) return null;
    return fixSpeedKmh(own);
  }

  Future<void> _persistTrackWindow() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('toke_track_daily_reset', dailyTrackReset);
    await prefs.setString(
        'toke_track_visible_from',
        jsonEncode(trackVisibleFrom
            .map((k, v) => MapEntry(k, v.toIso8601String()))));
  }

  /// Максимум скорости — за текущие сутки; в полночь начинается заново.
  void _ensureMaxSpeedDay() {
    final day = TrackWindow.dayKey(DateTime.now());
    if (_maxSpeedDay == day) return;
    _maxSpeedDay = day;
    memberMaxSpeedKmh.clear();
    riderMaxSpeedKmh = 0;
  }

  /// Учесть скорость принятой точки в максимуме.
  Future<void> _noteSpeed(
      String teamId, int memberIndex, double? speedMps) async {
    if (speedMps == null || !speedMps.isFinite || speedMps <= 0) return;
    _ensureMaxSpeedDay();
    final perMember = memberMaxSpeedKmh.putIfAbsent(teamId, () => {});
    final before = perMember[memberIndex] ?? 0;
    final after = TrackWindow.maxSpeedKmh(before, speedMps,
        limitKmh: AppConfig.maxPlausibleSpeedKmh);
    if (after <= before) return;
    perMember[memberIndex] = after;
    if (_odometerTeamId == teamId && _odometerMemberIndex == memberIndex) {
      riderMaxSpeedKmh = after;
    }
    await _persistMaxSpeed();
  }

  /// Максимум, пришедший из базы (только в памяти — он там уже посчитан).
  void _noteMaxSpeedFromCloud(String teamId, int memberIndex, double? kmh) {
    if (kmh == null || !kmh.isFinite || kmh <= 0) return;
    if (kmh > AppConfig.maxPlausibleSpeedKmh) return;
    _ensureMaxSpeedDay();
    final perMember = memberMaxSpeedKmh.putIfAbsent(teamId, () => {});
    if (kmh > (perMember[memberIndex] ?? 0)) perMember[memberIndex] = kmh;
  }

  Future<void> _persistMaxSpeed() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'toke_max_speed_v1',
        jsonEncode({
          'day': _maxSpeedDay,
          'data': memberMaxSpeedKmh.map((team, perMember) => MapEntry(
              team, perMember.map((k, v) => MapEntry('$k', v)))),
        }));
  }

  String _xmlEscape(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  /// Запрашивает только GPS-точки команды за выбранный московский день и
  /// строит GPX с отдельным сегментом для каждого member_index.
  Future<DailyTrackExport> exportDailyTrackGpx(Team team, DateTime day,
      {int? onlyMember}) async {
    if (!AppConfig.isOnlineEnabled) {
      throw StateError('Экспорт дневного трека требует подключения к Supabase.');
    }
    final startUtc = DateTime.utc(day.year, day.month, day.day).subtract(const Duration(hours: 3));
    final endUtc = startUtc.add(const Duration(days: 1));
    final start = startUtc.toIso8601String();
    final end = endUtc.toIso8601String();
    final rows = <dynamic>[];
    const pageSize = 1000;
    var offset = 0;
    while (true) {
      final uri = Uri.parse(_eventsUrl).replace(queryParameters: {
        'select':
            'id,team_id,lat,lng,member_index,fix_at,created_at,speed_mps,accuracy_m',
        'team_id': 'eq.${team.id}',
        'kind': 'eq.5',
        'fix_at': 'gte.$start',
        'and': '(fix_at.lt.$end)',
        'order': 'fix_at.asc,id.asc',
        'limit': '$pageSize',
        'offset': '$offset',
      });
      // Выгрузка за день листает по 1000 точек: одной странице на слабой
      // связи 20 с мало, поэтому здесь даём минуту (и всё равно 3 попытки).
      final response = await _get(uri.toString(),
          timeout: const Duration(seconds: 60));
      if (response == null) {
        throw StateError(networkError ?? 'Нет ответа от Supabase');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError('Supabase HTTP ${response.statusCode}: ${response.body}');
      }
      final List page = jsonDecode(response.body) as List;
      rows.addAll(page);
      if (page.length < pageSize) break;
      offset += page.length;
    }
    final grouped = <int, List<Map<String, dynamic>>>{};
    for (final item in rows) {
      final row = Map<String, dynamic>.from(item as Map);
      final lat = (row['lat'] as num?)?.toDouble();
      final lng = (row['lng'] as num?)?.toDouble();
      if (lat == null || lng == null) continue;
      final member = (row['member_index'] as num?)?.toInt() ?? 0;
      grouped.putIfAbsent(member, () => []).add(row);
    }
    if (onlyMember != null) {
      grouped.removeWhere((member, _) => member != onlyMember);
    }
    final distances = <int, double>{};
    double dayMaxKmh = 0;
    int compareRows(Map<String, dynamic> a, Map<String, dynamic> b) {
      final at = DateTime.tryParse((a['fix_at'] ?? a['created_at'] ?? '').toString());
      final bt = DateTime.tryParse((b['fix_at'] ?? b['created_at'] ?? '').toString());
      if (at == null || bt == null) return 0;
      final byTime = at.compareTo(bt);
      if (byTime != 0) return byTime;
      return ((a['id'] as num?)?.toInt() ?? 0)
          .compareTo((b['id'] as num?)?.toInt() ?? 0);
    }
    for (final entry in grouped.entries) {
      final points = entry.value..sort(compareRows);
      // Фильтр выбросов («звёзд»): та же логика, что при записи трека, —
      // без неё в GPX уезжают километровые лучи от кривых фиксов.
      final guard = GpsTrackGuard();
      final kept = <Map<String, dynamic>>[];
      for (final row in points) {
        final rLat = (row['lat'] as num).toDouble();
        final rLng = (row['lng'] as num).toDouble();
        final rAt = DateTime.tryParse(
            (row['fix_at'] ?? row['created_at'] ?? '').toString());
        if (rAt == null) {
          kept.add(row);
          continue;
        }
        if (guard.accept(entry.key.toString(),
            lat: rLat,
            lng: rLng,
            at: rAt,
            accuracyM: (row['accuracy_m'] as num?)?.toDouble())) {
          kept.add(row);
        }
      }
      points
        ..clear()
        ..addAll(kept);
      double km = 0;
      for (var i = 1; i < points.length; i++) {
        final a = points[i - 1], b = points[i];
        km += const Distance(roundResult: false).as(
          LengthUnit.Kilometer,
          LatLng((a['lat'] as num).toDouble(), (a['lng'] as num).toDouble()),
          LatLng((b['lat'] as num).toDouble(), (b['lng'] as num).toDouble()),
        );
      }
      distances[entry.key] = km;
    }
    final totalKm = distances.values.fold<double>(0, (sum, value) => sum + value);
    final dayLabel = '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
    final out = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<gpx version="1.1" creator="TOKE" xmlns="http://www.topografix.com/GPX/1/1">')
      ..writeln('<metadata><name>${_xmlEscape(team.title)} · $dayLabel</name><desc>Фактическое расстояние по GPS-точкам: ${totalKm.toStringAsFixed(3)} км</desc></metadata>');
    var pointCount = 0;
    for (final entry in grouped.entries.toList()..sort((a, b) => a.key.compareTo(b.key))) {
      final member = entry.key;
      final points = entry.value;
      pointCount += points.length;
      final names = team.memberNames(people);
      final memberName =
          member >= 0 && member < names.length ? names[member] : 'Участник ${member + 1}';
      final km = distances[member] ?? 0;
      double memberMaxKmh = 0;
      for (final row in points) {
        final s = (row['speed_mps'] as num?)?.toDouble();
        if (s == null || !s.isFinite || s <= 0) continue;
        final kmh = s * 3.6;
        if (kmh <= AppConfig.maxPlausibleSpeedKmh && kmh > memberMaxKmh) {
          memberMaxKmh = kmh;
        }
      }
      if (memberMaxKmh > dayMaxKmh) dayMaxKmh = memberMaxKmh;
      out.writeln('<trk><name>${_xmlEscape(memberName)}</name>'
          '<desc>Фактическое расстояние по GPS-точкам: ${km.toStringAsFixed(3)} км; '
          'максимальная скорость: ${memberMaxKmh.toStringAsFixed(1)} км/ч</desc><trkseg>');
      for (final row in points) {
        final lat = (row['lat'] as num).toDouble();
        final lng = (row['lng'] as num).toDouble();
        final rawTime = (row['fix_at'] ?? row['created_at'] ?? '').toString();
        final time = DateTime.tryParse(rawTime)?.toUtc().toIso8601String();
        out.write('<trkpt lat="${lat.toStringAsFixed(7)}" lon="${lng.toStringAsFixed(7)}">');
        if (time != null) out.write('<time>$time</time>');
        final spd = (row['speed_mps'] as num?)?.toDouble();
        if (spd != null && spd.isFinite && spd >= 0 && spd * 3.6 <= AppConfig.maxPlausibleSpeedKmh) {
          out.write('<speed>${spd.toStringAsFixed(2)}</speed>');
        }
        out.writeln('</trkpt>');
      }
      out.writeln('</trkseg></trk>');
    }
    out.writeln('</gpx>');
    return DailyTrackExport(
      gpx: out.toString(),
      kilometers: totalKm,
      pointCount: pointCount,
      memberKilometers: distances,
      maxSpeedKmh: dayMaxKmh,
    );
  }

  /// GPX из точек, которые уже записаны на ЭТОМ телефоне — без базы.
  ///
  /// Зачем: раньше «Экспорт GPX» у гонщика ходил в Supabase, и без связи
  /// (а на площадке её часто нет) человек получал «Bad state: TimeoutException
  /// after 0:00:20» и оставался без файла. Телефон при этом хранит свой трек
  /// целиком — из него и собираем GPX. Точки идут кусками `<trkseg>` по тем же
  /// правилам, что и линия на карте: пауза дольше 3 минут и «телепорт»
  /// разрывают отрезок, а не тянут прямую через лес.
  DailyTrackExport exportLocalTrackGpx(Team team) {
    final grouped = <int, List<TrackFix>>{};
    final memberLogs = memberTrackLogs[team.id] ?? const <int, TrackLog>{};
    for (final entry in memberLogs.entries) {
      if (entry.value.fixes.isNotEmpty) {
        grouped[entry.key] = List<TrackFix>.of(entry.value.fixes);
      }
    }
    if (grouped.isEmpty) {
      final own = trackLogs[team.id];
      if (own != null && own.fixes.isNotEmpty) {
        grouped[0] = List<TrackFix>.of(own.fixes);
      }
    }

    final names = team.memberNames(people);
    final memberKm = <int, double>{};
    var pointCount = 0;
    var maxKmh = 0.0;
    final total = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<gpx version="1.1" creator="TOKE" '
          'xmlns="http://www.topografix.com/GPX/1/1">');

    for (final entry in grouped.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key))) {
      final member = entry.key;
      final fixes = entry.value..sort((a, b) {
          final aAt = a.at;
          final bAt = b.at;
          if (aAt == null || bAt == null) return 0;
          return aAt.compareTo(bAt);
        });
      final memberName = member >= 0 && member < names.length
          ? names[member]
          : 'Участник ${member + 1}';
      var km = 0.0;
      var memberMax = 0.0;
      final segments = <List<TrackFix>>[];
      var current = <TrackFix>[fixes.first];
      for (var i = 1; i < fixes.length; i++) {
        final a = fixes[i - 1];
        final b = fixes[i];
        final aAt = a.at;
        final bAt = b.at;
        var split = false;
        if (aAt != null && bAt != null) {
          final gap = bAt.difference(aAt);
          if (gap.isNegative || gap > const Duration(minutes: 3)) {
            split = true;
          } else {
            final meters =
                GpsFilter.metersBetween(a.lat, a.lng, b.lat, b.lng);
            final seconds = gap.inMilliseconds / 1000.0;
            if (seconds <= 0) {
              split = true;
            } else {
              final speed = meters / seconds;
              if (speed > kMaxTrackSpeedMps && meters >= 150) {
                split = true;
              } else if (seconds >= 2 && meters / seconds <= kMaxTrackSpeedMps) {
                km += meters / 1000.0;
                final kmh = speed * 3.6;
                if (kmh <= AppConfig.maxPlausibleSpeedKmh && kmh > memberMax) {
                  memberMax = kmh;
                }
              }
            }
          }
        }
        if (split) {
          segments.add(current);
          current = <TrackFix>[b];
        } else {
          current.add(b);
        }
      }
      segments.add(current);

      total.writeln('<trk><name>${_xmlEscape(memberName)}</name>'
          '<desc>Трек с телефона: ${km.toStringAsFixed(3)} км</desc>');
      for (final segment in segments) {
        if (segment.isEmpty) continue;
        total.writeln('<trkseg>');
        for (final fix in segment) {
          pointCount++;
          total.write('<trkpt lat="${fix.lat.toStringAsFixed(7)}" '
              'lon="${fix.lng.toStringAsFixed(7)}">');
          final at = fix.at;
          if (at != null) {
            total.write('<time>${at.toUtc().toIso8601String()}</time>');
          }
          total.writeln('</trkpt>');
        }
        total.writeln('</trkseg>');
      }
      total.writeln('</trk>');
      memberKm[member] = km;
      if (memberMax > maxKmh) maxKmh = memberMax;
    }
    total.writeln('</gpx>');

    return DailyTrackExport(
      gpx: total.toString(),
      kilometers: memberKm.values.fold<double>(0, (a, b) => a + b),
      pointCount: pointCount,
      memberKilometers: memberKm,
      maxSpeedKmh: maxKmh,
    );
  }

  /// Последняя сетевая ошибка (для вкладки «Связь»)
  String? networkError;

  String get _eventsUrl => '${AppConfig.supabaseUrl}/rest/v1/events';
  String get _teamsUrl => '${AppConfig.supabaseUrl}/rest/v1/teams';
  String get _cpsUrl => '${AppConfig.supabaseUrl}/rest/v1/checkpoints';

  Future<void> syncPending() async {
    if (!AppConfig.isOnlineEnabled || !canUseNetwork ||
        pendingQueue.isEmpty || syncing) return;
    syncing = true;
    notifyListeners();
    String? lastErr;
    // СНИМОК очереди: пока идёт await, судья может добавить новую отметку.
    // Раньше цикл шёл прямо по pendingQueue и падал с
    // «Concurrent modification during iteration». Теперь итерируем по копии,
    // а из очереди убираем только реально отправленные записи.
    final snapshot = List<Map<String, dynamic>>.from(pendingQueue);
    final batch = snapshot.take(60).toList();
    final sent = <Map<String, dynamic>>{};
    try {
      for (final item in batch) {
        final res = await _post(_eventsUrl, item);
        if (res == null) {
          lastErr = networkError ?? 'Нет ответа от сервера';
        } else if (res.statusCode < 200 || res.statusCode >= 300) {
          lastErr = 'HTTP ${res.statusCode}: ${res.body}';
        } else {
          sent.add(item);
          sentCount++;
        }
      }
    } catch (e) {
      // Ошибка одной отправки не должна оставлять очередь навсегда в состоянии «Отправка».
      lastErr = e.toString();
      networkError = lastErr;
    }
    // Удаляем только подтверждённые записи; остальные останутся в очереди.
    for (final item in sent) {
      pendingQueue.remove(item);
    }
    await _saveQueue();
    syncing = false;
    if (pendingQueue.isEmpty) {
      lastSyncStatus = 'Отправлено ✅ ($sentCount)';
    } else if (lastErr == null) {
      lastSyncStatus = 'Отправлено ${sent.length}; осталось ${pendingQueue.length}';
    } else {
      lastSyncStatus = 'Не ушло ${pendingQueue.length}: $lastErr';
      logEntries.insert(0, "$clockLabel — связь: $lastSyncStatus");
      _trimLog();
    }
    notifyListeners();
  }

  /// Забираем из облака: треки, отметки других судей, состав команд, КП.
  bool _pulling = false;

  Future<void> pullFromCloud() async {
    if (!AppConfig.isOnlineEnabled || !canUseNetwork) return;
    if (_pulling) return; // не накладываем опросы друг на друга
    _pulling = true;
    try {
      // 1) GPS-треки — ТОЛЬКО новые точки (id больше курсора).
      //    Иначе каждые 15 секунд качались бы все 2000 точек заново (~150 КБ).
      final resTracks = await _get('$_eventsUrl'
          '?select=id,team_id,lat,lng,member_index,fix_at,created_at,'
          'accuracy_m,speed_mps,max_speed_kmh&kind=eq.5'
          '&id=gt.$_tracksCursor&order=id.asc&limit=500');
      if (resTracks != null &&
          resTracks.statusCode >= 200 &&
          resTracks.statusCode < 300) {
        final List data = jsonDecode(resTracks.body);
        for (final row in data.cast<Map<String, dynamic>>()) {
          final id = (row['id'] as num?)?.toInt() ?? 0;
          final tid = row['team_id'] as String?;
          final lat = (row['lat'] as num?)?.toDouble();
          final lng = (row['lng'] as num?)?.toDouble();
          final member = (row['member_index'] as num?)?.toInt() ?? 0;
          if (id > _tracksCursor) _tracksCursor = id;
          // время GPS-фикса — по нему считаем «свежесть» метки и отсечку
          final at = DateTime.tryParse((row['fix_at'] ?? row['created_at'] ?? '').toString());
          if (tid != null) {
            if (at != null) {
              final known = lastFixAt[tid];
              if (known == null || at.isAfter(known)) lastFixAt[tid] = at;
              lastMemberFixAt.putIfAbsent(tid, () => {})[member] = at;
            }
          }
          if (tid != null && lat != null && lng != null) {
            // Кривую точку (точность хуже порога) на карту штаба не рисуем.
            _noteMaxSpeedFromCloud(
                tid, member, (row['max_speed_kmh'] as num?)?.toDouble());
            final acc = (row['accuracy_m'] as num?)?.toDouble();
            if (acc != null && acc > kGpsFilter.maxAccuracyM) continue;
            // Точки до начала трека (кнопка «Новый трек» или новые сутки)
            // не рисуем и не подгружаем — иначе старые «звёзды» возвращались
            // после каждого перезапуска приложения.
            if (!isTrackPointVisible(tid, at)) continue;
            // Порядок и дубли проверяет журнал: облачные точки приходят
            // пакетами по номеру события, и старая точка, дописанная в конец
            // списка, раньше заставляла линию «прыгать назад».
            final log = trackLogs.putIfAbsent(tid, () => TrackLog());
            if (!log.add(lat, lng, at: at)) continue;
            memberTrackLogs.putIfAbsent(tid, () => {})
                .putIfAbsent(member, () => TrackLog())
                .add(lat, lng, at: at);
            lastMemberFix.putIfAbsent(tid, () => {})[member] =
                LatLng(lat, lng);
          }
        }
      }

      // Первый запуск новой версии: запоминаем границу старых событий,
      // чтобы не проигрывать звуковую тревогу по архивным SOS при старте приложения.
      if (_sosAlertBaselineId == null) {
        final baselineResponse = await _get('$_eventsUrl?select=id&order=id.desc&limit=1');
        if (baselineResponse != null &&
            baselineResponse.statusCode >= 200 &&
            baselineResponse.statusCode < 300) {
          final baselineRows = (jsonDecode(baselineResponse.body) as List)
              .cast<Map<String, dynamic>>();
          _sosAlertBaselineId = baselineRows.isEmpty
              ? 0
              : (baselineRows.first['id'] as num?)?.toInt() ?? 0;
        }
      }

      // 2) Отметки судей и SOS
      final resEvents = await _get('$_eventsUrl'
          '?select=id,team_id,cp_id,kind,time_label,comment,lat,lng,judge_name,created_at'
          '&kind=in.(0,1,2,3,4,6,7,8,9,10,11)&id=gt.$_eventsCursor&order=id.asc&limit=100');
      if (resEvents != null &&
          resEvents.statusCode >= 200 &&
          resEvents.statusCode < 300) {
        final List data = jsonDecode(resEvents.body);
        final events = data
            .cast<Map<String, dynamic>>()
            .map(JudgeEvent.fromRow)
            .toList();
        // накапливаем, а не затираем: журнал приёма не должен «мигать»
        final known = incomingEvents.map((e) => e.id).toSet();
        incomingEvents = [
          ...events.where((e) => !known.contains(e.id)),
          ...incomingEvents,
        ].take(200).toList();
        lastIncomingAt = DateTime.now();
        receivedCount += events.length;
        try {
          _applyRemote(events);
          // Курсор двигаем только после успешного применения: иначе пачка
          // с «снятием SOS» потеряется навсегда при сбое в середине.
          for (final e in events) {
            final id = e.id ?? 0;
            if (id > _eventsCursor) _eventsCursor = id;
          }
          final maxId = events
              .map((e) => e.id ?? 0)
              .fold<int>(0, (a, b) => a > b ? a : b);
          if (maxId > _lastEventId) _lastEventId = maxId;
        } catch (e) {
          // одна кривая запись не должна ломать весь приём
          logEntries.insert(0, "$liveClockLabel — пропущена запись из базы: $e");
          _trimLog();
        }
      }

      // 2б) Самовосстановление SOS: последнее событие kind 3/4 в базе —
      // истина для статуса. Курсор не персистится и пачки могут теряться,
      // поэтому сверяемся сразу после приёма, до троттлинга справочников;
      // непереданная очередь (pendingQueue) опережает базу и не трогается.
      try {
        final resSos = await _get('$_eventsUrl'
            '?select=team_id,kind,id&kind=in.(3,4)&order=id.desc&limit=200');
        if (resSos != null &&
            resSos.statusCode >= 200 &&
            resSos.statusCode < 300) {
          final List data = jsonDecode(resSos.body);
          if (_reconcileSos(data.cast<Map<String, dynamic>>())) {
            await _saveLocal();
          }
        }
      } catch (_) {
        // сверка не критична — не роняем опрос
      }

      // 3) Дальше справочники — не чаще раза в 10 минут (экономия запросов)
      final now = DateTime.now();
      if (_dirsFetchedAt != null &&
          now.difference(_dirsFetchedAt!).inMinutes < 10) {
        _pulling = false; // важно: иначе опрос заблокируется навсегда
        notifyListeners();
        return;
      }
      _dirsFetchedAt = now;

      // 3а) Состав команд
      final resTeams = await _get('$_teamsUrl?select=*');
      if (resTeams != null &&
          resTeams.statusCode >= 200 &&
          resTeams.statusCode < 300) {
        final List data = jsonDecode(resTeams.body);
        remoteTeamsCount = data.length;
        for (final row in data.cast<Map<String, dynamic>>()) {
          final id = row['id'].toString();
          final localTeam = teams.where((t) => t.id == id).toList();
          if (localTeam.isNotEmpty) {
            // Категория обновляется из справочника после ручной отправки в облако.
            if (row['cat'] != null) localTeam.first.cat = _normCat(row['cat']);
            continue;
          }
          teams.add(Team(
            id: id,
            name: (row['name'] ?? id).toString(),
            members: (row['members'] ?? '').toString(),
            startNumber: (row['start_number'] as num?)?.toInt() ?? 0,
            cat: _normCat(row['cat']),
            colorValue:
                (row['color'] as num?)?.toInt() ?? TokeData.teamColors[0],
            progress: 0,
            status: teamStartTimes.containsKey(id)
                ? "На дистанции"
                : raceStartAt == null
                    ? "На дистанции"
                    : "Ожидает старта",
          ));
        }
      }

      // 4) Справочник КП (если его правили на другом телефоне)
      final resCps = await _get('$_cpsUrl?select=*');
      if (resCps != null &&
          resCps.statusCode >= 200 &&
          resCps.statusCode < 300) {
        final List data = jsonDecode(resCps.body);
        remoteCpsCount = data.length;
        if (data.isNotEmpty && canEdit) {
          // справочник КП перезаписываем только у штаба —
          // у судьи и гонщика остаётся локальная копия с его прогрессом
          final local = {for (final c in checkpoints) c.id: c};
          final fresh = data
              .cast<Map<String, dynamic>>()
              .map(_cpFromRow)
              .toList()
            ..sort((a, b) => a.km.compareTo(b.km));
          // сохраняем локальные пометки «есть судья», если их не прислали
          for (final c in fresh) {
            final l = local[c.id];
            if (l != null && c.serviced == false && l.serviced) c.serviced = true;
          }
          checkpoints = fresh;
        }
      }

      // События схода и старта могли прийти до загрузки справочника команд.
      _restorePendingWithdrawals();
      _restoreTeamStartMarks();
      _pulling = false;
      await _saveLocal();
      await _checkStartWindow();
      notifyListeners();
    } catch (e) {
      _pulling = false;
      final msg = e.toString();
      lastSyncStatus = msg.contains('SocketException') ||
              msg.contains('ClientException') ||
              msg.contains('TimeoutException')
          ? 'Нет связи с базой. Записи сохранены и уйдут сами.'
          : 'Приём: $msg';
      notifyListeners();
    }
  }

  Set<String> _appliedKeys = {};

  /// Тестовый вход: применить пачку событий «как будто пришла с сервера».
  void applyRemoteForTest(List<JudgeEvent> events) => _applyRemote(events);

  /// Курсор событий после запуска всегда 0 — история проигрывается с нуля.
  int get eventsCursorForTest => _eventsCursor;

  /// Тестовый вход: сверка SOS-статусов с последними событиями из базы.
  bool healSosForTest(List<Map<String, dynamic>> rows) => _reconcileSos(rows);

  /// Self-heal SOS: привести статусы к последнему событию kind 3/4 в базе.
  /// `rows` — строки `events` (team_id, kind, id), отсортированные по
  /// убыванию id: первое вхождение команды и есть её последнее событие.
  /// Команды с непереданным SOS в очереди не трогаются — локальное
  /// действие новее базы. Возвращает true, если статусы изменились.
  bool _reconcileSos(List<Map<String, dynamic>> rows) {
    final latest = <String, int>{};
    for (final row in rows) {
      final tid = (row['team_id'] ?? '').toString();
      if (tid.isEmpty || latest.containsKey(tid)) continue;
      latest[tid] = (row['kind'] as num?)?.toInt() ?? -1;
    }
    if (latest.isEmpty) return false;
    final pendingSos = <String>{};
    for (final q in pendingQueue) {
      final k = (q['kind'] as num?)?.toInt() ?? -1;
      if (k == 3 || k == 4) pendingSos.add((q['team_id'] ?? '').toString());
    }
    var changed = false;
    for (final t in teams) {
      final kind = latest[t.id];
      if (kind == null || pendingSos.contains(t.id)) continue;
      final hasSos = t.status.contains('SOS');
      if (kind == 4 && hasSos) {
        t.status = t.withdrawalCpId == null ? 'На дистанции' : 'Сход';
        logEntries.insert(0,
            '$liveClockLabel — ${t.title}: SOS снят (сверка с базой)');
        _trimLog();
        changed = true;
      } else if (kind == 3 && !hasSos && !t.status.startsWith('Финиш')) {
        t.status = '🆘 SOS!';
        logEntries.insert(0,
            '$liveClockLabel — ${t.title}: SOS по данным базы (сверка)');
        _trimLog();
        changed = true;
      }
    }
    return changed;
  }

  void _applyRemote(List<JudgeEvent> events) {
    // Сначала узнаём подтверждения из текущей пачки, чтобы не подавать
    // повторный звук для уже прочитанного срочного сообщения при холодном старте.
    for (final ackEvent in events.where((event) => event.kind == 11)) {
      try {
        final payload = jsonDecode(ackEvent.comment);
        if (payload is Map && payload['toke_notice_ack'] == true) {
          final messageId = (payload['id'] ?? '').toString();
          if (messageId.isNotEmpty) {
            noticeAckTeams.putIfAbsent(messageId, () => <String>{}).add(ackEvent.teamId);
          }
        }
      } catch (_) {}
    }
    for (final ev in events) {
      final key = '${ev.teamId}|${ev.cpId}|${ev.kind}|${ev.timeLabel}|${ev.comment}';
      if (_appliedKeys.contains(key)) continue;
      try {
      Team? team;
      for (final t in teams) {
        if (t.id == ev.teamId) team = t;
      }
      if (ev.kind == 8) {
        final rawStart = ev.comment.startsWith('RACE_START:')
            ? ev.comment.substring('RACE_START:'.length)
            : ev.createdAt;
        final parsedStart = DateTime.tryParse(rawStart)?.toUtc();
        if (parsedStart != null &&
            (raceStartAt == null || parsedStart.isBefore(raceStartAt!))) {
          final firstAnnouncement = raceStartAt == null;
          raceStartAt = parsedStart;
          if (firstAnnouncement) {
            for (final entry in teams) {
              if (!entry.status.contains('SOS') &&
                  !entry.status.startsWith('Финиш') &&
                  entry.withdrawalCpId == null &&
                  !teamHasStarted(entry.id)) {
                entry.status = 'Ожидает старта';
                final startIndex = checkpoints.indexWhere((c) => c.id == ev.cpId);
                if (startIndex >= 0) entry.progress = startIndex.toDouble();
              }
            }
            logEntries.insert(0,
                '${_moscowLabelFor(parsedStart)} — ОБЩИЙ СТАРТ гонки. Окно выхода — 30 минут.');
            _trimLog();
          }
        }
        continue;
      }
      if (ev.kind == 9) {
        final startTime = DateTime.tryParse(ev.createdAt)?.toUtc() ??
            DateTime.now().toUtc();
        teamStartTimes.putIfAbsent(ev.teamId, () => startTime);
        if (team != null) {
          final startCp = startCheckpoint;
          if (startCp != null) {
            Visit? startVisit;
            for (final item in team.visits) {
              if (item.cpId == startCp.id) startVisit = item;
            }
            startVisit ??= Visit(cpId: startCp.id);
            if (!team.visits.contains(startVisit)) team.visits.add(startVisit);
            startVisit.departure ??= ev.timeLabel;
            final startIndex = checkpoints.indexWhere((c) => c.id == startCp.id);
            if (startIndex > team.progress) team.progress = startIndex.toDouble();
          }
          if (team.withdrawalCpId == null && !team.status.contains('SOS') &&
              !team.status.startsWith('Финиш')) team.status = 'На дистанции';
          logEntries.insert(0,
              '${ev.timeLabel} — ${team.title}: СТАРТ с КП ${startCheckpoint?.name ?? ev.cpId}');
          _trimLog();
        }
        continue;
      }
      if (ev.kind == 10) {
        try {
          final payload = jsonDecode(ev.comment);
          if (payload is Map && payload['toke_notice'] == true) {
            final notice = StaffNotice(
              id: (payload['id'] ?? '').toString(),
              teamId: ev.teamId,
              text: (payload['text'] ?? '').toString(),
              timeLabel: ev.timeLabel,
              urgent: payload['urgent'] == true,
            );
            final existingIdx = staffNotices.indexWhere((item) =>
                item.id == notice.id && item.teamId == notice.teamId);
            final isUpdate =
                payload['edited'] == true || payload['recalled'] == true;
            if (notice.id.isNotEmpty && existingIdx >= 0 && isUpdate) {
              final oldNotice = staffNotices[existingIdx];
              staffNotices[existingIdx] = StaffNotice(
                id: oldNotice.id,
                teamId: oldNotice.teamId,
                text: (payload['text'] ?? oldNotice.text).toString(),
                timeLabel: oldNotice.timeLabel,
                urgent: oldNotice.urgent,
                edited: payload['edited'] == true || oldNotice.edited,
                recalled: payload['recalled'] == true || oldNotice.recalled,
              );
            } else if (notice.id.isNotEmpty && existingIdx < 0) {
              staffNotices.insert(0, notice);
              if (staffNotices.length > 500) {
                staffNotices.removeRange(500, staffNotices.length);
              }
              if (notice.urgent && role == AppRole.rider && myTeamId == ev.teamId &&
                  !noticeAcknowledged(notice.id, ev.teamId)) {
                SystemSound.play(SystemSoundType.alert);
                HapticFeedback.vibrate();
              }
            }
          }
        } catch (_) {}
        continue;
      }
      if (ev.kind == 11) {
        try {
          final payload = jsonDecode(ev.comment);
          if (payload is Map && payload['toke_notice_ack'] == true) {
            final messageId = (payload['id'] ?? '').toString();
            if (messageId.isNotEmpty) {
              noticeAckTeams.putIfAbsent(messageId, () => <String>{}).add(ev.teamId);
            }
          }
        } catch (_) {}
        continue;
      }
      if (ev.kind == 12) {
        final liftedAt =
            DateTime.tryParse(ev.createdAt)?.toUtc() ?? DateTime.now().toUtc();
        final prevLift = _withdrawalLiftedAt[ev.teamId];
        if (prevLift == null || liftedAt.isAfter(prevLift)) {
          _withdrawalLiftedAt[ev.teamId] = liftedAt;
        }
        if (team != null &&
            team.withdrawalCpId != null &&
            !team.status.startsWith('Финиш')) {
          team.withdrawalCpId = null;
          team.withdrawalTime = null;
          if (!team.status.contains('SOS')) team.status = 'На дистанции';
          logEntries.insert(0,
              '${ev.timeLabel} — ${team.title}: сход снят (с другого устройства)');
          _trimLog();
        }
        continue;
      }
      if (ev.kind == 14 && ev.comment.startsWith('TOKE_RACE_DATE:')) {
        final raw = ev.comment.substring('TOKE_RACE_DATE:'.length).trim();
        if (raw.isEmpty) {
          raceStartDate = null;
        } else {
          final d = DateTime.tryParse(raw);
          if (d != null) raceStartDate = DateTime(d.year, d.month, d.day);
        }
        _saveLocal();
        notifyListeners();
        continue;
      }
      if (ev.kind == 7) {
        final lifted = _withdrawalLiftedAt[ev.teamId];
        final created = DateTime.tryParse(ev.createdAt)?.toUtc();
        if (lifted != null && created != null && !created.isAfter(lifted)) {
          continue; // сход уже снят позже этой записи — не возвращаем
        }
        _pendingWithdrawals[ev.teamId] = ev;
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
            v.arrival = ev.timeLabel;
            if (ev.judgeName.isNotEmpty) v.arrivalJudge = ev.judgeName;
            // Приход из базы закрывает прошлый визит: уход, записанный
            // раньше этого прихода, — остаток старого захода на КП.
            final oldDep =
                v.departure == null ? null : _parseStamp(v.departure!);
            final newArr = _parseStamp(ev.timeLabel);
            if (oldDep != null && newArr != null && oldDep.isBefore(newArr)) {
              v.departure = null;
            }
          } else {
            v.departure = ev.timeLabel;
            if (ev.judgeName.isNotEmpty) v.departureJudge = ev.judgeName;
          }
          if (idx > team.progress) team.progress = idx.toDouble();
          if (ev.kind == 0 && team.withdrawalCpId != null) {
            final savedIndex = checkpoints.indexWhere((c) => c.id == team!.withdrawalCpId);
            if (idx > savedIndex) team.withdrawalCpId = ev.cpId;
          }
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
          final sosAlertKey = ev.id?.toString() ??
              '${ev.teamId}|${ev.timeLabel}|${ev.lat}|${ev.lng}';
          if ((role == AppRole.judge || role == AppRole.staff) &&
              _sosAlertBaselineId != null &&
              (ev.id ?? 0) > _sosAlertBaselineId! &&
              _soundedSosKeys.add(sosAlertKey)) {
            SystemSound.play(SystemSoundType.alert);
            HapticFeedback.vibrate();
            if (_soundedSosKeys.length > 300) {
              _soundedSosKeys.remove(_soundedSosKeys.first);
            }
          }
          team.status = "🆘 SOS!";
          sosAt[team.id] = ev.timeLabel;
          if (ev.lat != null && ev.lng != null) {
            sosPos[team.id] = [ev.lat!, ev.lng!];
          }
          logEntries.insert(0,
              "${ev.timeLabel} — 🆘 SOS! ${team.title}${ev.lat != null ? ' (${ev.lat!.toStringAsFixed(4)}, ${ev.lng!.toStringAsFixed(4)})' : ''}");
          _trimLog();
          // Координаты SOS остаются в sosPos и рисуются отдельной меткой.
          // Раньше они дописывались в линию трека — если SOS нажали из
          // другого места (или событие пришло из облака позже), линия уходила
          // в сторону и возвращалась: то самое закольцевание.
          break;
        case 4: // SOS СНЯТ
          sosAt.remove(team.id);
          sosPos.remove(team.id);
          if (team.status.contains('SOS')) {
            team.status = team.withdrawalCpId == null ? "На дистанции" : "Сход";
            logEntries.insert(0, "${ev.timeLabel} — ${team.title}: SOS СНЯТ (с другого устройства)");
            _trimLog();
          }
          break;
        case 6: // комментарий гонщика — в общий чат команды
          logEntries.insert(0,
              "${ev.timeLabel} — ${team.title}: комментарий гонщика — ${ev.comment}");
          _trimLog();
          _absorbRemoteRiderMessage(ev);
          break;
        case 7: // сход с сохранением последнего КП
          if (!team.status.startsWith('Финиш') &&
              checkpoints.any((c) => c.id == ev.cpId)) {
            team.withdrawalCpId = ev.cpId;
            team.withdrawalTime = ev.timeLabel;
            if (!team.status.contains('SOS')) team.status = 'Сход';
            final cp = checkpoints.firstWhere((c) => c.id == ev.cpId);
            logEntries.insert(0,
                "${ev.timeLabel} — ${team.title}: СХОД, последний КП ${cp.name} (${cp.km} км)");
            _trimLog();
          }
          break;
      }
      _appliedKeys.add(key);
      } catch (e) {
        // одна кривая запись не должна съедать остальную пачку
        logEntries.insert(
            0, "$liveClockLabel — пропущена запись ${ev.id ?? '?'}: $e");
        _trimLog();
      }
    }
  }

  /// Отправить справочник команд и КП в облако (кнопка в «Связь»).
  Future<void> pushDirectories({bool quiet = false}) async {
    if (!AppConfig.isOnlineEnabled || !canUseNetwork) return;
    syncing = true;
    notifyListeners();
    String? err;
    // снимок: состав команд может измениться во время отправки
    final teamSnap = List<Team>.from(teams);
    for (final t in teamSnap) {
      try {
        final res = await _sendWithRetry(() => http.post(
              Uri.parse('$_teamsUrl?on_conflict=id'),
              headers: {
                ..._supabaseHeaders(json: true),
                'Prefer': 'resolution=merge-duplicates'
              },
              body: jsonEncode(_teamToRow(t)),
            ));
        if (res == null) err = networkError;
        else if (res.statusCode >= 300) err = 'команды HTTP ${res.statusCode}';
      } catch (e) {
        err = 'команды: $e';
      }
    }
    final cpSnap = List<Checkpoint>.from(checkpoints);
    for (final c in cpSnap) {
      try {
        final res = await _sendWithRetry(() => http.post(
              Uri.parse('$_cpsUrl?on_conflict=id'),
              headers: {
                ..._supabaseHeaders(json: true),
                'Prefer': 'resolution=merge-duplicates'
              },
              body: jsonEncode(_cpToRow(c)),
            ));
        if (res == null) err = networkError;
        else if (res.statusCode >= 300) err = 'КП HTTP ${res.statusCode}';
      } catch (e) {
        err = 'КП: $e';
      }
    }
    syncing = false;
    lastSyncStatus = err == null
        ? 'Справочники загружены ✅ (${teamSnap.length} команд, ${cpSnap.length} КП)'
        : 'Ошибка: $err';
    if (!quiet) {
      logEntries.insert(0, "$logStamp — $lastSyncStatus");
      _trimLog();
    }
    notifyListeners();
  }

  // ───────────────────────────── симуляция ─────────────────────────────

  void toggleSimulation() {
    if (liveMode) {
      lastSyncStatus = 'Тест-режим выключен: идёт боевая гонка.';
      notifyListeners();
      return;
    }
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

  Future<void> setMode({required bool live}) async {
    liveMode = live;
    if (live) {
      _simTimer?.cancel();
      _simTimer = null;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('toke_mode_v3', live ? 'live' : 'demo');
    logEntries.insert(0,
        "$liveClockLabel — режим: ${live ? 'БОЕВОЙ (реальное время)' : 'демо (виртуальное время)'}");
    _trimLog();
    notifyListeners();
  }

  Future<void> setRole(AppRole r) async {
    role = r;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('toke_role_v1', r.name);
    logEntries.insert(0, "$liveClockLabel — роль устройства: ${r.label}");
    _trimLog();
    notifyListeners();
  }

  Future<void> setMyTeam(String? id) async {
    myTeamId = id;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (id == null) {
        await prefs.remove('toke_my_team');
      } else {
        await prefs.setString('toke_my_team', id);
      }
    } catch (_) {
      // Keep the in-memory choice usable even if local storage is temporarily unavailable.
    }
    notifyListeners();
  }

  /// Правка справочников — только штаб.
  bool get canEdit => role == AppRole.staff;

  /// Видит ли устройство служебные данные (скорости, переходы, журнал отметок).
  bool get seesStaffData => role == AppRole.staff;

  /// Своя команда (для роли «Гонщик»); null, если не выбрана.
  Team? get myTeam {
    final id = myTeamId;
    if (id == null) return null;
    final found = teams.where((t) => t.id == id).toList();
    return found.isEmpty ? null : found.first;
  }

  /// Сохранить настройки мероприятия. Возвращает название для журнала.
  Future<String> saveRaceProfile(RaceProfile profile) async {
    final normalized = profile.normalized();
    raceProfile = normalized;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('toke_race_profile', normalized.encode());
    logEntries.insert(
        0, '$liveClockLabel — настройка гонки: «${normalized.safeTitle}»');
    _trimLog();
    notifyListeners();
    return normalized.safeTitle;
  }

  /// Вход организатора по PIN. Верный PIN открывает «Штаб организатора»
  /// до перезапуска приложения.
  bool unlockOrganizer(String pin) {
    if (!raceProfile.checkPin(pin)) return false;
    organizerUnlocked = true;
    notifyListeners();
    return true;
  }

  void lockOrganizer() {
    organizerUnlocked = false;
    notifyListeners();
  }

  Future<void> setSteward(String name) async {
    stewardName = name.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('toke_steward', stewardName);
    notifyListeners();
  }

  void resetDemo() {
    if (liveMode) {
      lastSyncStatus = 'Сброс и симуляция доступны только в демо-режиме.';
      notifyListeners();
      return;
    }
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

  /// Трекер с фоновым сервисом: телефон можно убрать в карман,
  /// экран гаснет — точки всё равно пишутся и уходят в базу.
  StreamSubscription<Position>? _posSub;
  DateTime? _lastPointAt;

  Future<String?> startRiderTracking(
      {required String teamId, required String imei, int memberIndex = 0}) async {
    if (!kIsWeb) {
      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return "Нет разрешения на GPS — включите геолокацию для приложения";
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        return "Геолокация выключена в самом телефоне (шторка → «Геопозиция»)";
      }
    }

    riderTeamId = teamId;
    riderImei = imei;
    riderMemberIndex = memberIndex == 1 ? 1 : 0;
    await loadRiderOdometer(teamId: teamId, memberIndex: riderMemberIndex);
    riderTracking = true;
    riderPoints = 0;
    notifyListeners();
    await _saveRiderState();

    // первый фикс сразу — чтобы команда появилась на карте
    await _recordRiderPoint();

    // На Android используем foreground-сервис; браузер получает обычный
    // web geolocation stream и предназначен прежде всего для рабочего места штаба.
    final LocationSettings settings = kIsWeb
        ? const LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 15,
          )
        : AndroidSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 15,
            intervalDuration: Duration(seconds: AppConfig.riderFastIntervalSeconds),
            foregroundNotificationConfig: const ForegroundNotificationConfig(
              notificationTitle: "TOKE • трекер включён",
              notificationText: "Ваше положение передаётся в штаб. Не выключайте трекер.",
              notificationChannelName: "Трекер гонщика",
              enableWakeLock: true,
              enableWifiLock: true,
              setOngoing: true,
            ),
          );
    await _posSub?.cancel();
    _posSub = Geolocator.getPositionStream(locationSettings: settings)
        .listen((pos) async {
      final now = DateTime.now();
      final speedMps = pos.speed.isFinite && pos.speed > 0 ? pos.speed : 0.0;
      // Чем выше скорость, тем чаще запись: 60 → 30 → 15 → 8 секунд.
      final minIntervalSeconds = preciseTracking
          ? AppConfig.precisePointSeconds
          : speedMps < AppConfig.riderStopSpeedMps
              ? AppConfig.riderStopIntervalSeconds
              : speedMps < AppConfig.riderSlowSpeedMps
                  ? AppConfig.riderSlowIntervalSeconds
                  : speedMps < AppConfig.riderTierFastSpeedMps
                      ? AppConfig.riderMediumIntervalSeconds
                      : AppConfig.riderFastIntervalSeconds;
      riderSpeedKmh = speedMps * 3.6;
      if (_lastPointAt != null &&
          now.difference(_lastPointAt!).inSeconds < minIntervalSeconds - 2) {
        return; // на скорости точки чаще, на малой скорости бережём батарею
      }
      _lastPointAt = now;
      final accepted = await addTrackPoint(
        teamId: riderTeamId,
        imei: riderImei,
        lat: pos.latitude,
        lng: pos.longitude,
        memberIndex: riderMemberIndex,
        fixAt: pos.timestamp,
        accuracyM: pos.accuracy,
        speedMps: pos.speed,
        headingDeg: pos.heading,
        altitudeM: pos.altitude,
      );
      if (!accepted) return; // выброс GPS: метку и счётчик не двигаем
      riderLastLat = pos.latitude;
      riderLastLng = pos.longitude;
      riderPoints++;
      notifyListeners();
    }, onError: (e) {
      logEntries.insert(0, "$liveClockLabel — GPS: ошибка $e");
      _trimLog();
      notifyListeners();
    });

    // страховка: если поток молчит (телефон в кармане, экран спит) —
    // раз в 2 минуты спрашиваем позицию напрямую
    _riderTimer = Timer.periodic(const Duration(minutes: 2), (_) async {
      if (_lastPointAt != null &&
          DateTime.now().difference(_lastPointAt!).inMinutes < 2) {
        return;
      }
      await _recordRiderPoint();
    });
    return null;
  }

  /// Пауза: запись останавливается, но пометка «трекер был включён»
  /// сохраняется — после перезапуска приложения запись продолжится сама.
  /// Для случайного касания это безопасно: гонщик возвращается одним нажатием.
  Future<void> pauseRiderTracking() async {
    _riderTimer?.cancel();
    _riderTimer = null;
    await _posSub?.cancel();
    _posSub = null;
    riderTracking = false;
    riderPaused = true;
    riderWasOn = true;
    await _saveRiderStatePaused();
    notifyListeners();
  }

  /// Пауза сохраняется отдельным флагом: 'toke_rider_paused' = true.
  Future<void> _saveRiderStatePaused() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('toke_rider_on', true);
    await prefs.setBool('toke_rider_paused', true);
    await prefs.setString('toke_rider_team', riderTeamId);
    await prefs.setString('toke_rider_imei', riderImei);
    await prefs.setInt('toke_rider_member', riderMemberIndex);
  }

  /// Был ли трекер включён (в том числе поставлен на паузу).
  bool riderWasOn = false;

  /// Пауза на этом устройстве.
  bool riderPaused = false;

  Future<void> stopRiderTracking() async {
    riderPaused = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('toke_rider_paused', false);
    } catch (_) {}
    _riderTimer?.cancel();
    _riderTimer = null;
    await _posSub?.cancel();
    _posSub = null;
    riderTracking = false;
    await _saveRiderState();
    notifyListeners();
  }

  /// Запомнить, что трекер был включён — чтобы после перезапуска
  /// приложение само продолжило писать трек.
  Future<void> _saveRiderState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('toke_rider_on', riderTracking);
    if (riderTracking) await prefs.setBool('toke_rider_paused', false);
    if (riderTracking) {
      await prefs.setString('toke_rider_team', riderTeamId);
      await prefs.setString('toke_rider_imei', riderImei);
      await prefs.setInt('toke_rider_member', riderMemberIndex);
    }
  }

  /// Вызывается при запуске приложения: если трекер был включён — включаем снова.
  Future<String?> resumeRiderIfNeeded() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('toke_rider_on') != true) return null;
    // Пауза, поставленная гонщиком, при перезапуске не снимается:
    // возвращает запись только он сам.
    if (prefs.getBool('toke_rider_paused') == true) {
      riderWasOn = true;
      riderPaused = true;
      notifyListeners();
      return null;
    }
    final teamId = prefs.getString('toke_rider_team') ?? '';
    final imei = prefs.getString('toke_rider_imei') ?? '';
    final memberIndex = prefs.getInt('toke_rider_member') ?? 0;
    if (teamId.isEmpty) return null;
    final perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      return "Трекер был включён, но GPS-разрешение отозвано";
    }
    return startRiderTracking(teamId: teamId, imei: imei, memberIndex: memberIndex);
  }

  Future<void> _recordRiderPoint() async {
    try {
      final pos = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high,
          timeLimit: const Duration(seconds: 25));
      _lastPointAt = DateTime.now();
      final accepted = await addTrackPoint(
        teamId: riderTeamId,
        imei: riderImei,
        lat: pos.latitude,
        lng: pos.longitude,
        memberIndex: riderMemberIndex,
        fixAt: pos.timestamp,
        accuracyM: pos.accuracy,
        speedMps: pos.speed,
        headingDeg: pos.heading,
        altitudeM: pos.altitude,
      );
      if (!accepted) return; // выброс GPS
      riderLastLat = pos.latitude;
      riderLastLng = pos.longitude;
      riderPoints++;
      notifyListeners();
    } catch (e) {
      logEntries.insert(0, "$liveClockLabel — GPS: точка не получена ($e)");
      _trimLog();
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _simTimer?.cancel();
    _liveTimer?.cancel();
    _queueTimer?.cancel();
    _raceWindowTimer?.cancel();
    _riderTimer?.cancel();
    super.dispose();
  }
}

// ═══════════════ аналитика штаба: скорость, переходы, опоздания ═══════════════

/// Статистика по одному переходу между КП.
class LegStat {
  final int fromCpId;
  final int toCpId;
  final String fromName;
  final String toName;
  final double km;
  final double hours; // время в пути
  final double speed; // км/ч

  LegStat({
    required this.fromCpId,
    required this.toCpId,
    required this.fromName,
    required this.toName,
    required this.km,
    required this.hours,
    required this.speed,
  });
}

/// Сводка по команде для штаба.
class TeamStats {
  final String teamId;
  final String title;
  final int kmDone;
  final double totalKm;
  final double movingHours; // время в движении (между приходом и уходом)
  final double avgSpeed; // средняя скорость в движении
  final double bestLegSpeed; // лучший переход
  final String bestLegName;
  final double worstLegSpeed;
  final String worstLegName;
  final int cpDone;
  final String lastSeen; // время последней отметки / GPS
  final double lastSeenHoursAgo;
  final String status;
  final bool isStale; // нет данных слишком долго — подозрение
  /// Переходы выше контрольного порога — подсказка перепроверить отметку.
  /// Они всё равно включены в статистику скоростей.
  final List<String> suspiciousLegs;
  final double? etaHours; // прогноз до финиша, ч

  TeamStats({
    required this.teamId,
    required this.title,
    required this.kmDone,
    required this.totalKm,
    required this.movingHours,
    required this.avgSpeed,
    required this.bestLegSpeed,
    required this.bestLegName,
    required this.worstLegSpeed,
    required this.worstLegName,
    required this.cpDone,
    required this.lastSeen,
    required this.lastSeenHoursAgo,
    required this.status,
    required this.isStale,
    this.suspiciousLegs = const [],
    this.etaHours,
  });
}

extension RaceAnalytics on AppState {
  /// Километры между двумя КП по официальному маршруту.
  double legKm(int fromId, int toId) {
    final a = checkpoints.where((c) => c.id == fromId).toList();
    final b = checkpoints.where((c) => c.id == toId).toList();
    if (a.isEmpty || b.isEmpty) return 0;
    return (b.first.km - a.first.km).abs().toDouble();
  }

  /// Разбор "04.03 14:12" -> часы с начала гонки (10:00 03.03 = 0).
  double? _hoursFromLabel(String label) {
    final m = RegExp(r'(\d{2})\.(\d{2})\s+(\d{2}):(\d{2})').firstMatch(label);
    if (m == null) return null;
    final day = int.parse(m.group(1)!);
    final hh = int.parse(m.group(3)!);
    final mm = int.parse(m.group(4)!);
    return ((day - 3) * 24 + hh - 10 + mm / 60.0);
  }

  /// Все переходы команды с временем и скоростью.
  List<LegStat> legsOf(Team t) {
    final out = <LegStat>[];
    final done = t.visits.toList()
      ..sort((a, b) => (a.departure ?? a.arrival ?? '')
          .compareTo(b.departure ?? b.arrival ?? ''));
    for (var i = 0; i + 1 < done.length; i++) {
      final a = done[i];
      final b = done[i + 1];
      final depart = _hoursFromLabel(a.departure ?? a.arrival ?? '');
      final arrive = _hoursFromLabel(b.arrival ?? b.departure ?? '');
      if (depart == null || arrive == null) continue;
      final hours = arrive - depart;
      if (hours <= 0.01) continue;
      final km = legKm(a.cpId, b.cpId);
      if (km <= 0) continue;
      final ca = checkpoints.where((c) => c.id == a.cpId).toList();
      final cb = checkpoints.where((c) => c.id == b.cpId).toList();
      out.add(LegStat(
        fromCpId: a.cpId,
        toCpId: b.cpId,
        fromName: ca.isEmpty ? 'КП ${a.cpId}' : ca.first.name,
        toName: cb.isEmpty ? 'КП ${b.cpId}' : cb.first.name,
        km: km,
        hours: hours,
        speed: km / hours,
      ));
    }
    return out;
  }

  /// Сводка по одной команде.
  TeamStats statsFor(Team t) {
    final allLegs = legsOf(t);
    // Все переходы участвуют в статистике: высокий результат не отсекаем.
    // Отдельно оставляем мягкую подсказку штабу перепроверить отметку.
    final reviewThreshold = AppConfig.speedReviewThreshold.toDouble();
    final suspicious = allLegs.where((l) => l.speed > reviewThreshold).toList();
    final legs = allLegs;
    final moving = legs.fold<double>(0, (s, l) => s + l.hours);
    final kmOnLegs = legs.fold<double>(0, (s, l) => s + l.km);
    final avg = moving > 0 ? kmOnLegs / moving : 0.0;

    var best = 0.0, worst = 0.0;
    var bestName = '—', worstName = '—';
    for (final l in legs) {
      if (l.speed > best) {
        best = l.speed;
        bestName = '${l.fromName} → ${l.toName} (${l.km.toStringAsFixed(0)} км)';
      }
      if (worst == 0 || l.speed < worst) {
        worst = l.speed;
        worstName = '${l.fromName} → ${l.toName} (${l.km.toStringAsFixed(0)} км)';
      }
    }

    // последняя активность: отметка или GPS
    double? lastH;
    String lastLabel = '—';
    for (final v in t.visits) {
      for (final s in [v.arrival, v.departure]) {
        if (s == null) continue;
        final h = _hoursFromLabel(s);
        if (h != null && (lastH == null || h > lastH)) {
          lastH = h;
          lastLabel = s;
        }
      }
    }
    final track = trackLogs[t.id];
    if (track != null && track.isNotEmpty) {
      final nowH = _hoursFromLabel(liveClockLabel);
      if (nowH != null) {
        lastH = nowH;
        lastLabel = liveClockLabel;
      }
    }
    final nowHours = _hoursFromLabel(liveClockLabel) ?? 0;
    final ago = lastH == null ? 999.0 : (nowHours - lastH);

    final kmDone = kmFor(t);
    final total = checkpoints.isEmpty ? 300.0 : checkpoints.last.km.toDouble();
    final left = total - kmDone;
    final eta = avg > 3 && !isWithdrawn(t) && !t.status.startsWith('Финиш')
        ? left / avg
        : null;

    return TeamStats(
      teamId: t.id,
      title: t.title,
      kmDone: kmDone,
      totalKm: total,
      movingHours: moving,
      avgSpeed: avg,
      bestLegSpeed: best,
      bestLegName: bestName,
      worstLegSpeed: worst,
      worstLegName: worstName,
      cpDone: t.visits.where((v) => v.arrival != null).length,
      lastSeen: lastLabel,
      lastSeenHoursAgo: ago,
      status: statusLabel(t),
      isStale: ago > 3 && !t.status.startsWith("Финиш") && !isWithdrawn(t),
      suspiciousLegs: [
        for (final l in suspicious)
          '${l.fromName} → ${l.toName}: ${l.speed.toStringAsFixed(0)} км/ч',
      ],
      etaHours: eta,
    );
  }

  /// Кто самый быстрый на конкретном переходе (лучшее время).
  Map<int, String> bestLegOwners() {
    final res = <int, String>{};
    final bestTime = <int, double>{};
    for (final t in teams) {
      for (final l in legsOf(t)) {
        final cur = bestTime[l.toCpId];
        if (cur == null || l.hours < cur) {
          bestTime[l.toCpId] = l.hours;
          res[l.toCpId] = t.title;
        }
      }
    }
    return res;
  }

  /// Быстрейший проход КП (от прихода до ухода) — «лучшая отсечка».
  List<MapEntry<String, double>> fastestCpStops() {
    final rows = <MapEntry<String, double>>[];
    for (final t in teams) {
      for (final v in t.visits) {
        if (v.arrival == null || v.departure == null) continue;
        final a = _hoursFromLabel(v.arrival!);
        final d = _hoursFromLabel(v.departure!);
        if (a == null || d == null) continue;
        final h = d - a;
        if (h < 0) continue;
        final c = checkpoints.where((x) => x.id == v.cpId).toList();
        rows.add(MapEntry(
            '${c.isEmpty ? v.cpId : c.first.name} • ${t.title}',
            h * 60));
      }
    }
    rows.sort((a, b) => a.value.compareTo(b.value));
    return rows;
  }
}
