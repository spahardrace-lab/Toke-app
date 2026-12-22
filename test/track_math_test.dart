// Реальная длина трека: раньше `Distance()` округлял каждый отрезок
// до целого километра, и 25-метровые GPS-шаги давали 0 — одометр
// не рос. Проверяем формулу, фильтры мусора и сам одометр.
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/data/track_math.dart';
import 'package:toke_app/state/app_state.dart';

void main() {
  test('25-метровые шаги складываются, а не округляются в ноль', () {
    // 40 шагов по ~25 м ≈ 1 км. Раньше каждый шаг округлялся
    // до 0 км (roundResult: true) и сумма оставалась нулём.
    var km = 0.0;
    var lat = 61.0;
    var lng = 34.0;
    var at = DateTime(2026, 10, 30, 12);
    for (var i = 0; i < 40; i++) {
      final nextLng = lng + 0.000464; // ≈ 25 м на 61° с.ш.
      km += trackSegmentKm(
        from: LatLng(lat, lng),
        fromAt: at,
        to: LatLng(lat, nextLng),
        toAt: at.add(const Duration(seconds: 10)),
      );
      lng = nextLng;
      at = at.add(const Duration(seconds: 10));
    }
    expect(km, inInclusiveRange(0.9, 1.1),
        reason: '40 шагов по 25 м — около километра, а не 0');
  });

  test('прыжок GPS (телепорт) не считается', () {
    final at = DateTime(2026, 10, 30, 12);
    final km = trackSegmentKm(
      from: const LatLng(61.0, 34.0),
      fromAt: at,
      // ~2,7 км за 5 секунд — гонщик так не едет.
      to: const LatLng(61.0, 34.05),
      toAt: at.add(const Duration(seconds: 5)),
    );
    expect(km, 0);
  });

  test('пауза дольше трёх минут не соединяется прямой', () {
    final at = DateTime(2026, 10, 30, 12);
    final km = trackSegmentKm(
      from: const LatLng(61.0, 34.0),
      fromAt: at,
      to: const LatLng(61.0, 34.01),
      toAt: at.add(const Duration(minutes: 10)),
    );
    expect(km, 0, reason: 'через длинную паузу прямую не чертим');
  });

  test('точность хуже 50 м не участвует', () {
    final at = DateTime(2026, 10, 30, 12);
    final km = trackSegmentKm(
      from: const LatLng(61.0, 34.0),
      fromAt: at,
      fromAccM: 80,
      to: const LatLng(61.0, 34.001),
      toAt: at.add(const Duration(seconds: 10)),
      toAccM: 5,
    );
    expect(km, 0);
  });

  test('дрожание короче двух секунд не считается', () {
    final at = DateTime(2026, 10, 30, 12);
    final km = trackSegmentKm(
      from: const LatLng(61.0, 34.0),
      fromAt: at,
      to: const LatLng(61.0, 34.001),
      toAt: at.add(const Duration(seconds: 1)),
    );
    expect(km, 0);
  });

  test('одометр гонщика растёт на реальную дистанцию', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final team = state.teams.first;
    await state.loadRiderOdometer(teamId: team.id, memberIndex: 0);

    final t0 = DateTime(2026, 10, 30, 12);
    // Два фикса ~25 м через 10 секунд — раньше это было 0.00 км.
    await state.addTrackPoint(
      teamId: team.id,
      imei: 'test',
      lat: 61.0,
      lng: 34.0,
      memberIndex: 0,
      fixAt: t0,
      accuracyM: 5,
    );
    await state.addTrackPoint(
      teamId: team.id,
      imei: 'test',
      lat: 61.0,
      lng: 34.000464,
      memberIndex: 0,
      fixAt: t0.add(const Duration(seconds: 10)),
      accuracyM: 5,
    );

    expect(state.riderDistanceKm, inInclusiveRange(0.02, 0.03),
        reason: 'одометр должен показать ~25 м, а не 0');
    state.dispose();
  });

  test('Старая точка из истории не затирает свежую позицию метки', () {
    final now = DateTime(2026, 12, 15, 17, 24);
    final old = DateTime(2026, 12, 15, 10, 0);

    expect(fixAtIsFresh(null, old), isTrue, reason: 'метки ещё нет — берём');
    expect(fixAtIsFresh(now, old), isFalse,
        reason: 'откат: история старше свежей точки — не берём');
    expect(fixAtIsFresh(old, now), isTrue, reason: 'свежая точка впереди');
    expect(fixAtIsFresh(now, now), isTrue, reason: 'одно и то же время — ок');
    expect(fixAtIsFresh(now, null), isTrue,
        reason: 'без времени в базе — не рискуем откатом');
  });
}
