import 'package:flutter_test/flutter_test.dart';
import 'package:toke_app/data/track_log.dart';
import 'package:toke_app/state/gps_filter.dart';

/// Фильтр GPS-выбросов: звёзды на треке (24.12.2026 — прыжки 440…1100 м)
/// не должны ни писаться в базу, ни попадать в GPX-экспорт.
void main() {
  const f = GpsFilter();
  final t0 = DateTime.utc(2026, 12, 24, 10);

  group('GpsFilter.judge', () {
    test('первая точка принимается; кривая точность — нет', () {
      expect(f.judge(lat: 61.78, lng: 34.35, at: t0), GpsVerdict.accept);
      expect(f.judge(lat: 61.78, lng: 34.35, at: t0, accuracyM: 50),
          GpsVerdict.accept);
      expect(f.judge(lat: 61.78, lng: 34.35, at: t0, accuracyM: 50.1),
          GpsVerdict.badAccuracy);
      expect(f.judge(lat: 61.78, lng: 34.35, at: t0, accuracyM: 500),
          GpsVerdict.badAccuracy);
    });

    test('обычное движение принимается (~100 м за 30 с)', () {
      expect(
          f.judge(
              lat: 61.7809,
              lng: 34.3500,
              at: t0.add(const Duration(seconds: 30)),
              prevLat: 61.7800,
              prevLng: 34.3500,
              prevAt: t0),
          GpsVerdict.accept);
    });

    test('качели ~1 км за 10 с — выброс (без учёта точности)', () {
      expect(
          f.judge(
              lat: 61.7900,
              lng: 34.3500,
              at: t0.add(const Duration(seconds: 10)),
              prevLat: 61.7800,
              prevLng: 34.3500,
              prevAt: t0),
          GpsVerdict.badSpeed);
    });

    test('плохая точность отбраковывается даже без прыжка', () {
      expect(
          f.judge(
              lat: 61.7801,
              lng: 34.3500,
              at: t0.add(const Duration(seconds: 30)),
              accuracyM: 300,
              prevLat: 61.7800,
              prevLng: 34.3500,
              prevAt: t0),
          GpsVerdict.badAccuracy);
    });

    test('шум < 150 м не проверяется по скорости (граница minJumpM)', () {
      // ~100 м за 1 с нелепо, но и не звезда — порог minJumpM.
      expect(
          f.judge(
              lat: 61.7809,
              lng: 34.3500,
              at: t0.add(const Duration(seconds: 1)),
              prevLat: 61.7800,
              prevLng: 34.3500,
              prevAt: t0),
          GpsVerdict.accept);
    });

    test('время не пошло (dt <= 0) — точке не доверяем', () {
      expect(
          f.judge(
              lat: 61.7900,
              lng: 34.3500,
              at: t0,
              prevLat: 61.7800,
              prevLng: 34.3500,
              prevAt: t0),
          GpsVerdict.badSpeed);
    });

    test('рывок ~890 м за 60 с (≈14,8 м/с) принимается', () {
      expect(
          f.judge(
              lat: 61.7880,
              lng: 34.3500,
              at: t0.add(const Duration(seconds: 60)),
              prevLat: 61.7800,
              prevLng: 34.3500,
              prevAt: t0),
          GpsVerdict.accept);
    });
  });

  group('быстрый ход', () {
    test('кайт 60 км/ч (~167 м за 10 с) — это не выброс', () {
      expect(
          f.judge(
              lat: 61.7815,
              lng: 34.3500,
              at: t0.add(const Duration(seconds: 10)),
              prevLat: 61.7800,
              prevLng: 34.3500,
              prevAt: t0),
          GpsVerdict.accept);
    });

    test('порог по умолчанию — 45 м/с (162 км/ч), а не 15 м/с', () {
      expect(f.maxSpeedMps, kMaxTrackSpeedMps);
      expect(TrackLog().maxSpeedMps, kMaxTrackSpeedMps);
    });
  });

  group('GpsTrackGuard', () {
    test('возврат после выброса принимается (сравнение от принятой точки)', () {
      final g = GpsTrackGuard(filter: f);
      const key = 'team:0';
      expect(g.accept(key,
          lat: 61.7800, lng: 34.3500, at: t0, accuracyM: 10), isTrue);
      // Улетели на ~1,1 км за 10 с — мимо.
      expect(
          g.accept(key,
              lat: 61.7900,
              lng: 34.3500,
              at: t0.add(const Duration(seconds: 10)),
              accuracyM: 10),
          isFalse);
      // Вернулись к базе: от ПРИНЯТой точки прыжок ~100 м → принято.
      expect(
          g.accept(key,
              lat: 61.7809,
              lng: 34.3500,
              at: t0.add(const Duration(seconds: 20)),
              accuracyM: 10),
          isTrue);
    });

    test('анти-каскад: после maxConsecutiveRejects подряд — принимаем', () {
      final g = GpsTrackGuard(filter: f);
      const key = 'team:0';
      expect(g.accept(key,
          lat: 61.7800, lng: 34.3500, at: t0, accuracyM: 10), isTrue);
      // Три «неправдоподобных» точки подряд: две мимо, третья — принимается,
      // иначе длинный рывок (кайт/спуск) съел бы трек целиком.
      var at = t0.add(const Duration(seconds: 10));
      expect(g.accept(key,
          lat: 61.7900, lng: 34.3500, at: at, accuracyM: 10), isFalse);
      at = at.add(const Duration(seconds: 10));
      expect(g.accept(key,
          lat: 61.8000, lng: 34.3500, at: at, accuracyM: 10), isFalse);
      at = at.add(const Duration(seconds: 10));
      expect(g.accept(key,
          lat: 61.8100, lng: 34.3500, at: at, accuracyM: 10), isTrue);
      // Счётчик сброшен: следующий прыжок снова фильтруется.
      at = at.add(const Duration(seconds: 10));
      expect(g.accept(key,
          lat: 61.8200, lng: 34.3500, at: at, accuracyM: 10), isFalse);
    });

    test('кривая точность не расходует анти-каскад', () {
      final g = GpsTrackGuard(filter: f);
      const key = 'team:0';
      expect(g.accept(key,
          lat: 61.7800, lng: 34.3500, at: t0, accuracyM: 10), isTrue);
      expect(
          g.accept(key,
              lat: 61.7801,
              lng: 34.3500,
              at: t0.add(const Duration(seconds: 30)),
              accuracyM: 500),
          isFalse);
      // После отказа по точности прыжок меряется от той же принятой точки.
      // ~3,3 км за 40 с ≈ 83 м/с — вот это уже «звезда», а не кайт.
      expect(
          g.accept(key,
              lat: 61.8100,
              lng: 34.3500,
              at: t0.add(const Duration(seconds: 40)),
              accuracyM: 10),
          isFalse);
    });

    test('разные ключи (команды/участники) независимы', () {
      final g = GpsTrackGuard(filter: f);
      expect(g.accept('a:0',
          lat: 61.7800, lng: 34.3500, at: t0, accuracyM: 10), isTrue);
      expect(g.accept('b:0',
          lat: 61.7900, lng: 34.3500, at: t0, accuracyM: 10), isTrue);
    });
  });
}
