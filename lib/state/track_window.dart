/// «Окно» показа трека и максимум скорости — чистые функции без сети
/// и без Flutter: их легко проверить тестами.
///
/// Зачем: раньше «Очистить линии» чистило только память, и после перезапуска
/// старая (в том числе кривая, до фильтра +94) история снова подгружалась
/// с сервера. Теперь отсечка хранится в prefs и применяется к каждой
/// входящей точке: старые линии не возвращаются.
class TrackWindow {
  const TrackWindow._();

  /// С какого момента показывать трек команды.
  ///
  /// [manual] — когда пользователь нажал «Начать новый трек».
  /// [daily]  — режим «каждый день новый трек» (отсечка = начало суток).
  static DateTime cutoff({
    DateTime? manual,
    bool daily = true,
    DateTime? now,
  }) {
    var result = manual ?? DateTime.fromMillisecondsSinceEpoch(0);
    if (daily) {
      final n = now ?? DateTime.now();
      final dayStart = DateTime(n.year, n.month, n.day);
      if (dayStart.isAfter(result)) result = dayStart;
    }
    return result;
  }

  /// Видна ли точка трека. Без времени (`null`) точку не отсекаем:
  /// лучше показать, чем потерять данные.
  static bool visible(DateTime cutoff, DateTime? at) {
    if (at == null) return true;
    return !at.isBefore(cutoff);
  }

  /// Учитывает новую скорость в максимуме.
  ///
  /// Ошибки GPS («прыжок» со скоростью 300 км/ч) в максимум не попадают —
  /// отсекаем всё выше [limitKmh]. Отрицательные и NaN игнорируются.
  static double maxSpeedKmh(
    double current,
    double? speedMps, {
    double limitKmh = 120,
  }) {
    if (speedMps == null || !speedMps.isFinite || speedMps <= 0) return current;
    final kmh = speedMps * 3.6;
    if (kmh > limitKmh) return current;
    return kmh > current ? kmh : current;
  }

  /// Ключ суток для сброса максимума скорости (локальная дата).
  static String dayKey(DateTime at) =>
      '${at.year}-${at.month.toString().padLeft(2, '0')}-'
      '${at.day.toString().padLeft(2, '0')}';
}
