// Выноска на карте: «кто · команда · скорость».
//
// Жалоба организатора: на карте видно только значок команды, и чтобы понять,
// кто это и как быстро едет, приходится открывать карточку. Здесь проверяется
// расчёт, из которого собирается выноска: скорость по двум последним точкам,
// максимум за сутки и фамилии состава.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/data/track_log.dart';
import 'package:toke_app/state/app_state.dart';

DateTime t0 = DateTime(2026, 12, 28, 10, 0, 0);

Future<AppState> _state() async {
  SharedPreferences.setMockInitialValues({});
  final state = AppState(onlineOverride: false);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  state.role = AppRole.staff;
  return state;
}

void main() {
  group('Скорость по точкам', () {
    test('две точки с временем дают скорость в км/ч', () async {
      final state = await _state();
      final log = TrackLog();
      log.add(62.0, 34.0, at: t0);
      // ~167 м за 10 с ≈ 60 км/ч.
      log.add(62.0015, 34.0, at: t0.add(const Duration(seconds: 10)));
      final speed = state.fixSpeedKmh(log);
      expect(speed, isNotNull);
      expect(speed!, closeTo(60, 1.5));
    });

    test('одна точка, пауза и «телепорт» скорости не дают', () async {
      final state = await _state();
      final single = TrackLog()..add(62.0, 34.0, at: t0);
      expect(state.fixSpeedKmh(single), isNull);

      final pause = TrackLog();
      pause.add(62.0, 34.0, at: t0);
      pause.add(62.001, 34.0, at: t0.add(const Duration(minutes: 10)));
      expect(state.fixSpeedKmh(pause), isNull, reason: 'пауза — не скорость');

      final jump = TrackLog();
      jump.add(62.0, 34.0, at: t0);
      jump.add(62.5, 34.0, at: t0.add(const Duration(seconds: 5)));
      expect(state.fixSpeedKmh(jump), isNull, reason: 'это выброс, не ход');
    });
  });

  group('Выноска по команде', () {
    test('фамилии, скорость и максимум собираются по участникам', () async {
      final state = await _state();
      final team = state.teams.first;
      var at = t0;
      for (var i = 0; i < 3; i++) {
        await state.addRiderFixForTest(
          teamId: team.id,
          memberIndex: 0,
          lat: 62.0 + i * 0.0015,
          lng: 34.0,
          at: at,
        );
        await state.addRiderFixForTest(
          teamId: team.id,
          memberIndex: 1,
          lat: 62.0 + i * 0.0015,
          lng: 34.01,
          at: at,
        );
        at = at.add(const Duration(seconds: 10));
      }
      final infos = state.teamMemberFixes(team, now: at);
      expect(infos.length, 2, reason: 'два телефона — две строки');
      for (final info in infos) {
        expect(info.who, isNotEmpty);
        expect(info.speedKmh, isNotNull);
        expect(info.speedKmh!, greaterThan(30));
      }
      expect(infos.map((i) => i.who).toSet().length, 2,
          reason: 'подписи участников не должны совпадать');
      final teamSpeed = state.teamSpeedNow(team);
      expect(teamSpeed, isNotNull);
      expect(teamSpeed!, greaterThan(30));
    });

    test('отдельная метка — только когда телефонов два и больше', () async {
      final state = await _state();
      final team = state.teams.first;
      var at = t0;
      for (var i = 0; i < 3; i++) {
        await state.addRiderFixForTest(
            teamId: team.id,
            memberIndex: 0,
            lat: 62.0 + i * 0.0015,
            lng: 34.0,
            at: at);
        at = at.add(const Duration(seconds: 10));
      }
      expect(state.teamMemberMarkers(team), isEmpty,
          reason: 'один телефон — метка легла бы на значок команды');

      // Второй телефон в 1,5 км от первого — у него своя метка.
      for (var i = 0; i < 3; i++) {
        await state.addRiderFixForTest(
            teamId: team.id,
            memberIndex: 1,
            lat: 62.0 + i * 0.0015,
            lng: 34.02,
            at: at.add(Duration(seconds: 10 * i)));
      }
      final markers = state.teamMemberMarkers(team);
      expect(markers.length, 2);
      expect(markers.first.position, isNotNull);
      expect(markers.map((m) => m.memberIndex).toSet(), {0, 1});
      final second = state.memberFixInfo(team, 1);
      expect(second, isNotNull);
      expect(second!.position!.longitude, closeTo(34.02, 1e-6));
      expect(second.who, isNotEmpty);
      expect(state.memberFixInfo(team, 7), isNull,
          reason: 'нет такого телефона — нет выноски');
    });

    test('без точек выноска пустая, скорость команды неизвестна', () async {
      final state = await _state();
      final team = state.teams.first;
      state.memberTrackLogs.remove(team.id);
      state.trackLogs.remove(team.id);
      expect(state.teamMemberFixes(team), isEmpty);
      expect(state.teamSpeedNow(team), isNull);
    });
  });
}
