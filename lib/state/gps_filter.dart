import 'dart:math' as math;

/// Порог «телепорта» для кайт-гонки: 45 м/с ≈ 162 км/ч.
///
/// Один порог на весь трек: и фильтр при записи ([GpsFilter]), и нарезка
/// линии на карте (`TrackLog`), и подсчёт километров. Раньше в трёх местах
/// стояло 15 м/с (54 км/ч), и на нормальном ходе кайта 50+ км/ч фильтр
/// выбрасывал точки: линия на карте рвалась, а выгрузка выходила пустой.
/// Настоящая «звезда» — это сотни метров за секунды (100+ м/с), так что
/// 45 м/с отсекает только явный мусор.
const double kMaxTrackSpeedMps = 45.0;

/// Отсечение GPS-выбросов — «звёзд» на треке.
///
/// Телефон время от времени выдаёт фикс в километре от реального пути:
/// на карте появляются лучи-звёзды, а GPX-экспорт раздувается
/// (пример: трек 24.12.2026 — 12,4 км, из которых ~1 км выбросы).
///
/// Два правила:
///  * точность хуже [GpsFilter.maxAccuracyM] — фикс отбраковываем сразу;
///  * прыжок от последней принятой точки быстрее [GpsFilter.maxSpeedMps]
///    (и не меньше [GpsFilter.minJumpM] метров) — считаем выбросом.
///
/// Маленькие скачки (< minJumpM) не проверяем: у GPS шум ±30–50 м,
/// звёзды же — лучи длиной в сотни метров и километры.
enum GpsVerdict { accept, badAccuracy, badSpeed }

class GpsFilter {
  const GpsFilter({
    this.maxAccuracyM = 50,
    this.maxSpeedMps = kMaxTrackSpeedMps,
    this.minJumpM = 150,
    this.maxConsecutiveRejects = 3,
  });

  /// Порог точности, метры. Хуже — фикс мимо (acc=200…500 — типичный мусор).
  final double maxAccuracyM;

  /// Максимальная правдоподобная скорость, м/с (45 м/с ≈ 162 км/ч).
  final double maxSpeedMps;

  /// Прыжок меньше этого метража не проверяем (шум GPS, не звезда).
  final double minJumpM;

  /// Сколько отбраковок подряд допускается перед принятием
  /// «неправдоподобной» точки — чтобы длинный рывок (кайт, спуск)
  /// не съел трек целиком.
  final int maxConsecutiveRejects;

  /// Вердикт по одной точке. [prev*] — последняя ПРИНЯТАЯ точка
  /// (null — первая точка сессии: принимаем, кроме кривой точности).
  GpsVerdict judge({
    required double lat,
    required double lng,
    required DateTime at,
    double? accuracyM,
    double? prevLat,
    double? prevLng,
    DateTime? prevAt,
  }) {
    if (accuracyM != null && accuracyM > maxAccuracyM) {
      return GpsVerdict.badAccuracy;
    }
    if (prevLat == null || prevLng == null || prevAt == null) {
      return GpsVerdict.accept;
    }
    final jump = metersBetween(prevLat, prevLng, lat, lng);
    if (jump < minJumpM) return GpsVerdict.accept;
    final dt = at.difference(prevAt).inMilliseconds / 1000.0;
    if (dt <= 0) return GpsVerdict.badSpeed; // время не шло — не доверяем
    if (jump / dt <= maxSpeedMps) return GpsVerdict.accept;
    return GpsVerdict.badSpeed;
  }

  /// Расстояние между точками, метры (Haversine, R = 6371000 м).
  static double metersBetween(
      double lat1, double lng1, double lat2, double lng2) {
    const r = 6371000.0;
    final p1 = lat1 * math.pi / 180.0;
    final p2 = lat2 * math.pi / 180.0;
    final dLat = (lat2 - lat1) * math.pi / 180.0;
    final dLng = (lng2 - lng1) * math.pi / 180.0;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(p1) * math.cos(p2) * math.sin(dLng / 2) * math.sin(dLng / 2);
    return 2 * r * math.asin(math.min(1.0, math.sqrt(a)));
  }
}

/// Единый фильтр приложения (константы по умолчанию).
const GpsFilter kGpsFilter = GpsFilter();

/// Потокобезопасный по ключу «участник» хранитель фильтра: помнит последнюю
/// принятую точку и счётчик отбраковок подряд ([GpsFilter.maxConsecutiveRejects]
/// подряд отклонённых — следующая «неправдоподобная» точка принимается,
/// чтобы рывок не «съел» трек).
class GpsTrackGuard {
  GpsTrackGuard({this.filter = kGpsFilter});

  final GpsFilter filter;
  final Map<String, ({double lat, double lng, DateTime at})> _kept = {};
  final Map<String, int> _streak = {};

  /// Принять ли точку для ключа [key] (обычно «teamId:memberIndex»).
  bool accept(
    String key, {
    required double lat,
    required double lng,
    required DateTime at,
    double? accuracyM,
  }) {
    final prev = _kept[key];
    final verdict = filter.judge(
      lat: lat,
      lng: lng,
      at: at,
      accuracyM: accuracyM,
      prevLat: prev?.lat,
      prevLng: prev?.lng,
      prevAt: prev?.at,
    );
    if (verdict == GpsVerdict.accept) {
      _kept[key] = (lat: lat, lng: lng, at: at);
      _streak[key] = 0;
      return true;
    }
    if (verdict == GpsVerdict.badAccuracy) return false;
    // badSpeed: считаем подряд и после maxConsecutiveRejects — принимаем.
    final streak = (_streak[key] ?? 0) + 1;
    _streak[key] = streak;
    if (streak >= filter.maxConsecutiveRejects) {
      _kept[key] = (lat: lat, lng: lng, at: at);
      _streak[key] = 0;
      return true;
    }
    return false;
  }

  /// Сброс состояния (новая сессия записи).
  void reset([String? key]) {
    if (key == null) {
      _kept.clear();
      _streak.clear();
    } else {
      _kept.remove(key);
      _streak.remove(key);
    }
  }
}
