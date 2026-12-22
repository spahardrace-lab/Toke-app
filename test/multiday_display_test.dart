// Многодневная гонка: команда приходит на любой КП в любой день —
// дата прихода должна быть видна везде, где показывается время:
// в таблицах (у судьи, штаба, зрителя) и в печатной ведомости.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/data/race_sheet.dart';
import 'package:toke_app/models/models.dart';
import 'package:toke_app/screens/table_screen.dart';
import 'package:toke_app/state/app_state.dart';

Future<AppState> _readyState(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final s = AppState(onlineOverride: false);
  await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: TableScreen(state: s))));
  for (var i = 0; i < 10 && !s.ready; i++) {
    await tester.pump();
  }
  expect(s.ready, isTrue);
  for (final c in s.checkpoints) {
    c.serviced = true;
  }
  return s;
}

Future<void> _settle(WidgetTester tester, AppState s) async {
  await tester.pump(const Duration(seconds: 5));
  s.dispose();
  await tester.pump();
}

void main() {
  test('Геттер multiDay: два дня в отметках — гонка многодневная', () async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(s.multiDay, isFalse);
    s.teams[0].visits.add(Visit(cpId: 1, arrival: '15.12 10:00'));
    expect(s.multiDay, isFalse, reason: 'один день — ещё не многодневка');
    s.teams[0].visits.add(Visit(cpId: 2, arrival: '16.12 09:00'));
    expect(s.multiDay, isTrue);
    s.dispose();
  });

  test('shortStamp: в многодневке оставляет дату, без секунд', () {
    expect(SheetBuilder.shortStamp('15.12 10:12:35'), '10:12',
        reason: 'один день — привычный короткий формат');
    expect(SheetBuilder.shortStamp('15.12 10:12:35', keepDay: true), '15.12 10:12');
    expect(SheetBuilder.shortStamp('15.12 10:12', keepDay: true), '15.12 10:12',
        reason: 'без секунд дата не трогается');
    expect(SheetBuilder.shortStamp('10:12', keepDay: true), '10:12',
        reason: 'старые отметки без даты не ломаются');
  });

  testWidgets('Многодневка: ячейки таблицы показывают дату каждого прихода',
      (tester) async {
    final s = await _readyState(tester);
    s.teams[0].visits.add(Visit(cpId: s.checkpoints[0].id, arrival: '15.12 10:00'));
    s.teams[0].visits.add(Visit(cpId: s.checkpoints[1].id, arrival: '16.12 09:00'));
    s.notifyListeners();
    await tester.pump();

    expect(find.text('Все дни'), findsOneWidget,
        reason: 'выбор дня — один выпадающий список');
    await tester.tap(find.text('Все дни'));
    await tester.pumpAndSettle();
    expect(find.text('Д1 · 15.12'), findsOneWidget,
        reason: 'день 1 — номер и дата в списке');
    expect(find.text('Д2 · 16.12'), findsOneWidget,
        reason: 'день 2 — номер и дата в списке');
    await tester.tapAt(const Offset(20, 20)); // закрыть, не меняя день
    await tester.pumpAndSettle();
    expect(find.text('Все дни'), findsOneWidget, reason: 'день не изменился');
    expect(find.text('Д1 15.12 10:00'), findsWidgets,
        reason: 'ячейка: номер дня, дата и время');
    expect(find.text('Д2 16.12 09:00'), findsWidgets,
        reason: 'второй день виден в той же колонке');

    await _settle(tester, s);
  });

  testWidgets('Один день: ячейки короткие, чипов дней нет', (tester) async {
    final s = await _readyState(tester);
    s.teams[0].visits.add(Visit(cpId: s.checkpoints[0].id, arrival: '15.12 10:00'));
    s.notifyListeners();
    await tester.pump();

    expect(find.text('Все дни'), findsNothing);
    expect(find.text('10:00'), findsWidgets, reason: 'без даты — компактно');
    expect(find.text('15.12 10:00'), findsNothing);
    expect(find.textContaining('Д1 '), findsNothing,
        reason: 'номер дня появляется только в многодневке');

    await _settle(tester, s);
  });

  test('Номера дней: от первой отметки, а со стартом — от старта', () async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    s.teams[0].visits.add(Visit(cpId: 1, arrival: '15.12 10:00'));
    s.teams[0].visits.add(Visit(cpId: 2, arrival: '16.12 09:00'));
    s.teams[0].visits.add(Visit(cpId: 3, arrival: '17.12 08:00'));

    expect(s.dayNumberFor('15.12 10:00'), 1);
    expect(s.dayNumberFor('17.12 08:00'), 3);
    expect(s.dayNumberFor('14:35'), isNull, reason: 'без даты номера нет');
    expect(s.markLabel('16.12 09:00'), 'Д2 · 16.12 09:00');
    expect(s.markLabel('14:35'), '14:35');

    // Старт объявлен 15.12 в 10:00 МСК (07:00 UTC) — нумерация от него.
    s.raceStartAt = DateTime.utc(2026, 12, 15, 7);
    expect(s.dayNumberFor('15.12 10:00'), 1);
    expect(s.dayNumberFor('16.12 09:00'), 2);
    expect(s.dayNumberFor('14.12 09:00'), isNull,
        reason: 'день до старта — вне нумерации');
    s.dispose();
  });

  test('Судья может указать дату вручную: «14.12 14:35»', () async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final team = s.teams.first;
    final cp = s.checkpoints[1];

    final err = await s.recordVisitTime(
        cpId: cp.id, teamId: team.id, isArrival: true, timeLabel: '14.12 14:35');
    expect(err, isNull);
    final visit = team.visits.firstWhere((v) => v.cpId == cp.id);
    expect(visit.arrival, '14.12 14:35',
        reason: 'дата из ввода сохраняется как есть');

    // Мусорная дата не проходит.
    final bad = await s.recordVisitTime(
        cpId: cp.id, teamId: team.id, isArrival: false, timeLabel: '99.99 14:35');
    expect(bad, isNotNull);
    s.dispose();
  });
}
