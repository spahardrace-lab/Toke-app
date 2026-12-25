// Финишный КП: уход там не ставится вообще.
// Команда пришла на финиш — гонка для неё закончена, «уход» на последнем КП
// только путал ведомость (лишняя, всегда пустая по смыслу строка).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/screens/judge_screen.dart';
import 'package:toke_app/screens/rider_screen.dart';
import 'package:toke_app/state/app_state.dart';

void main() {
  test('Приход на финишный КП записывается, уход — отклоняется', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 200));

    final finish = state.checkpoints.last;
    final teamId = state.teams.first.id;

    expect(state.checkVisit(cpId: finish.id, teamId: teamId, isArrival: true),
        isNull, reason: 'приход на финиш ставится как обычно');

    await state.addVisit(cpId: finish.id, teamId: teamId, isArrival: true);

    final block =
        state.checkVisit(cpId: finish.id, teamId: teamId, isArrival: false);
    expect(block, isNotNull, reason: 'уход на финише запрещён');
    expect(block!.toLowerCase(), contains('финиш'));

    // И через addVisit он тоже не записывается.
    await state.addVisit(cpId: finish.id, teamId: teamId, isArrival: false);
    final team = state.teams.firstWhere((t) => t.id == teamId);
    final visit = team.visits.firstWhere((v) => v.cpId == finish.id);
    expect(visit.arrival, isNotNull);
    expect(visit.departure, isNull, reason: 'ухода на финише быть не должно');

    state.dispose();
  });

  test('На обычном КП уход по-прежнему ставится', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 200));

    final cp = state.checkpoints[1];
    final teamId = state.teams.first.id;
    await state.addVisit(cpId: cp.id, teamId: teamId, isArrival: true);
    expect(state.checkVisit(cpId: cp.id, teamId: teamId, isArrival: false),
        isNull);
    await state.addVisit(cpId: cp.id, teamId: teamId, isArrival: false);

    final team = state.teams.firstWhere((t) => t.id == teamId);
    final visit = team.visits.firstWhere((v) => v.cpId == cp.id);
    expect(visit.departure, isNotNull);

    state.dispose();
  });

  testWidgets('Судья на финишном КП не видит кнопку «Уход»', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(onlineOverride: false);
    // В widget-тесте время идёт только через pump: обычный Future.delayed
    // здесь не тикает и подвешивает тест.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 300));
    state.role = AppRole.staff;
    state.judgeUnlocked = true;
    state.judgeCpId = state.checkpoints.last.id; // закреплён финишный КП

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: Scaffold(body: JudgeScreen(state: state)),
    ));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Уход'), findsNothing,
        reason: 'на финише ухода нет — только приход');
    expect(find.textContaining('Финиш'), findsWidgets);

    // Гасим отложенные таймеры AppState (3 с), иначе тест падает на
    // «A Timer is still pending».
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 8));
    state.dispose();
  });

  testWidgets('Гонщик видит кнопку стопа во всю ширину, без обрезки',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'toke_rider_on': true,
      'toke_rider_team': 'severyane',
      'toke_rider_member': 0,
    });
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = AppState(onlineOverride: false);
    state.riderTracking = true;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: RiderScreen(state: state))));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Остановить трекер • удерживать 2 с'), findsOneWidget,
        reason: 'подпись обязана влезать целиком');
    expect(tester.takeException(), isNull);

    // Гасим отложенные таймеры AppState (3 с), иначе тест падает на
    // «A Timer is still pending».
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 8));
    state.dispose();
  });
}
