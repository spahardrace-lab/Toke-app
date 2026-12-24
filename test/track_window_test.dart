import 'package:flutter_test/flutter_test.dart';
import 'package:toke_app/state/track_window.dart';

void main() {
  group('TrackWindow.cutoff — с какого момента рисуем трек', () {
    final now = DateTime(2026, 12, 24, 15, 30);

    test('ежедневный режим: отсечка = начало сегодняшних суток', () {
      final c = TrackWindow.cutoff(daily: true, now: now);
      expect(c, DateTime(2026, 12, 24));
    });

    test('ручной «новый трек» позже начала суток — выигрывает ручная отсечка', () {
      final manual = DateTime(2026, 12, 24, 12, 0);
      final c = TrackWindow.cutoff(manual: manual, daily: true, now: now);
      expect(c, manual);
    });

    test('ручная отсечка вчера — ежедневный режим поднимает её до сегодня', () {
      final manual = DateTime(2026, 12, 23, 18, 0);
      final c = TrackWindow.cutoff(manual: manual, daily: true, now: now);
      expect(c, DateTime(2026, 12, 24));
    });

    test('ежедневный режим выключен и ручной отсечки нет — видно всё', () {
      final c = TrackWindow.cutoff(daily: false, now: now);
      expect(c, DateTime.fromMillisecondsSinceEpoch(0));
    });

    test('ежедневный режим выключен, ручная отсечка есть — берём её', () {
      final manual = DateTime(2026, 12, 20, 9, 0);
      final c = TrackWindow.cutoff(manual: manual, daily: false, now: now);
      expect(c, manual);
    });
  });

  group('TrackWindow.visible — что показываем', () {
    final cutoff = DateTime(2026, 12, 24);

    test('вчерашняя точка («звезда» до фикса) скрыта', () {
      expect(TrackWindow.visible(cutoff, DateTime(2026, 12, 23, 23, 59)), isFalse);
    });

    test('сегодняшняя точка видна', () {
      expect(TrackWindow.visible(cutoff, DateTime(2026, 12, 24, 8, 0)), isTrue);
    });

    test('точка ровно на границе видна', () {
      expect(TrackWindow.visible(cutoff, cutoff), isTrue);
    });

    test('точка без времени не отсекается (лучше показать)', () {
      expect(TrackWindow.visible(cutoff, null), isTrue);
    });
  });

  group('TrackWindow.maxSpeedKmh — максимум скорости', () {
    test('первая скорость становится максимумом', () {
      expect(TrackWindow.maxSpeedKmh(0, 2.5), closeTo(9.0, 0.01));
    });

    test('меньшая скорость максимум не понижает', () {
      expect(TrackWindow.maxSpeedKmh(30, 2.0), 30);
    });

    test('бо́льшая скорость обновляет максимум', () {
      expect(TrackWindow.maxSpeedKmh(10, 5.0), closeTo(18.0, 0.01));
    });

    test('ошибка GPS (300 км/ч) в максимум не попадает', () {
      expect(TrackWindow.maxSpeedKmh(25, 83.0), 25);
    });

    test('отрицательная и нулевая скорость игнорируются', () {
      expect(TrackWindow.maxSpeedKmh(12, -3), 12);
      expect(TrackWindow.maxSpeedKmh(12, 0), 12);
      expect(TrackWindow.maxSpeedKmh(12, null), 12);
    });

    test('NaN не ломает максимум', () {
      expect(TrackWindow.maxSpeedKmh(12, double.nan), 12);
    });

    test('скорость чуть ниже предела 120 км/ч учитывается', () {
      expect(TrackWindow.maxSpeedKmh(0, 119 / 3.6), closeTo(119, 0.01));
    });

    test('ровно 120 км/ч — на границе допустимого, не отбрасывается грубо', () {
      final v = TrackWindow.maxSpeedKmh(0, 120 / 3.6 - 0.001);
      expect(v, closeTo(120, 0.01));
    });
  });

  group('TrackWindow.dayKey — ключ суток', () {
    test('дата с ведущими нулями', () {
      expect(TrackWindow.dayKey(DateTime(2026, 1, 5, 23, 0)), '2026-01-05');
    });

    test('полночь — это новые сутки (максимум скорости сбрасывается)', () {
      expect(TrackWindow.dayKey(DateTime(2026, 12, 24, 0, 0)), '2026-12-24');
      expect(TrackWindow.dayKey(DateTime(2026, 12, 23, 23, 59)), '2026-12-23');
    });
  });
}
