// Многодневная гонка: дни берутся из дат в отметках, без настройки.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/data/race_days.dart';
import 'package:toke_app/models/models.dart';
import 'package:toke_app/state/app_state.dart';

Future<AppState> _state() async {
  SharedPreferences.setMockInitialValues({});
  final state = AppState(onlineOverride: false);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  return state;
}

void main() {
  test('Дни гонки собираются из дат отметок и сортируются', () async {
    final state = await _state();
    final a = state.teams[0];
    final b = state.teams[1];
    a.visits.add(Visit(cpId: 1, arrival: '16.12 09:00'));
    a.visits.add(Visit(cpId: 2, arrival: '15.12 11:00'));
    b.visits.add(Visit(cpId: 1, arrival: '15.12 12:00'));

    expect(raceDaysFromTeams(state.teams), ['15.12', '16.12']);
    state.dispose();
  });

  test('Отметка без даты не даёт ложный день', () async {
    expect(labelDay('14:35'), isNull);
    expect(labelDay('15.12 14:35'), '15.12');
    expect(visitDay(Visit(cpId: 1, departure: '17.12 08:30')), '17.12');
    expect(visitDay(Visit(cpId: 1, arrival: '14:35')), isNull);
  });

  test('Один день — переключатель не нужен (дней меньше двух)', () async {
    final state = await _state();
    state.teams[0].visits.add(Visit(cpId: 1, arrival: '15.12 10:00'));
    expect(raceDaysFromTeams(state.teams), ['15.12']);
    state.dispose();
  });
}
