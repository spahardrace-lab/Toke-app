// Кросс-девайсная видимость отметок.
//
// Жалоба: «судья поставил — на другом телефоне не видно». Две причины:
// 1) приём события оставлял старое время (`??=`) — правки не доезжали;
// 2) события применялись до загрузки справочника команд — на новом
//    телефоне первая пачка отметок пропускалась с продвинутым курсором.
// Здесь проверяем логику приёма и отказ при стирании трека без связи.
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/state/app_state.dart';

Future<AppState> _state() async {
  SharedPreferences.setMockInitialValues({});
  final state = AppState(onlineOverride: false);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  state.role = AppRole.staff;
  state.judgeUnlocked = true;
  return state;
}

void main() {
  test('Правка времени с другого телефона подхватывается', () async {
    final state = await _state();
    final team = state.teams.first;
    final cp = state.checkpoints[1];
    await state.recordVisitTime(
        cpId: cp.id, teamId: team.id, isArrival: true, timeLabel: '14:35');
    final visit = team.visits.firstWhere((v) => v.cpId == cp.id);
    expect(visit.arrival, contains('14:35'));

    // С другой стороны пришло исправленное время (другой id события).
    state.applyRemoteForTest([
      JudgeEvent(
          id: 900,
          teamId: team.id,
          cpId: cp.id,
          kind: 0,
          timeLabel: '15.12 14:20'),
    ]);
    expect(visit.arrival, '15.12 14:20',
        reason: 'время с сервера должно заменять старое, а не теряться');
    state.dispose();
  });

  test('Отметка неизвестной команды не ломает приём остальных', () async {
    final state = await _state();
    final team = state.teams.first;
    final cp = state.checkpoints[0];
    state.applyRemoteForTest([
      JudgeEvent(
          id: 901,
          teamId: 'ghost-team',
          cpId: cp.id,
          kind: 0,
          timeLabel: '15.12 09:00'),
      JudgeEvent(
          id: 902,
          teamId: team.id,
          cpId: cp.id,
          kind: 0,
          timeLabel: '15.12 09:30'),
    ]);
    expect(
        team.visits
            .any((v) => v.cpId == cp.id && v.arrival == '15.12 09:30'),
        isTrue,
        reason: 'событие после «проблемного» должно примениться');
    state.dispose();
  });

  test('Стирание трека без связи — отказ, локальные данные целы', () async {
    final state = await _state(); // onlineOverride: false
    final team = state.teams.first;
    state.setTrackForTest(team.id, [const LatLng(61.0, 34.0)]);
    state.pendingQueue.add({'kind': 5, 'team_id': team.id, 'lat': 61.0});

    final err = await state.eraseTeamTrack(team.id);
    expect(err, isNotNull);
    expect(state.liveTracks[team.id], isNotEmpty,
        reason: 'без подтверждения сервера ничего не стираем');
    expect(state.pendingQueue.length, 1);
    state.dispose();
  });
}
