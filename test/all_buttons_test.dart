// Тапаем все кнопки на всех вкладках всех ролей — как пользователь,
// который проверяет каждую. Любое исключение из нажатия роняет тест
// с именем кнопки (так был пойман баг «пункты меню ⋮ не работают»:
// Navigator.of(context) брал контекст без Navigator).
//
// Платформенные MissingPluginException / PlatformException в тестовой
// среде не считаются поломкой: на телефоне эти плагины есть, в тестах —
// нет. Диалоги и шторки закрываем, не подтверждая («Выйти» не жмём —
// выход отдельно проверен в logout_test).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/main.dart';
import 'package:toke_app/screens/login_screen.dart';

bool _isTappableKind(String kind, Widget w) => switch (kind) {
      'IconButton' => w is IconButton && w.onPressed != null,
      'TextButton' => w is TextButton && w.onPressed != null,
      'ElevatedButton' => w is ElevatedButton && w.onPressed != null,
      'OutlinedButton' => w is OutlinedButton && w.onPressed != null,
      'FilledButton' => w is FilledButton && w.onPressed != null,
      'меню' => w is PopupMenuButton,
      'Switch' => w is Switch && w.onChanged != null,
      'Checkbox' => w is Checkbox && w.onChanged != null,
      'Dropdown' => w is DropdownButton && w.onChanged != null,
      'строка' => w is ListTile && (w.onTap != null || w.onLongPress != null),
      'InkWell' => w is InkWell && w.onTap != null,
      'Жест' => w is GestureDetector && w.onTap != null,
      _ => false,
    };

const _kinds = [
  'IconButton',
  'TextButton',
  'ElevatedButton',
  'OutlinedButton',
  'FilledButton',
  'меню',
  'Switch',
  'Checkbox',
  'Dropdown',
  'строка',
  'InkWell',
  'Жест',
];

/// Кнопки, которые ВЫВОДЯТ из роли («Выход», «Сменить роль»). Их нажатие
/// проверяет отдельный logout_test; здесь их пропускаем, иначе после выхода
/// экран входа закрывает обход остальных вкладок.
const _exitLabels = <String>{'Сменить роль', 'Выход', 'Выйти'};

/// Подпись виджета: ищем первый осмысленный Text, спускаясь по child/label/
/// title и по детям Row/Column. Возвращает '' ничего не нашлось.
String _label(Widget w) {
  final out = <String>[];
  void walk(Object? node, int depth) {
    if (node == null || depth > 5 || out.isNotEmpty) return;
    if (node is Text) {
      final d = node.data?.trim();
      if (d != null && d.isNotEmpty) out.add(d);
      return;
    }
    if (node is IconButton) {
      final t = node.tooltip;
      if (t != null && t.isNotEmpty) out.add(t);
      return;
    }
    if (node is ListTile) {
      walk(node.title, depth + 1);
      return;
    }
    if (node is PopupMenuItem) {
      walk(node.child, depth + 1);
      return;
    }
    if (node is Flex) {
      for (final ch in node.children) {
        walk(ch, depth + 1);
        if (out.isNotEmpty) return;
      }
      return;
    }
    if (node is Widget) {
      Object? c;
      try {
        c = (node as dynamic).child;
      } catch (_) {}
      walk(c, depth + 1);
      if (out.isNotEmpty) return;
      Object? l;
      try {
        l = (node as dynamic).label;
      } catch (_) {}
      walk(l, depth + 1);
      if (out.isNotEmpty) return;
      Object? t;
      try {
        t = (node as dynamic).title;
      } catch (_) {}
      walk(t, depth + 1);
    }
  }

  walk(w, 0);
  return out.isEmpty ? '' : out.first;
}

Future<void> _boot(WidgetTester tester, Map<String, Object> prefs) async {
  SharedPreferences.setMockInitialValues(prefs);
  await tester.pumpWidget(const TokeApp());
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(seconds: 2));
}

Future<void> _check(WidgetTester tester, String where) async {
  final ex = tester.takeException();
  if (ex == null) return;
  if (ex is MissingPluginException || ex is PlatformException) return;
  fail('$where → $ex');
}

/// Успокоить снекбари и дать состояниям осесть.
Future<void> _settle(WidgetTester tester) async {
  try {
    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
        .clearSnackBars();
  } catch (_) {}
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 250));
}

/// Закрыть то, что открылось поверх (диалог, меню, экран, шторка).
Future<void> _popIfOpen(WidgetTester tester) async {
  final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
  if (!nav.canPop()) return;
  nav.pop();
  await _settle(tester);
}

