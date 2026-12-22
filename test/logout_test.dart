// Выход и смена роли: на мастер-телефоне штаба кнопки есть и работают,
// на остальных телефонах роли нет — роль закреплена, кнопок «Роль»/«Выход»
// в шапке тоже нет (требование: менять роль может только один человек).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/main.dart';

/// Гасим приложение и все его таймеры, иначе тест падает на «Timer pending».
Future<void> _shutdown(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}

Future<void> _boot(WidgetTester tester, Map<String, Object> prefs) async {
  SharedPreferences.setMockInitialValues(prefs);
  await tester.pumpWidget(const TokeApp());
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(seconds: 1));
}

/// Телефон штаба: выбор роли виден (кнопка «Сменить роль» в шапке).
const masterStaff = {
  'toke_role_v1': 'staff',
  'toke_remember_login': true,
  'toke_master_device': true,
  'toke_master_prompt_done': true,
};

void main() {
  testWidgets('Мастер-телефон: вход открывает интерфейс и показывает роль с выходом',
      (tester) async {
    await _boot(tester, masterStaff);
    expect(find.text('Выберите роль устройства'), findsNothing);
    expect(find.text('Сменить роль'), findsOneWidget); // кнопка в шапке
    expect(find.text('Выход'), findsOneWidget); // кнопка выхода в шапке
    await _shutdown(tester);
  });

  testWidgets('Мастер-телефон: кнопка «Роль» открывает выбор роли',
      (tester) async {
    await _boot(tester, masterStaff);
    await tester.tap(find.text('Сменить роль'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Выберите роль устройства'), findsOneWidget);
    // Вход в другую роль проходит без перезапуска приложения.
    await tester.tap(find.text('Гонщик'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField), '2026');
    await tester.tap(find.text('Войти'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Выберите роль устройства'), findsNothing);
    expect(find.text('Запустить GPS-трекер'), findsOneWidget);
    await _shutdown(tester);
  });

  testWidgets('Мастер-телефон: «Выход» спрашивает подтверждение',
      (tester) async {
    await _boot(tester, masterStaff);
    await tester.tap(find.text('Выход'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Выйти из приложения?'), findsOneWidget);
    // Подтверждение ведёт на экран входа.
    await tester.tap(find.text('Выйти'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(seconds: 1));
    // Роль закреплена — на телефоне гонщика/судьи показывается вход по паролю,
    // а не список ролей: так задумано (выбор роли — только у мастера).
    expect(find.text('Роль'), findsNothing);
    await _shutdown(tester);
  });

  testWidgets('Телефон гонщика: роли не выбираются, кнопок «Роль»/«Выход» нет',
      (tester) async {
    await _boot(tester, {
      'toke_role_v1': 'rider',
      'toke_remember_login': true,
      'toke_pinned_role': 'rider',
    });
    expect(find.text('Роль'), findsNothing);
    expect(find.text('Выход'), findsNothing);
    // Сразу рабочий экран гонщика: вкладки «Трекер», «Карта», «Команда».
    expect(find.text('Трекер'), findsOneWidget);
    expect(find.text('Команда'), findsOneWidget);
    await _shutdown(tester);
  });

  testWidgets('Закреплённая роль — подсказка, а не запрет: есть «Другая роль»',
      (tester) async {
    // Раньше отсюда нельзя было уйти в другую роль вообще: только пароль
    // прежней роли, без выбора. Теперь одна кнопка возвращает список ролей.
    await _boot(tester, {
      'toke_pinned_role': 'judge',
      'toke_role_v1': 'judge',
      'toke_remember_login': false,
    });
    expect(find.text('Выберите роль устройства'), findsNothing);
    expect(find.text('Другая роль'), findsOneWidget);
    await tester.tap(find.text('Другая роль'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Выберите роль устройства'), findsOneWidget);
    expect(find.text('Гонщик'), findsOneWidget);
    expect(find.text('Штаб'), findsOneWidget);
    await _shutdown(tester);
  });

  testWidgets('Телефон штаба без мастер-флага всё равно может сменить роль',
      (tester) async {
    // Раньше кнопка зависела от неявного «мастер-телефона», который никто
    // не включал — и кнопки не было. Теперь её видит любой телефон штаба.
    await _boot(tester, {
      'toke_role_v1': 'staff',
      'toke_remember_login': true,
      'toke_master_prompt_done': true,
    });
    expect(find.text('Сменить роль'), findsOneWidget);
    expect(find.text('Выход'), findsOneWidget);
    await _shutdown(tester);
  });

  testWidgets('Телефон гонщика: выход в меню «⋮», чтобы не было тупика',
      (tester) async {
    await _boot(tester, {
      'toke_role_v1': 'rider',
      'toke_remember_login': true,
    });
    // Случайно не выйдешь (кнопки в шапке нет), но и тупика нет:
    // «⋮» → «Сменить роль» возвращает к выбору роли.
    expect(find.text('Сменить роль'), findsNothing);
    expect(find.text('Выход'), findsNothing);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, 'Сменить роль'));
    await tester.pumpAndSettle();
    expect(find.text('Выберите роль устройства'), findsOneWidget);
    // И роль правда расфиксирована — иначе выбор роли был бы бесполезен.
    await tester.tap(find.text('Штаб'));
    await tester.pumpAndSettle();
    // Пароль штаба в этой сборке — мастер-PIN 2025.
    await tester.enterText(find.byType(TextField), '2025');
    await tester.tap(find.text('Войти'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    // Вошли в штаб: видна кнопка смены роли, а не экран гонщика.
    expect(find.text('Сменить роль'), findsOneWidget);
    await _shutdown(tester);
  });

  testWidgets('Первый вход штаба: спрашиваем «Это телефон штаба?»', (tester) async {
    await _boot(tester, {
      'toke_role_v1': 'staff',
      'toke_remember_login': true,
    });
    // Вопрос задаётся один раз — иначе роль навсегда остаётся непонятной,
    // и кнопки смены роли на телефоне штаба не было вовсе.
    expect(find.text('Это телефон штаба?'), findsOneWidget);
    await tester.tap(find.text('Да, телефон штаба'));
    // Окно закрывается анимацией: кадр за кадром, иначе оно всё ещё на экране.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Это телефон штаба?'), findsNothing);
    expect(find.text('Сменить роль'), findsOneWidget);
    await _shutdown(tester);
  });

  testWidgets('Узкий экран телефона: шапка не переполняется, роль видна',
      (tester) async {
    // Реальный телефон — 360×740. Раньше кнопки с подписями вылезали за край
    // (RenderFlex overflow), и «смены роли» не было видно.
    tester.view.physicalSize = const Size(1080, 2220);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await _boot(tester, {
      'toke_role_v1': 'staff',
      'toke_remember_login': true,
      'toke_master_prompt_done': true,
    });

    expect(tester.takeException(), isNull);
    expect(find.text('Сменить роль'), findsOneWidget);
    // «Выход» и «Старт/Участники» уехали в меню «⋮», но остались доступны.
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('Выход'), findsOneWidget);
    expect(find.text('Старт команд'), findsOneWidget);
    await _shutdown(tester);
  });
}
