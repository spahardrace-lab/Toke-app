// Тесты TOKE: сборка виджет-дерева, сохранение километража, вход по ролям.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:toke_app/config.dart';
import 'package:toke_app/main.dart';
import 'package:toke_app/state/app_state.dart';

void main() {
  setUp(() {
    // Чистое «устройство» перед каждым тестом.
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Приложение стартует: сначала загрузка, затем экран входа',
      (tester) async {
    await tester.pumpWidget(const TokeApp());
    // Настройки телефона читаются асинхронно — сначала индикатор загрузки.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('ТОКЕ-2026'), findsOneWidget);
    expect(find.text('Выберите роль устройства'), findsOneWidget);
    // Роль «зритель» помечена как вход без пароля.
    expect(find.text('без пароля'), findsOneWidget);
    // Снимаем дерево: иначе периодические таймеры останутся висеть в тесте.
    await tester.pumpWidget(const SizedBox());
  });

  test('Настройки телефона читаются: экран входа нужен, когда вход не запомнен',
      () async {
    final state = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(state.ready, isTrue);
    expect(state.needsLogin, isTrue);
    state.dispose();
  });

  test('Зритель входит без пароля, гонщик — только со своим паролем', () async {
    final state = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(await state.loginAs(AppRole.spectator, ''), isNull);
    expect(state.role, AppRole.spectator);
    expect(await state.loginAs(AppRole.rider, 'неверный'), isNotNull);
    expect(await state.loginAs(AppRole.rider, AppConfig.riderPassword), isNull);
    expect(state.role, AppRole.rider);
    state.dispose();
  });

  test('Судья по PIN своего КП получает именно этот КП', () async {
    final state = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(await state.loginAs(AppRole.judge, '1010'), isNull);
    expect(state.judgeCpId, AppConfig.cpPins['1010']);
    state.dispose();
  });

  test('Пароль и PIN не хранятся на устройстве', () async {
    final state = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await state.loginAs(AppRole.rider, AppConfig.riderPassword);
    await state.markLoggedIn(remember: true);
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys()) {
      final value = prefs.get(key).toString();
      expect(value, isNot(equals(AppConfig.riderPassword)), reason: key);
      expect(value, isNot(equals(AppConfig.masterJudgePin)), reason: key);
      expect(value, isNot(equals(AppConfig.staffPassword)), reason: key);
    }
    // Сессия и роль — сохраняются.
    expect(prefs.getString('toke_role_v1'), 'rider');
    state.dispose();
  });

  test('GPS-километраж накапливается и сохраняется между запусками', () async {
    final state = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final team = state.teams.first;
    await state.loadRiderOdometer(teamId: team.id, memberIndex: 0);
    expect(state.riderDistanceKm, 0);

    // Две точки примерно в 1 км друг от друга, в пределах 3 минут.
    // 60 с было бы 360 км/ч — фильтр выбросов (gps_filter) такую точку
    // отбраковал бы как «звезду»; 120 с = 30 км/ч, правдоподобно.
    final t0 = DateTime.now().toUtc();
    await state.addRiderFixForTest(
        teamId: team.id, memberIndex: 0, lat: 61.7800, lng: 34.3500, at: t0);
    final km1 = state.riderDistanceKm;
    await state.addRiderFixForTest(
        teamId: team.id,
        memberIndex: 0,
        lat: 61.7890,
        lng: 34.3500,
        at: t0.add(const Duration(seconds: 120)));
    final km2 = state.riderDistanceKm;
    expect(km2, greaterThan(km1), reason: 'километраж должен расти');
    expect(km2, closeTo(1.0, 0.2));

    // «Перезапуск приложения»: новый AppState должен прочитать тот же одометр.
    final state2 = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await state2.loadRiderOdometer(teamId: team.id, memberIndex: 0);
    expect(state2.riderDistanceKm, closeTo(km2, 0.001));
    state.dispose();
    state2.dispose();
  });

}
