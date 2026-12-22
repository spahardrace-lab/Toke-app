// Проверки времени и старта: то, на что жаловались —
// «отметка старт команд не работает» и «время при приходе на КП до выпуска
// идёт очень некорректно».
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/models/models.dart';
import 'package:toke_app/screens/start_screen.dart';
import 'package:toke_app/state/app_state.dart';

Future<AppState> _state([Map<String, Object> prefs = const {}]) async {
  SharedPreferences.setMockInitialValues(prefs);
  final state = AppState(onlineOverride: false);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  state.role = AppRole.staff;
  state.judgeUnlocked = true;
  for (final t in state.teams) {
    t.memberIds.clear();
  }
  return state;
}

void main() {
  test('Отметка старта работает и БЕЗ объявленного общего старта', () async {
    // Раньше markTeamStarted молча возвращал false, если штаб не объявил
    // общий старт: кнопка «Стартовала» ничего не делала.
    final state = await _state();
    // Рамки времени (10:00–10:30) выключаем: этот тест про то, что отметка
    // старта не зависит от «объявлен ли общий старт», а не про расписание.
    await state.setRaceSchedule(enabled: false);
    expect(state.raceStarted, isFalse);
    final team = state.teams.first;

    final ok = await state.markTeamStarted(team.id, timeLabel: '09:15');
    expect(ok, isTrue, reason: 'отметка старта не должна зависеть от общего старта');
    expect(state.teamHasStarted(team.id), isTrue);
    expect(state.teamStartLabel(team.id), contains('09:15'));
    expect(team.status, 'На дистанции');

    // И общий старт после этого не переписывает уже отмеченные команды.
    final started = state.teamStartTimes[team.id];
    await state.startRace();
    expect(state.teamStartTimes[team.id], started);
    state.dispose();
  });

  test('Время в отметке КП пишется с секундами', () async {
    final state = await _state();
    final team = state.teams.first;
    final cp = state.checkpoints[1];

    await state.addVisit(cpId: cp.id, teamId: team.id, isArrival: true);
    final visit = team.visits.firstWhere((v) => v.cpId == cp.id);
    expect(RegExp(r'\d{2}:\d{2}:\d{2}$').hasMatch(visit.arrival!), isTrue,
        reason: 'без секунд разница приход→уход считалась целыми минутами: '
            '${visit.arrival}');

    // Уход через секунду — разница должна быть видна, а не «0 минут».
    await state.addVisit(cpId: cp.id, teamId: team.id, isArrival: false);
    expect(RegExp(r'\d{2}:\d{2}:\d{2}$').hasMatch(visit.departure!), isTrue);
    expect(state.fastestCpStops(), isA<List<MapEntry<String, double>>>());
    state.dispose();
  });

  test('Отсчёт выпуска идёт от записанного прихода, а не от открытия экрана',
      () async {
    final state = await _state();
    // Приход записан вручную 20 минут назад — «осталось» должно быть ~10 мин,
    // а не 30. Раньше отсчёт начинался заново при каждом входе на экран.
    final now = DateTime.now().toUtc().add(const Duration(hours: 3));
    final twentyAgo = now.subtract(const Duration(minutes: 20));
    String two(int v) => v.toString().padLeft(2, '0');
    final label = '${two(twentyAgo.hour)}:${two(twentyAgo.minute)}';

    final moment = state.arrivalMoment(label);
    expect(moment, isNotNull);
    final elapsed = DateTime.now().toUtc().difference(moment!);
    expect(elapsed.inMinutes, inInclusiveRange(19, 21),
        reason: 'отсчёт должен продолжаться с момента прихода');
    state.dispose();
  });

  test('Финишировавшую команду стартом не перезаписать', () async {
    final state = await _state();
    final team = state.teams.first;
    team.status = 'Финиш ✅';
    final ok = await state.markTeamStarted(team.id);
    expect(ok, isFalse);
    state.dispose();
  });

  testWidgets('Кнопка «Стартовала» активна сразу, без общего старта',
      (tester) async {
    // В widget-тесте нельзя ждать реальные таймеры: время идёт только через
    // pump. Поэтому состояние готовим без delay — кадром.
    SharedPreferences.setMockInitialValues({});
    final state = AppState(onlineOverride: false);
    state.role = AppRole.staff;
    state.judgeUnlocked = true;
    for (final t in state.teams) {
      t.memberIds.clear();
    }
    await tester.pumpWidget(MaterialApp(home: StartScreen(state: state)));
    await tester.pump(const Duration(milliseconds: 200));

    // Раньше кнопка была мёртвой, пока штаб не объявит общий старт.
    final buttons = tester
        .widgetList<FilledButton>(find.widgetWithText(FilledButton, 'Стартовала'))
        .toList();
    expect(buttons, isNotEmpty);
    expect(buttons.first.onPressed, isNotNull,
        reason: 'кнопка отметки старта должна работать без общего старта');
    expect(find.textContaining('Общий старт'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    // AppState заводит свои таймеры (догон очереди через 3 с) — даём им
    // пройти, иначе тест падает на «Timer is still pending».
    await tester.pump(const Duration(seconds: 4));
    state.dispose();
  });
}
