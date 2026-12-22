// Полоса состояния связи: судья без внешних уведомлений должен видеть,
// что связь пропала (события копятся), сколько ждёт отправки и что
// связь вернулась. Внешних каналов (телеграм/SMS) нет — это единственный
// контур, поэтому он покрыт тестами.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/state/app_state.dart';
import 'package:toke_app/widgets/connection_banner.dart';

void main() {
  /// Состояние без сетевых побочных эффектов.
  ///
  /// Конструктор с online:false не запускает опрос и очередь. Флаг
  /// «онлайн» включаем ТОЛЬКО после того, как конструкторская загрузка
  /// (`_loadLocal`) дошла до конца: иначе она увидит новый флаг и пойдёт
  /// в сеть — ответ базы перевернёт netOk и сломает проверку.
  Future<AppState> makeLoadedState(
    WidgetTester tester, {
    required bool online,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState(onlineOverride: false);
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ConnectionBanner(state: s))));
    for (var i = 0; i < 10 && !s.ready; i++) {
      await tester.pump();
    }
    expect(s.ready, isTrue,
        reason: 'конструкторская загрузка должна отработать за pump-ы');
    s.onlineOverride = online;
    return s;
  }

  /// Перерисовать баннер после ручной правки состояния.
  Future<void> rebuild(WidgetTester tester, AppState s) async {
    s.notifyListeners();
    await tester.pump();
  }

  /// Гасит отложенные таймеры конструктора (проверка старта через 3 с)
  /// и таймер зелёной плашки, чтобы testWidgets не упал на «timer pending».
  Future<void> settle(WidgetTester tester, AppState s) async {
    await tester.pump(const Duration(seconds: 5));
    s.dispose();
    await tester.pump();
  }

  testWidgets('нет связи — красная плашка со счётчиком очереди',
      (tester) async {
    final s = await makeLoadedState(tester, online: true);
    s.netOk = false;
    s.pendingQueue.addAll([
      {'kind': 6},
      {'kind': 6},
      {'kind': 6},
    ]);
    await rebuild(tester, s);

    expect(find.text('НЕТ СВЯЗИ С БАЗОЙ'), findsOneWidget);
    expect(find.textContaining('(3)'), findsOneWidget);

    await settle(tester, s);
  });

  testWidgets('связь есть и очередь пуста — плашки нет', (tester) async {
    final s = await makeLoadedState(tester, online: true);
    await rebuild(tester, s);

    expect(find.text('НЕТ СВЯЗИ С БАЗОЙ'), findsNothing);
    expect(find.textContaining('Отправк'), findsNothing);
    expect(find.textContaining('отправк'), findsNothing);

    await settle(tester, s);
  });

  testWidgets('связь есть, события ждут отправки — жёлтая плашка',
      (tester) async {
    final s = await makeLoadedState(tester, online: true);
    s.pendingQueue.addAll([
      {'kind': 6},
      {'kind': 6},
    ]);
    await rebuild(tester, s);

    expect(find.text('Ожидают отправки: 2'), findsOneWidget);
    expect(find.text('НЕТ СВЯЗИ С БАЗОЙ'), findsNothing);

    await settle(tester, s);
  });

  testWidgets('офлайн-сборка — плашки нет, даже если сеть мертва',
      (tester) async {
    final s = await makeLoadedState(tester, online: false);
    s.netOk = false;
    s.pendingQueue.add({'kind': 6});
    await rebuild(tester, s);

    expect(find.byType(ConnectionBanner), findsOneWidget);
    expect(find.text('НЕТ СВЯЗИ С БАЗОЙ'), findsNothing);

    await settle(tester, s);
  });

  testWidgets('после восстановления — зелёное подтверждение, гаснет само',
      (tester) async {
    final s = await makeLoadedState(tester, online: true);
    s.netRestoredAt = DateTime.now();
    await rebuild(tester, s);

    expect(find.text('Связь восстановлена'), findsOneWidget);

    // Через 4 секунды (таймер FakeAsync) плашка гаснет сама.
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Связь восстановлена'), findsNothing);

    await settle(tester, s);
  });
}
