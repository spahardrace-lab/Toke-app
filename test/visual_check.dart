// Визуальные проверки вёрстки: рендерим экраны на реальном размере
// телефона 360×740 и смотрим глазами.
//
//   flutter test test/visual_check.dart --update-goldens   → записать PNG
//   flutter test test/visual_check.dart                    → проверить вёрстку
//
// Файл намеренно НЕ называется *_test.dart: на экранах есть живые часы и
// «сформировано в чч:мм», поэтому сравнивать пиксели между запусками
// бессмысленно — картинки пишутся только в режиме --update-goldens.
// А проверки «ничего не обрезано / нет исключений» работают всегда.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/main.dart';
import 'package:toke_app/screens/judge_screen.dart';
import 'package:toke_app/screens/results_print_screen.dart';
import 'package:toke_app/screens/rider_screen.dart';
import 'package:toke_app/screens/team_chat.dart';
import 'package:toke_app/state/app_state.dart';

/// Реальный шрифт вместо тестового Ahem: иначе ширина букв другая,
/// и «обрезано / не обрезано» не проверить.
Future<void> _loadFonts() async {
  for (final pair in {
    'Roboto': ['test/fonts/Roboto-Regular.ttf'],
    'Roboto-Bold': ['test/fonts/Roboto-Bold.ttf'],
    // Иконки: без этого шрифта на снимках вместо значков стоят «квадратики».
    'MaterialIcons': ['test/fonts/MaterialIcons-Regular.otf'],
  }.entries) {
    final loader = FontLoader(pair.key);
    for (final path in pair.value) {
      loader.addFont(
          Future.value(ByteData.sublistView(File(path).readAsBytesSync())));
    }
    await loader.load();
  }
}

/// Гасим отложенные таймеры AppState (опрос сети, «вернуться позже»),
/// иначе тест падает на «A Timer is still pending».
Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 8));
}

const _staffPrefs = {
  'toke_role_v1': 'staff',
  'toke_remember_login': true,
  'toke_master_device': true,
  'toke_master_prompt_done': true,
};

Future<void> _boot(WidgetTester tester,
    {Map<String, Object> prefs = _staffPrefs}) async {
  SharedPreferences.setMockInitialValues(prefs);
  await tester.pumpWidget(const TokeApp());
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(seconds: 1));
}

/// Отдельный AppState для экранов, которые тестируем без оболочки.
/// Обязательно гасим его таймеры в конце теста.
Future<AppState> _localState(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final state = AppState(onlineOverride: false);
  await tester.pump(const Duration(milliseconds: 80));
  return state;
}

