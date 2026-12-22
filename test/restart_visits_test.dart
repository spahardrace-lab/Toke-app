// Перезапуск приложения: таблица отметок должна восстанавливаться из
// полной истории событий, а не только из старта (teamStartTimes).
//
// Раньше курсор событий сохранялся на диск, визиты — нет: после
// рестарта подтягивались только события НОВЕЕ курсора, и все приходы
// и отметки КП пропадали (в ячейках оставалось «—», а у старта —
// «Д2 $1» из-за бага с replaceFirst(r'$1')).
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/models/models.dart';
import 'package:toke_app/state/app_state.dart';
import 'package:toke_app/data/race_days.dart';

void main() {
  test('stripSeconds: секунды уходят, минуты и даты остаются', () {
    expect(stripSeconds('14.12 21:10:41'), '14.12 21:10');
    expect(stripSeconds('15.12 09:15:33'), '15.12 09:15');
    expect(stripSeconds('21:10'), '21:10', reason: 'без секунд — не трогаем');
    expect(stripSeconds('10:02'), '10:02',
        reason: '«10:02» — это часы, а не часы+секунды');
    expect(stripSeconds('14.12 21:10'), '14.12 21:10');
  });

  test('Сохранённый курсор не поднимается: история проигрывается с нуля',
      () async {
    SharedPreferences.setMockInitialValues({'toke_events_cursor': 99999});
    final state = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(state.eventsCursorForTest, 0,
        reason: 'курсор на диске больше не восстанавливается');
    state.dispose();
  });

  test('После «перезапуска» приход и уход восстанавливаются из истории',
      () async {
    SharedPreferences.setMockInitialValues({'toke_events_cursor': 99999});
    final state = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    state.teams = [
      Team(id: 't1', name: 'Команда', colorValue: 0xFF0E4A7A, progress: 0),
    ];

    // Старые события (ниже бывшего курсора) — именно они раньше терялись.
    state.applyRemoteForTest([
      JudgeEvent(
          id: 10,
          teamId: 't1',
          cpId: 3,
          kind: 0,
          timeLabel: '13.12 18:24',
          comment: '',
          createdAt: '2026-12-13T15:24:00Z'),
      JudgeEvent(
          id: 20,
          teamId: 't1',
          cpId: 3,
          kind: 1,
          timeLabel: '13.12 18:28:44',
          comment: '',
          createdAt: '2026-12-13T15:28:44Z'),
    ]);

    final v = state.teams.first.visits.single;
    expect(v.arrival, '13.12 18:24', reason: 'приход восстановлен');
    expect(v.departure, '13.12 18:28:44', reason: 'уход восстановлен');
    state.dispose();
  });
}
