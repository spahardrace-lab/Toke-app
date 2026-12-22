// Пункты меню «⋮» на узком экране (как на телефоне штаба, compact):
// должны реально открывать «Старт команд» и «Участники гонки».
// Раньше проверялось только, что пункты видны, — не то, что по ним
// происходит переход.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/main.dart';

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

const masterStaff = {
  'toke_role_v1': 'staff',
  'toke_remember_login': true,
  'toke_master_device': true,
  'toke_master_prompt_done': true,
};

void main() {
  testWidgets('Узкий экран: «Старт команд» из меню «⋮» открывается',
      (tester) async {
    // Телефон: 720×1560 при DPR 2 → 360 логических — compact, как у пользователя.
    tester.view.physicalSize = const Size(720, 1560);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    await _boot(tester, masterStaff);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Старт команд'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull,
        reason: 'переход на «Старт команд» не должен падать');
    expect(find.text('Старт команд'), findsWidgets,
        reason: 'должен открыться экран «Старт команд»');
    await _shutdown(tester);
  });

  testWidgets('Узкий экран: «Участники гонки» из меню «⋮» открывается',
      (tester) async {
    tester.view.physicalSize = const Size(720, 1560);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    await _boot(tester, masterStaff);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Участники гонки'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull,
        reason: 'переход на «Участники гонки» не должен падать');
    expect(find.text('Участники гонки'), findsWidgets,
        reason: 'должен открыться экран «Участники гонки»');
    await _shutdown(tester);
  });
}