/// Кадры как на телефоне: анимация набегающей шкалы считается по кадрам.
Future<void> _frames(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Future<void> _shot(WidgetTester tester, String name) async {
  await expectLater(
      find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
}

void main() {
  setUpAll(_loadFonts);

  testWidgets('Штаб: «График» — вкладки не обрезаны', (tester) async {
    _phone(tester);
    await _boot(tester);
    await tester.tap(find.text('График').last);
    await tester.pump(const Duration(milliseconds: 400));

    for (final label in ['Итоги', 'Сводка', 'Переходы', 'Рекорды', 'Тревоги']) {
      expect(find.textContaining(label), findsWidgets,
          reason: 'вкладка «$label» должна быть видна целиком');
    }
    expect(tester.takeException(), isNull);
    if (autoUpdateGoldenFiles) await _shot(tester, '01_staff_analytics');
    await _settle(tester);
  });

  testWidgets('Штаб: вкладка «Тревоги» открывается чипом', (tester) async {
    _phone(tester);
    await _boot(tester);
    await tester.tap(find.text('График').last);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const Key('view-tab-3')));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.textContaining('Тревоги'), findsWidgets);
    expect(tester.takeException(), isNull);
    if (autoUpdateGoldenFiles) await _shot(tester, '02_staff_alerts');
    await _settle(tester);
  });

  testWidgets('Штаб: пять вкладок снизу, «Печати» нет', (tester) async {
    _phone(tester);
    await _boot(tester);

    for (final label in ['Гонка', 'Отметки', 'График', 'Судья', 'Настройки']) {
      expect(find.text(label), findsWidgets);
    }
    expect(find.text('Печать'), findsNothing,
        reason: 'вкладки «Печать» больше нет — ведомость в «Отметках»');
    expect(tester.takeException(), isNull);
    if (autoUpdateGoldenFiles) await _shot(tester, '03_staff_race');
    await _settle(tester);
  });

  testWidgets('Штаб: ведомость для печати — таблица рейтинга', (tester) async {
    _phone(tester);
    final state = await _localState(tester);
    state.role = AppRole.staff;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: ResultsPrintScreen(state: state),
    ));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('команд'), findsWidgets);
    expect(tester.takeException(), isNull);
    if (autoUpdateGoldenFiles) await _shot(tester, '04_staff_print_sheet');
    await _settle(tester);
    state.dispose();
  });

  testWidgets('Штаб: чат — в шапке команда и SOS', (tester) async {
    _phone(tester);
    final state = await _localState(tester);
    state.role = AppRole.staff;
    final team = state.teams.first;
    await state.sendSos(teamId: team.id, lat: 61.7861, lng: 30.9812);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: TeamChatScreen(state: state, teamId: team.id),
    ));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining(team.title), findsWidgets,
        reason: 'название команды видно сразу в шапке чата');
    expect(find.byKey(const Key('chat-sos-banner')), findsOneWidget,
        reason: 'СОС виден сразу, без перехода в карточку');
    expect(find.byKey(const Key('chat-team-header')), findsOneWidget);
    expect(tester.takeException(), isNull);
    if (autoUpdateGoldenFiles) await _shot(tester, '05_staff_chat_sos');
    await _settle(tester);
    state.dispose();
  });

  testWidgets('Судья: SOS сверху во всю ширину', (tester) async {
    _phone(tester);
    final state = await _localState(tester);
    state.role = AppRole.staff;
    state.judgeUnlocked = true;
    state.judgeCpId = null;
    await state.sendSos(
        teamId: state.teams.first.id, lat: 61.7861, lng: 30.9812);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: Scaffold(body: JudgeScreen(state: state)),
    ));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const Key('judge-sos-banner')), findsOneWidget,
        reason: 'СОС — первой строкой, во всю ширину');
    expect(tester.takeException(), isNull);
    if (autoUpdateGoldenFiles) await _shot(tester, '06_judge_sos');
    await _settle(tester);
    state.dispose();
  });

  testWidgets('Гонщик: кнопка остановки трекера с удержанием', (tester) async {
    _phone(tester);
    SharedPreferences.setMockInitialValues({
      'toke_rider_on': true,
      'toke_rider_team': 'severyane',
      'toke_rider_member': 0,
    });
    final state = AppState(onlineOverride: false);
    state.riderTracking = true;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: Scaffold(body: RiderScreen(state: state)),
    ));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byKey(const Key('stop-tracker')), findsOneWidget);
    // Подпись должна влезать целиком: раньше кнопка делила строку с
    // названием команды и обрезалась по буквам.
    expect(find.text('Остановить трекер • удерживать 2 с'), findsOneWidget);
    expect(tester.takeException(), isNull);
    if (autoUpdateGoldenFiles) await _shot(tester, '07_rider_stop_button');

    await _settle(tester);
    state.dispose();
  });

  testWidgets('Гонщик: удержание стопа — шкала набегает', (tester) async {
    _phone(tester);
    SharedPreferences.setMockInitialValues({
      'toke_rider_on': true,
      'toke_rider_team': 'severyane',
      'toke_rider_member': 0,
    });
    final state = AppState(onlineOverride: false);
    state.riderTracking = true;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: Scaffold(body: RiderScreen(state: state)),
    ));
    await tester.pump(const Duration(milliseconds: 400));

    final stop = find.byKey(const Key('stop-tracker'));
    final gesture = await tester.startGesture(tester.getCenter(stop));
    await _frames(tester, 9); // ~0.9 с из 2 с — шкала недобежала

    expect(find.textContaining('ДЕРЖИТЕ'), findsOneWidget);
    expect(tester.takeException(), isNull);
    if (autoUpdateGoldenFiles) await _shot(tester, '08_rider_stop_holding');

    await gesture.up();
    await _frames(tester, 2);
    await _settle(tester);
    state.dispose();
  });
}
