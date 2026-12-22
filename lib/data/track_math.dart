import 'package:latlong2/latlong.dart';

/// Подсчёт реальной длины GPS-трека.
///
/// Важно про `Distance()` из latlong2: по умолчанию он **округляет
/// результат** (`roundResult: true`), поэтому в километрах каждый отрезок
/// короче 500 м превращался в 0 — GPS пишет точки каждые 10–25 м,
/// и одометр гонщика вместе с «фактическим расстоянием» в выгрузке
/// не росли вообще. Здесь считаем в метрах без округления.

/// Выше 40 м/с (144 км/ч) — не движение, а прыжок GPS.
const maxPlausibleSpeedMps = 40.0;

/// Точки с точностью хуже 50 м в расчёт не берём.
const maxAcceptableAccM = 50.0;

/// Длина отрезка трека в километрах с фильтрами GPS-мусора.
///
/// Возвращает 0, если отрезок считать нельзя:
/// — время идёт назад (сбой часов);
/// — короче 2 секунд — дрожание на месте;
/// — дольше 3 минут — длинная пауза, прямую через неё не чертим;
/// — у одной из точек точность хуже [maxAcceptableAccM];
/// — средняя скорость отрезка выше [maxPlausibleSpeedMps] — телепорт.
double trackSegmentKm({
  required LatLng from,
  required DateTime fromAt,
  double? fromAccM,
  required LatLng to,
  required DateTime toAt,
  double? toAccM,
}) {
  final dt = toAt.difference(fromAt);
  if (dt.isNegative) return 0;
  final seconds = dt.inMilliseconds / 1000.0;
  if (seconds < 2) return 0;
  if (seconds > 180) return 0;
  if ((fromAccM ?? 0) > maxAcceptableAccM ||
      (toAccM ?? 0) > maxAcceptableAccM) {
    return 0;
  }
  final meters =
      const Distance(roundResult: false).as(LengthUnit.Meter, from, to);
  if (meters / seconds > maxPlausibleSpeedMps) return 0;
  return meters / 1000;
}

/// Можно ли взять точку как текущую позицию метки команды.
///
/// После перезапуска курсор треков начинается с нуля, и телефон
/// прогоняет всю историю точек заново. Без этой проверки старая точка
/// из истории затирала свежую — метка на карте откатывалась назад
/// и «не двигалась», хотя трекер писал исправно.
bool fixAtIsFresh(DateTime? known, DateTime? at) =>
    at == null || known == null || !at.isBefore(known);
