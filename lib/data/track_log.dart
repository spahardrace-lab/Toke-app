import 'package:latlong2/latlong.dart';

import '../state/gps_filter.dart';

/// Точка трека вместе со временем GPS-фикса.
///
/// Зачем время рядом с координатами: без него линия рисуется одной ломаной по
/// всем точкам, и получаются «лишние прямые». Телефон полчаса не давал GPS
/// (фон, карман, мороз), потом включился в другом месте — и приложение честно
/// соединяет эти две точки прямой. На карте это выглядит как команда,
/// пролетевшая через лес. По времени видно, что это пауза, а не движение.
class TrackFix {
  const TrackFix({required this.lat, required this.lng, this.at});

  final double lat;
  final double lng;

  /// Время фикса. `null` — время неизвестно (старые записи, ручные метки):
  /// такую точку рисуем, но линию по ней не рвём.
  final DateTime? at;
}

/// Накопитель точек одного трека: порядок, дубли и нарезка на куски.
///
/// Раньше это был просто `List<LatLng>`, и в него писали все подряд: свои
/// точки сразу, те же точки позже из облака пакетом по номеру события, плюс
/// координаты SOS. Отсюда два вида мусора на карте — «прыжок назад и снова
/// вперёд» и закольцевание к месту SOS.
///
/// Правила приёма:
///  * точка старше последней принятой (по времени фикса) не принимается —
///    трек не должен ходить назад;
///  * точный дубль последней точки не принимается;
///  * всё остальное принимается, а «разрывы» считаются при рисовании
///    ([segments]), а не при приёме: данные остаются полными для GPX.
class TrackLog {
  TrackLog({
    this.maxPoints = 4000,
    this.maxGap = const Duration(minutes: 3),
    this.maxSpeedMps = kMaxTrackSpeedMps,
    this.minJumpM = 150.0,
  });

  /// Сколько точек держим в памяти (старые вытесняются).
  final int maxPoints;

  /// Пауза, после которой линия рвётся: 3 минуты — тот же порог, по которому
  /// одометр не считает «прямую через паузу».
  final Duration maxGap;

  /// Скорость, выше которой отрезок считается «телепортом», м/с
  /// (45 м/с ≈ 162 км/ч — тот же порог, что в фильтре GPS-выбросов).
  /// Прежние 15 м/с рвали линию на нормальном ходе кайта 50+ км/ч.
  final double maxSpeedMps;

  /// Прыжок меньше этого метража не проверяем: у GPS шум ±30–50 м.
  final double minJumpM;

  final List<TrackFix> fixes = [];

  /// Те же точки без времени — карте нужны `LatLng`.
  final List<LatLng> points = [];

  int get length => fixes.length;
  bool get isEmpty => fixes.isEmpty;
  bool get isNotEmpty => fixes.isNotEmpty;

  TrackFix? get last => fixes.isEmpty ? null : fixes.last;

  /// Время последнего фикса (`null`, если точек нет или время неизвестно).
  DateTime? get lastAt => last?.at;

  /// Принять точку. `false` — точка отброшена (старая или дубль).
  bool add(double lat, double lng, {DateTime? at}) {
    final prev = last;
    if (prev != null) {
      final prevAt = prev.at;
      if (at != null && prevAt != null && at.isBefore(prevAt)) {
        // Точка из облака пришла позже, чем её соседка: если её нарисовать,
        // линия «прыгнет назад» и вернётся. Такие точки просто не берём —
        // в базе они остаются, для GPX берутся оттуда.
        return false;
      }
      if (prev.lat == lat && prev.lng == lng) return false;
    }
    fixes.add(TrackFix(lat: lat, lng: lng, at: at));
    points.add(LatLng(lat, lng));
    if (fixes.length > maxPoints) {
      final extra = fixes.length - maxPoints;
      fixes.removeRange(0, extra);
      points.removeRange(0, extra);
    }
    return true;
  }

  void clear() {
    fixes.clear();
    points.clear();
  }

  /// Нарезать трек на куски, которые можно рисовать линией.
  ///
  /// Кусков несколько, когда между соседними точками линию вести нельзя:
  ///  * пауза дольше [maxGap] (телефон не давал GPS);
  ///  * отрезок быстрее [maxSpeedMps] при прыжке больше [minJumpM];
  ///  * время пошло назад (сбой часов).
  ///
  /// Точки без времени не рвут линию: лучше показать лишний отрезок, чем
  /// потерять трек.
  List<List<LatLng>> segments() {
    if (points.isEmpty) return const [];
    final result = <List<LatLng>>[];
    var current = <LatLng>[points.first];
    for (var i = 1; i < fixes.length; i++) {
      if (breaksBetween(fixes[i - 1], fixes[i])) {
        result.add(current);
        current = <LatLng>[points[i]];
      } else {
        current.add(points[i]);
      }
    }
    result.add(current);
    return result;
  }

  /// Нужен ли разрыв между двумя соседними точками.
  bool breaksBetween(TrackFix a, TrackFix b) {
    final aAt = a.at;
    final bAt = b.at;
    if (aAt == null || bAt == null) return false;
    final gap = bAt.difference(aAt);
    if (gap.isNegative) return true;
    if (gap > maxGap) return true;
    final meters = GpsFilter.metersBetween(a.lat, a.lng, b.lat, b.lng);
    if (meters < minJumpM) return false;
    final seconds = gap.inMilliseconds / 1000.0;
    if (seconds <= 0) return true;
    return meters / seconds > maxSpeedMps;
  }
}
