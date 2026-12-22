// Сквозная перепроверка: обходим все вкладки каждой роли на реальном размере
// телефона (360×740) и падаем, если где-то переполнение вёрстки или исключение.
// Такие ошибки не видны в коде, но именно они превращаются в «кнопка не
// нажимается / экран сломан».
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/main.dart';

Future<void> _boot(WidgetTester tester, Map<String, Object> prefs) async {
  SharedPreferences.setMockInitialValues(prefs);
  await tester.pumpWidget(const TokeApp());
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(seconds: 2));
}

Future<void> _walk(WidgetTester tester, String role) async {
  // Проходим по всем вкладкам нижней навигации.
  final bar = find.byType(NavigationBar);
  if (bar.evaluate().isEmpty) return;
  final count =
      tester.widget<NavigationBar>(bar).destinations.length;
  for (var i = 0; i < count; i++) {
    final dest = find.byType(NavigationDestination).at(i);
    await tester.tap(dest, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull,
        reason: '$role: вкладка ${i + 1} падает');
  }
}

void main() {
  for (final entry in {
    'staff': <String, Object>{
      'toke_role_v1': 'staff',
      'toke_remember_login': true,
      'toke_master_prompt_done': true,
    },
    'rider': <String, Object>{
      'toke_role_v1': 'rider',
      'toke_remember_login': true,
    },
    'judge': <String, Object>{
      'toke_role_v1': 'judge',
      'toke_remember_login': true,
      'toke_judge_cp_id': 10,
    },
    'spectator': <String, Object>{
      'toke_role_v1': 'spectator',
      'toke_remember_login': true,
    },
  }.entries) {
    testWidgets('Все вкладки ${entry.key}: без падений на телефоне 360×740',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2220);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      await _boot(tester, entry.value);
      expect(tester.takeException(), isNull, reason: 'старт ${entry.key}');
      await _walk(tester, entry.key);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    });
  }
}
