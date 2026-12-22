// Дата первого дня, выставленная организатором вручную:
// нумерация дней (Д1, Д2…) идёт от неё, а не от отметок, и дата
// уходит на все телефоны событием kind=14.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/models/models.dart';
import 'package:toke_app/state/app_state.dart';

Future<AppState> _state() async {
  SharedPreferences.setMockInitialValues({});
  final state = AppState(onlineOverride: false);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  state.role = AppRole.staff;
  return state;
}

void main() {
  test('Ручная дата главнее: нумерация дней от неё, а не от отметок',
      () async {
    final s = await _state();
    s.teams[0].visits.add(Visit(cpId: 1, arrival: '17.12 10:00'));
    expect(s.dayNumberFor('17.12 10:00'), 1,
        reason: 'до правки — отсчёт от первой отметки');

    await s.setRaceStartDate(DateTime(2026, 12, 15));
    expect(s.raceStartDate, DateTime(2026, 12, 15));
    expect(s.raceBaseDate, DateTime(2026, 12, 15));
    expect(s.dayNumberFor('17.12 10:00'), 3,
        reason: '17.12 при старте 15.12 — это третий день');
    expect(s.markLabel('17.12 10:00'), 'Д3 · 17.12 10:00');
    s.dispose();
  });

  test('Дата с другого телефона (kind=14) применяется и перебивает старую',
      () async {
    final s = await _state();
    await s.setRaceStartDate(DateTime(2026, 12, 15));

    s.applyRemoteForTest([
      JudgeEvent(
          id: 960,
          teamId: '',
          cpId: 0,
          kind: 14,
          timeLabel: '',
          comment: 'TOKE_RACE_DATE:2026-12-16'),
    ]);
    expect(s.raceStartDate, DateTime(2026, 12, 16),
        reason: 'последнее событие побеждает');
    s.dispose();
  });

  test('Очистка даты возвращает автоподсчёт', () async {
    final s = await _state();
    await s.setRaceStartDate(DateTime(2026, 12, 15));
    s.teams[0].visits.add(Visit(cpId: 1, arrival: '20.12 10:00'));
    expect(s.dayNumberFor('20.12 10:00'), 6);

    await s.setRaceStartDate(null);
    expect(s.raceStartDate, isNull);
    expect(s.dayNumberFor('20.12 10:00'), 1,
        reason: 'без ручной даты — снова от первой отметки');
    s.dispose();
  });
}