Future<void> _tapMenuItems(WidgetTester tester,
    {required String where, required int depth}) async {
  var guard = 0;
  while (guard++ < 8) {
    final items = find.byWidgetPredicate((w) {
      if (w is! PopupMenuItem || !w.enabled) return false;
      final v = w.value;
      if (v == 'switch' || v == 'logout') return false;
      return !_exitLabels.contains(_label(w));
    });
    if (items.evaluate().isEmpty) break;
    final label = _label(tester.widget<Widget>(items.first));
    await tester.tap(items.first, warnIfMissed: false);
    await _settle(tester);
    await _check(tester, '$where · пункт меню «$label»');
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    if (nav.canPop()) {
      final overlayOpen = find
              .byWidgetPredicate((w) => w is PopupMenuItem || w is Dialog)
              .evaluate()
              .isNotEmpty ||
          find.byType(BottomSheet).evaluate().isNotEmpty;
      // Пункт открыл целый экран («Старт команд», «Участники») —
      // пройдём по его кнопкам, потом закроем.
      if (!overlayOpen && depth < 1) {
        await _tapScreenButtons(tester,
            where: '$where → «$label»', maxTaps: 30, depth: depth + 1);
      }
      await _popIfOpen(tester);
    }
  }
}

/// Попадает ли тап из центра f в кнопку выхода/смены роли (в т.ч. во
/// внутренний InkResponse самой кнопки или в кнопку под ней).
bool _tapWillExitRole(WidgetTester tester, Finder f) {
  try {
    final c = tester.getCenter(f);
    final btns =
        find.byWidgetPredicate((w) => _exitLabels.contains(_label(w)));
    for (final el in btns.evaluate()) {
      final r =
          tester.getRect(find.byElementPredicate((e) => identical(e, el)));
      if (r.contains(c)) return true;
    }
  } catch (_) {}
  return false;
}

Future<int> _tapScreenButtons(WidgetTester tester,
    {required String where, int maxTaps = 60, int depth = 0}) async {
  var taps = 0;
  for (final kind in _kinds) {
    var i = 0;
    while (taps < maxTaps) {
      final f = find.byElementPredicate((el) {
        if (!_isTappableKind(kind, el.widget)) return false;
        // Кнопки нижней навигации обходим отдельно — иначе они
        // переключают вкладку посреди разбора экрана.
        if (el.findAncestorWidgetOfExactType<NavigationBar>() != null) {
          return false;
        }
        return true;
      });
      final n = f.evaluate().length;
      if (i >= n) break;
      final w = tester.widget<Widget>(f.at(i));
      if (_exitLabels.contains(_label(w)) ||
          _tapWillExitRole(tester, f.at(i))) {
        i++;
        continue;
      }
      taps++;
      await tester.tap(f.at(i), warnIfMissed: false);
      await _settle(tester);
      await _check(tester, '$where · $kind «${_label(w)}»');
      if (w is PopupMenuButton) {
        await _tapMenuItems(tester, where: where, depth: depth);
      }
      await _popIfOpen(tester);
      i++;
    }
  }
  return taps;
}

Future<void> _runRole(
    WidgetTester tester, String role, Map<String, Object> prefs) async {
  await _boot(tester, prefs);
  await _check(tester, 'старт $role');
  final bar = find.byType(NavigationBar);
  if (bar.evaluate().isEmpty) return;
  final count = tester.widget<NavigationBar>(bar).destinations.length;
  var total = 0;
  for (var i = 0; i < count; i++) {
    // «Сменить роль»/«Выход» (правильная работа кнопок) уводят на экран
    // входа. Выход ещё доезжает асинхронно и стирает настройки, поэтому
    // сначала ждём его конца, потом перезапускаем роль и идём дальше.
    if (find.byType(LoginScreen).evaluate().isNotEmpty) {
      await tester.pump(const Duration(seconds: 2));
      await _boot(tester, prefs);
      await _check(tester, '$role: перезапуск после выхода');
    }
    final barNow = find.byType(NavigationBar);
    if (barNow.evaluate().isEmpty) break;
    final dest = find.byType(NavigationDestination).at(i);
    await tester.tap(dest, warnIfMissed: false);
    await _settle(tester);
    await _check(tester, '$role: вкладка ${i + 1}');
    final got = await _tapScreenButtons(tester, where: '$role · вкладка ${i + 1}');
    total += got;
    // ignore: avoid_print
    print('ТАПЫ $role · вкладка ${i + 1}: $got');
  }
  // ignore: avoid_print
  print('ИТОГ $role: нажато кнопок $total');
}

void main() {
  const roles = <String, Map<String, Object>>{
    'штаб': {
      'toke_role_v1': 'staff',
      'toke_remember_login': true,
      'toke_master_prompt_done': true,
    },
    'судья': {
      'toke_role_v1': 'judge',
      'toke_remember_login': true,
      'toke_judge_cp_id': 10,
    },
    'гонщик': {
      'toke_role_v1': 'rider',
      'toke_remember_login': true,
    },
    'зритель': {
      'toke_role_v1': 'spectator',
      'toke_remember_login': true,
    },
  };

  for (final entry in roles.entries) {
    testWidgets('Все кнопки роли ${entry.key}: нажатие без падений',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2220);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      await _runRole(tester, entry.key, entry.value);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    });
  }
}
