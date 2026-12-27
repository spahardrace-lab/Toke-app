// «Штаб организатора»: изменение данных — только за PIN.
//
// Задача от организатора: «полная настройка с блока организатор, даже сброс
// журнала только оттуда, чтоб в поле ничего не удалить и не добавить».
// Здесь проверяется именно это: пока PIN не введён, кнопок «добавить»,
// «удалить» и «очистить журнал» на экранах нет.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/data/race_profile.dart';
import 'package:toke_app/screens/directories_screen.dart';
import 'package:toke_app/screens/organizer_screen.dart';
import 'package:toke_app/screens/people_screen.dart';
import 'package:toke_app/screens/settings_screen.dart';
import 'package:toke_app/state/app_state.dart';
import 'package:toke_app/state/update_service.dart';

/// Состояние без сети, готовое к показу экрана.
///
/// Важно: здесь НЕЛЬЗЯ ждать `Future.delayed` — внутри testWidgets время
/// искусственное, и такое ожидание повесит тест до таймаута. Чтение настроек
/// докручиваем кадром: иначе таймеры состояния заведутся после dispose.
AppState _state({bool unlocked = false}) {
  SharedPreferences.setMockInitialValues({});
  final state = AppState(onlineOverride: false);
  state.role = AppRole.staff;
  if (unlocked) state.unlockOrganizer(RaceProfile.defaultOrganizerPin);
  return state;
}

/// Убрать экран и только потом освободить состояние.
///
/// 4 секунды — не «на всякий случай»: состояние при старте ставит
/// `Future.delayed(3 s)` (возобновление трекера), и без прокрутки этого
/// времени тест падает с «A Timer is still pending».
Future<void> _finish(WidgetTester tester, AppState state) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 4));
  state.dispose();
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _pump(WidgetTester tester, Widget screen,
    {Size size = const Size(1080, 2220), double ratio = 3.0}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: screen));
  await tester.pump(const Duration(milliseconds: 200));
}

/// Высокий экран для длинных настроек: ListView строит только видимые
/// карточки, и проверка «кнопки нет» на непоказанной карточке ничего не значит.
const Size _kTall = Size(900, 7000);

void main() {
  group('Справочники (команды и КП)', () {
    testWidgets('Без PIN нет кнопок добавления и правки', (tester) async {
      final state = _state();
      await _pump(tester, DirectoriesScreen(state: state));

      expect(find.text('Только просмотр'), findsOneWidget);
      expect(find.text('Добавить команду'), findsNothing,
          reason: 'добавлять команды в поле нельзя');
      expect(find.text('Добавить КП'), findsNothing);
      await _finish(tester, state);
    });

    testWidgets('После PIN появляется добавление команды', (tester) async {
      final state = _state(unlocked: true);
      await _pump(tester, DirectoriesScreen(state: state));

      expect(find.text('Только просмотр'), findsNothing);
      expect(find.text('Добавить команду'), findsOneWidget);
      await tester.tap(find.text('КП'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Добавить КП'), findsOneWidget);
      await _finish(tester, state);
    });
  });

  group('Участники', () {
    testWidgets('Без PIN — только просмотр, без «Добавить»', (tester) async {
      final state = _state();
      await _pump(tester, PeopleScreen(state: state));

      expect(find.text('Только просмотр'), findsOneWidget);
      expect(find.text('Добавить'), findsNothing);
      expect(find.byIcon(Icons.delete_outline), findsNothing);
      await _finish(tester, state);
    });

    testWidgets('С PIN можно добавлять участников', (tester) async {
      final state = _state(unlocked: true);
      await _pump(tester, PeopleScreen(state: state));

      expect(find.text('Только просмотр'), findsNothing);
      expect(find.text('Добавить'), findsOneWidget);
      await _finish(tester, state);
    });
  });

  group('Настройки: режим гонки и рамки времени', () {
    testWidgets('Без PIN нет переключателей боевого режима и рамок',
        (tester) async {
      final state = _state();
      final updates = UpdateService();
      addTearDown(updates.dispose);
      await _pump(tester, SettingsScreen(state: state, updates: updates),
          size: _kTall, ratio: 1.0);

      expect(find.text('Режим гонки и рамки времени'), findsOneWidget);
      expect(find.text('Боевой режим'), findsNothing,
          reason: 'демо/боевой режим — решение штаба, а не поле');
      expect(find.text('Применять рамки времени'), findsNothing);
      expect(find.text('Авто-бэкап ведомости'), findsNothing);
      // Фамилия судьи нужна на любом телефоне — она остаётся.
      expect(find.text('Указать судью'), findsOneWidget);
      await _finish(tester, state);
    });

    testWidgets('С PIN переключатели на месте', (tester) async {
      final state = _state(unlocked: true);
      final updates = UpdateService();
      addTearDown(updates.dispose);
      await _pump(tester, SettingsScreen(state: state, updates: updates),
          size: _kTall, ratio: 1.0);

      expect(find.text('Режим гонки и рамки времени'), findsNothing);
      expect(find.text('Боевой режим'), findsOneWidget);
      expect(find.text('Авто-бэкап ведомости'), findsOneWidget);
      await _finish(tester, state);
    });
  });

  group('Штаб организатора', () {
    testWidgets('Закрыт без PIN: видны только «Ввести PIN»', (tester) async {
      final state = _state();
      await _pump(tester, OrganizerScreen(state: state));

      expect(find.text('Доступ только у организатора'), findsOneWidget);
      expect(find.text('Ввести PIN'), findsOneWidget);
      expect(find.text('Очистить журнал'), findsNothing);
      expect(find.text('Настройка гонки: название и PIN'), findsNothing);
      await _finish(tester, state);
    });

    testWidgets('Открыт после PIN: настройка, справочники, журнал', (tester) async {
      final state = _state(unlocked: true);
      await _pump(tester, OrganizerScreen(state: state));

      expect(find.text('Настройка гонки: название и PIN'), findsOneWidget);
      expect(find.text('Добавить или изменить команду/КП'), findsOneWidget);
      expect(find.text('Добавить и распределить участников'), findsOneWidget);
      expect(find.text('Очистить журнал'), findsOneWidget);
      expect(find.text('Сбросить команды и КП к официальным'), findsOneWidget);
      await _finish(tester, state);
    });

    testWidgets('Блокировка закрывает штаб снова', (tester) async {
      final state = _state(unlocked: true);
      state.lockOrganizer();
      await _pump(tester, OrganizerScreen(state: state));

      expect(find.text('Доступ только у организатора'), findsOneWidget);
      await _finish(tester, state);
    });
  });

  testWidgets('Неверный PIN не открывает штаб', (tester) async {
    final state = _state();
    expect(state.unlockOrganizer('0000'), isFalse);
    expect(state.organizerUnlocked, isFalse);
    await _finish(tester, state);
  });
}
