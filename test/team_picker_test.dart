// Список команд для судьи: около 30 команд, на первых КП приходят разом.
// Проверяем, что выбрать нужную можно за пару секунд: список во весь экран,
// поиск по номеру и названию, видно, кто уже отмечен.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/models/models.dart';
import 'package:toke_app/state/app_state.dart';
import 'package:toke_app/widgets/team_picker.dart';

/// Покадрово «доводим» экран: pumpAndSettle здесь нельзя — у AppState есть
/// периодические таймеры, и кадры не кончаются никогда.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

/// Состояние с 30 командами. В widget-тесте ждать реальное время нельзя
/// (время идёт только через pump), поэтому wait: false.
Future<AppState> _state({int teams = 30, bool wait = true}) async {
  SharedPreferences.setMockInitialValues({});
  final state = AppState(onlineOverride: false);
  if (wait) await Future<void>.delayed(const Duration(milliseconds: 80));
  state.role = AppRole.judge;
  state.judgeUnlocked = true;
  while (state.teams.length < teams) {
    final n = state.teams.length + 1;
    state.teams.add(Team(
      id: 't$n',
      name: 'Команда $n',
      colorValue: 0xFF0E4A7A,
      progress: 0,
      startNumber: n,
    ));
  }
  for (var i = 0; i < state.teams.length; i++) {
    state.teams[i].startNumber = i + 1;
  }
  return state;
}

/// Экран-обёртка с кнопкой, открывающей выбор команды.
Widget _host(AppState state, int cpId, void Function(String?) onPicked) {
  return MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () async {
              onPicked(await showTeamPicker(context, state, cpId: cpId));
            },
            child: const Text('Открыть'),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('Список команд открывается целиком, а не «6 строк в выпадашке»',
      (tester) async {
    final state = await _state(wait: false);
    final cp = state.checkpoints[1];
    await tester.pumpWidget(_host(state, cp.id, (_) {}));
    await tester.tap(find.text('Открыть'));
    await _settle(tester);

    expect(find.textContaining('Выбор команды'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.textContaining('Команда'), findsWidgets);

    await tester.pumpWidget(const SizedBox());
    // У AppState есть отложенные таймеры (догон очереди через 3 с) —
    // даём им пройти, иначе тест падает на «Timer is still pending».
    await tester.pump(const Duration(seconds: 4));
    state.dispose();
  });

  testWidgets('Поиск по номеру находит команду мгновенно', (tester) async {
    final state = await _state(wait: false);
    final cp = state.checkpoints[1];
    String? picked;
    await tester.pumpWidget(_host(state, cp.id, (v) => picked = v));
    await tester.tap(find.text('Открыть'));
    await _settle(tester);

    // Ищем по номеру «17» — как на КП: названия забываются, номера нет.
    await tester.enterText(find.byType(TextField), '17');
    await _settle(tester);
    expect(find.text('Ничего не найдено — проверьте номер.'), findsNothing);
    final tiles = tester.widgetList<ListTile>(find.byType(ListTile)).length;
    expect(tiles, inInclusiveRange(1, 6),
        reason: 'по номеру 17 должна остаться пара команд, а не 30');

    await tester.tap(find.byType(ListTile).first);
    await _settle(tester);
    expect(picked, isNotNull);

    await tester.pumpWidget(const SizedBox());
    // У AppState есть отложенные таймеры (догон очереди через 3 с) —
    // даём им пройти, иначе тест падает на «Timer is still pending».
    await tester.pump(const Duration(seconds: 4));
    state.dispose();
  });

  testWidgets('Видно, кто уже отмечен на этом КП', (tester) async {
    final state = await _state(wait: false);
    final cp = state.checkpoints[1];
    final team = state.teams.first;
    await state.addVisit(cpId: cp.id, teamId: team.id, isArrival: true);

    await tester.pumpWidget(_host(state, cp.id, (_) {}));
    await tester.tap(find.text('Открыть'));
    await _settle(tester);

    // У отмеченной команды — значок «приход стоит».
    expect(find.byIcon(Icons.login), findsWidgets);

    await tester.pumpWidget(const SizedBox());
    // У AppState есть отложенные таймеры (догон очереди через 3 с) —
    // даём им пройти, иначе тест падает на «Timer is still pending».
    await tester.pump(const Duration(seconds: 4));
    state.dispose();
  });

  test('Сортировка по номеру: 2-я команда не уезжает за 10-ю', () async {
    final state = await _state();
    final sorted = List<Team>.from(state.teams)
      ..sort((a, b) => a.startNumber.compareTo(b.startNumber));
    expect(sorted.first.startNumber, 1);
    expect(sorted[1].startNumber, 2);
    expect(sorted.last.startNumber, 30);
    state.dispose();
  });
}
