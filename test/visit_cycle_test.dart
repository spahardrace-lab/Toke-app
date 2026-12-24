// Двойной заход на один КП: уход от прошлого визита не должен блокировать
// выпуск (баг 24.12: «ПОВТОР: уход уже записан в 16.12 12:17:30» —
// кнопка «Выпустить» не работала).
//
// Жалоба: команда была на КП 16.12 (приход+уход), вернулась 24.12 —
// приход записался, а выпуск упирался в старую отметку. Ломались три
// места: checkVisit (блокировка), addVisit (старый уход переживал новый
// приход) и приём событий из базы (_applyRemote).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/models/models.dart';
import 'package:toke_app/screens/judge_screen.dart';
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
  test('Старый уход не блокирует выпуск после нового прихода', () async {
    final state = await _state();
    final team = state.teams.first;
    final cp = state.checkpoints[1];
    // Состояние с устройства: приход 24.12 07:21:58 записан, уход
    // остался от прошлого визита 16.12 12:17:30.
    team.visits.add(Visit(cpId: cp.id)
      ..arrival = '24.12 07:21:58'
      ..departure = '16.12 12:17:30');
    state.activeCpTimers['${cp.id}_${team.id}'] =
        DateTime.now().subtract(const Duration(minutes: 40));

    expect(state.checkVisit(cpId: cp.id, teamId: team.id, isArrival: false),
        isNull,
        reason: 'уход старше прихода — остаток прошлого визита, не блокируем');

    await state.addVisit(cpId: cp.id, teamId: team.id, isArrival: false);
    final v = team.visits.firstWhere((x) => x.cpId == cp.id);
    expect(v.departure, isNot('16.12 12:17:30'),
        reason: 'свежий уход перезаписывает остаток прошлого визита');
    expect(state.activeCpTimers.containsKey('${cp.id}_${team.id}'), isFalse,
        reason: 'карточка очереди уходит после выпуска');
    state.dispose();
  });

  test('Новый приход сбрасывает уход прошлого визита', () async {
    final state = await _state();
    final team = state.teams.first;
    final cp = state.checkpoints[1];
    // Приход отменяли/применяли частично: уход от прошлого захода
    // остался при пустом приходе.
    team.visits.add(Visit(cpId: cp.id)..departure = '16.10 12:17:30');

    expect(
        state.checkVisit(cpId: cp.id, teamId: team.id, isArrival: true), isNull);
    await state.addVisit(cpId: cp.id, teamId: team.id, isArrival: true);
    final v = team.visits.firstWhere((x) => x.cpId == cp.id);
    expect(v.arrival, isNotNull);
    expect(v.departure, isNull,
        reason: 'старый уход не переживает новый приход');
    state.dispose();
  });

  test('Двойной уход и двойной приход блокируются как раньше', () async {
    final state = await _state();
    final team = state.teams.first;
    final cp = state.checkpoints[1];
    team.visits.add(Visit(cpId: cp.id)
      ..arrival = '24.10 07:21:58'
      ..departure = '24.10 07:40:00');

    expect(state.checkVisit(cpId: cp.id, teamId: team.id, isArrival: false),
        contains('ПОВТОР'),
        reason: 'свежий уход (не старше прихода) по-прежнему блокируется');
    expect(state.checkVisit(cpId: cp.id, teamId: team.id, isArrival: true),
        contains('ПОВТОР'),
        reason: 'двойной приход блокируется');
    state.dispose();
  });

  test('Приход из базы сбрасывает уход прошлого визита', () async {
    final state = await _state();
    final team = state.teams.first;
    final cp = state.checkpoints[1];
    team.visits.add(Visit(cpId: cp.id)
      ..arrival = '16.12 11:47:28'
      ..departure = '16.12 12:17:30');

    state.applyRemoteForTest([
      JudgeEvent(
          id: 950,
          teamId: team.id,
          cpId: cp.id,
          kind: 0,
          timeLabel: '24.12 07:21:58'),
    ]);
    final v = team.visits.firstWhere((x) => x.cpId == cp.id);
    expect(v.arrival, '24.12 07:21:58');
    expect(v.departure, isNull,
        reason: 'уход от 16.12 — остаток прошлого визита, приход его закрыл');
    state.dispose();
  });

  test('Полная цепочка истории: приход 16.12 → уход 16.12 → приход 24.12',
      () async {
    final state = await _state();
    final team = state.teams.first;
    final cp = state.checkpoints[1];
    state.applyRemoteForTest([
      JudgeEvent(
          id: 951,
          teamId: team.id,
          cpId: cp.id,
          kind: 0,
          timeLabel: '16.12 11:47:28'),
      JudgeEvent(
          id: 952,
          teamId: team.id,
          cpId: cp.id,
          kind: 1,
          timeLabel: '16.12 12:17:30'),
      JudgeEvent(
          id: 953,
          teamId: team.id,
          cpId: cp.id,
          kind: 0,
          timeLabel: '24.12 07:21:58'),
    ]);
    final v = team.visits.firstWhere((x) => x.cpId == cp.id);
    expect(v.arrival, '24.12 07:21:58');
    expect(v.departure, isNull);
    expect(state.checkVisit(cpId: cp.id, teamId: team.id, isArrival: false),
        isNull,
        reason: 'после переигровки истории выпуск разрешён');
    state.dispose();
  });

  testWidgets('Отсчёт «Осталось» на экране судьи живёт по секундному тику',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(onlineOverride: false);
    state.judgeUnlocked = true;

    tester.view.physicalSize = const Size(1080, 2220);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: JudgeScreen(state: state))));
    // В FakeAsync часы идут только через pump: заодно дописывается
    // асинхронная инициализация AppState (в обычных тестах — Future.delayed).
    await tester.pump(const Duration(milliseconds: 300));
    final team = state.teams.first;
    final cp = state.servicedCheckpoints.first;
    state.activeCpTimers['${cp.id}_${team.id}'] =
        DateTime.now().subtract(const Duration(minutes: 10));
    await tester.pump();
    // Карточка очереди — ниже сгиба, ListView строит её лениво.
    await tester.scrollUntilVisible(
        find.textContaining('Осталось'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Осталось'), findsOneWidget,
        reason: 'карточка очереди с отсчётом должна быть на экране');

    // Два секундных тика: таймер судьи перестраивает карточку сам,
    // без notifyListeners (баг 24.12: цифры стояли на месте).
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Осталось'), findsOneWidget);
    state.dispose();
  });
}
