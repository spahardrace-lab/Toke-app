// Трек: лишние прямые и «закольцевания».
//
// Жалобы, из которых вырос выпуск:
// 1) на карте прямые через лес — телефон молчал полчаса, потом включился
//    в другом месте, а линия честно соединила две точки;
// 2) линия уходит к месту SOS и возвращается — координаты SOS дописывались
//    в тот же список точек трека;
// 3) линия «прыгает назад» — облачные точки приходят пакетом по номеру
//    события, и старая точка вставала в конец списка.
//
// Здесь проверяются правила приёма точек (порядок, дубли) и нарезка линии
// на куски, а не картинка на экране.
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/data/track_log.dart';
import 'package:toke_app/state/gps_filter.dart';
import 'package:toke_app/state/app_state.dart';

DateTime t0 = DateTime(2026, 12, 27, 10, 0, 0);

Future<AppState> _state() async {
  SharedPreferences.setMockInitialValues({});
  final state = AppState(onlineOverride: false);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  state.role = AppRole.staff;
  return state;
}

void main() {
  group('Приём точек', () {
    test('Точка старше последней не принимается — линия не идёт назад', () {
      final log = TrackLog();
      expect(log.add(62.0, 34.0, at: t0), isTrue);
      expect(log.add(62.001, 34.001, at: t0.add(const Duration(minutes: 1))),
          isTrue);
      // Пришла из облака позже, но по времени фикса — раньше.
      expect(log.add(62.0005, 34.0005, at: t0.add(const Duration(seconds: 30))),
          isFalse);
      expect(log.length, 2);
      expect(log.points.last.latitude, 62.001);
    });

    test('Дубль последней точки не принимается', () {
      final log = TrackLog();
      log.add(62.0, 34.0, at: t0);
      expect(log.add(62.0, 34.0, at: t0.add(const Duration(minutes: 1))),
          isFalse);
      expect(log.length, 1);
    });

    test('Точка без времени принимается: лучше показать, чем потерять', () {
      final log = TrackLog();
      log.add(62.0, 34.0, at: t0);
      expect(log.add(62.002, 34.002), isTrue);
      expect(log.length, 2);
    });

    test('Старые точки вытесняются, журнал не растёт бесконечно', () {
      final log = TrackLog(maxPoints: 3);
      for (var i = 0; i < 5; i++) {
        log.add(62.0 + i * 0.001, 34.0, at: t0.add(Duration(minutes: i)));
      }
      expect(log.length, 3);
      expect(log.points.first.latitude, closeTo(62.002, 1e-9),
          reason: 'в памяти остаются последние точки');
    });
  });

  group('GPX с телефона (без базы)', () {
    test('точки за поездку 60 км/ч попадают в файл одним куском', () async {
      final state = await _state();
      final team = state.teams.first;
      var at = t0;
      for (var i = 0; i < 5; i++) {
        await state.addRiderFixForTest(
          teamId: team.id,
          memberIndex: 0,
          lat: 62.0 + i * 0.0015,
          lng: 34.0,
          at: at,
        );
        at = at.add(const Duration(seconds: 10));
      }
      final export = state.exportLocalTrackGpx(team);
      expect(export.pointCount, 5);
      expect(export.kilometers, closeTo(0.67, 0.05));
      expect(export.gpx, contains('<trkseg>'));
      expect('<trkseg>'.allMatches(export.gpx).length, 1,
          reason: 'ход 60 км/ч не рвёт трек на куски');
      expect(export.gpx, contains('<trkpt lat="62.0015000" lon="34.0000000">'));
      // Файл — валидный GPX, а не обрывок.
      expect(export.gpx, startsWith('<?xml version="1.0" encoding="UTF-8"?>'));
      expect(export.gpx.trimRight(), endsWith('</gpx>'));
    });
  });

  group('Нарезка линии на куски', () {
    test('Пауза дольше 3 минут рвёт линию', () {
      final log = TrackLog();
      log.add(62.0, 34.0, at: t0);
      log.add(62.0005, 34.0005, at: t0.add(const Duration(seconds: 60)));
      // Телефон полчаса лежал в кармане, потом дал точку в километре.
      log.add(62.01, 34.01, at: t0.add(const Duration(minutes: 31)));

      final segments = log.segments();
      expect(segments.length, 2, reason: 'прямую через паузу не рисуем');
      expect(segments.first.length, 2);
      expect(segments.last.length, 1);
    });

    test('Прыжок быстрее 45 м/с рвёт линию', () {
      final log = TrackLog();
      log.add(62.0, 34.0, at: t0);
      // ~1,1 км за 10 секунд (110 м/с ≈ 400 км/ч) — это не кайт, а ошибка GPS.
      log.add(62.01, 34.0, at: t0.add(const Duration(seconds: 10)));

      expect(log.segments().length, 2);
    });

    test('Ход 60 км/ч остаётся одной линией (не 15 м/с, как раньше)', () {
      final log = TrackLog();
      log.add(62.0, 34.0, at: t0);
      // ~167 м за 10 секунд ≈ 16,7 м/с ≈ 60 км/ч — рабочий ход кайта.
      log.add(62.0015, 34.0, at: t0.add(const Duration(seconds: 10)));
      final segments = log.segments();
      expect(segments.length, 1);
      expect(segments.single.length, 2);
      // Порог поднят до 162 км/ч, и рывок в 60 км/ч фильтр не считает мусором.
      expect(const GpsFilter().maxSpeedMps, kMaxTrackSpeedMps);
      expect(kMaxTrackSpeedMps, greaterThan(16.7));
    });

    test('Обычное движение остаётся одной линией', () {
      final log = TrackLog();
      for (var i = 0; i < 5; i++) {
        // ~110 м за 20 секунд ≈ 5,5 м/с (20 км/ч) — нормальный ход.
        log.add(62.0 + i * 0.001, 34.0, at: t0.add(Duration(seconds: 20 * i)));
      }
      expect(log.segments().length, 1);
      expect(log.segments().single.length, 5);
    });

    test('Точки без времени линию не рвут', () {
      final log = TrackLog();
      log.add(62.0, 34.0);
      log.add(62.01, 34.0);
      expect(log.segments().length, 1);
    });

    test('Время пошло назад — разрыв, а не петля', () {
      final log = TrackLog()
        ..add(62.0, 34.0, at: t0)
        // Такая пара возможна только при сбое часов: журнал её пропустит
        // при приёме, но проверяем и саму нарезку.
        ;
      expect(
          log.breaksBetween(
              TrackFix(lat: 62.0, lng: 34.0, at: t0.add(const Duration(minutes: 5))),
              TrackFix(lat: 62.0, lng: 34.0, at: t0)),
          isTrue);
    });

    test('Пустой трек и одна точка не ломают карту', () {
      expect(TrackLog().segments(), isEmpty);
      final one = TrackLog()..add(62.0, 34.0, at: t0);
      expect(one.segments().length, 1);
      expect(one.segments().single.length, 1);
    });
  });

  group('Трек в приложении', () {
    test('SOS не подмешивается в линию трека', () async {
      final state = await _state();
      final team = state.teams.first;
      state.setTrackForTest(team.id, [const LatLng(62.0, 34.0)], at: t0);

      state.applyRemoteForTest([
        JudgeEvent(
          id: 5001,
          teamId: team.id,
          cpId: 0,
          kind: 3, // SOS
          timeLabel: '15.12 12:00',
          lat: 62.05, // нажали в другом месте
          lng: 34.05,
        ),
      ]);

      expect(state.sosPositionFor(team.id), isNotNull,
          reason: 'координаты SOS нужны штабу и судье');
      expect(state.trackLogs[team.id]?.length, 1,
          reason: 'в линии трека по-прежнему одна точка — без петли к SOS');
      state.dispose();
    });

    test('Своя точка с временем фикса рвёт линию на паузе', () async {
      final state = await _state();
      final team = state.teams.first;
      state.riderTeamId = team.id;
      state.riderMemberIndex = 0;

      await state.addRiderFixForTest(
          teamId: team.id, memberIndex: 0, lat: 62.0, lng: 34.0, at: t0);
      await state.addRiderFixForTest(
          teamId: team.id,
          memberIndex: 0,
          lat: 62.001,
          lng: 34.0,
          at: t0.add(const Duration(minutes: 1)));
      // Полчаса без GPS, потом точка в 700 м — должна начать новый кусок.
      await state.addRiderFixForTest(
          teamId: team.id,
          memberIndex: 0,
          lat: 62.007,
          lng: 34.0,
          at: t0.add(const Duration(minutes: 40)));

      final segments = state.teamTrackSegments(team);
      expect(segments.length, 2,
          reason: 'пауза 39 минут — это разрыв, а не прямая');
      expect(segments.first.length, 2);
      expect(segments.last.length, 1);
      state.dispose();
    });
  });
}
