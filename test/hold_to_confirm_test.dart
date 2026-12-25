// Защитные кнопки: SOS и «Остановить трекер» должны срабатывать одинаково —
// только удержанием 2 секунды с набегающей шкалой.
//
// История: раньше стоп трекера был сделан через GestureDetector поверх
// обычной ElevatedButton. Жест проигрывал кнопке, шкала не начинала бежать,
// и трекер не останавливался вовсе («работает не корректно»).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/screens/rider_screen.dart';
import 'package:toke_app/state/app_state.dart';
import 'package:toke_app/widgets/hold_to_confirm.dart';

/// Кадры как на телефоне: шкала считается по кадрам, одним большим
/// pump(2s) анимация не доезжает до конца.
Future<void> _frames(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pumpButton(
  WidgetTester tester, {
  required Future<void> Function() onConfirmed,
  bool enabled = true,
  Duration duration = const Duration(seconds: 2),
}) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 320,
          child: HoldToConfirmButton(
            label: 'Остановить трекер • удерживать 2 с',
            icon: Icons.stop,
            color: Colors.red.shade800,
            enabled: enabled,
            duration: duration,
            onConfirmed: onConfirmed,
          ),
        ),
      ),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  testWidgets('Короткое касание не срабатывает', (tester) async {
    var fired = 0;
    await _pumpButton(tester, onConfirmed: () async => fired++);

    await tester.tap(find.byType(HoldToConfirmButton));
    await _frames(tester, 5);

    expect(fired, 0, reason: 'случайное касание не должно ничего запускать');
  });

  testWidgets('Удержание 2 секунды срабатывает и шкала набегает',
      (tester) async {
    var fired = 0;
    await _pumpButton(tester, onConfirmed: () async => fired++);

    final gesture =
        await tester.startGesture(tester.getCenter(find.byType(HoldToConfirmButton)));
    await _frames(tester, 5);
    // Пока держим — видно, что идёт удержание, а не просто нажатие.
    expect(find.textContaining('ДЕРЖИТЕ'), findsOneWidget);

    await _frames(tester, 20);
    await gesture.up();
    await _frames(tester, 2);

    expect(fired, 1, reason: 'удержание обязано сработать ровно один раз');
    expect(find.textContaining('ДЕРЖИТЕ'), findsNothing,
        reason: 'после срабатывания подпись возвращается в обычную');
  });

  testWidgets('Отпустили раньше — отмена, ничего не произошло', (tester) async {
    var fired = 0;
    await _pumpButton(tester, onConfirmed: () async => fired++);

    final gesture =
        await tester.startGesture(tester.getCenter(find.byType(HoldToConfirmButton)));
    await _frames(tester, 8); // ~0.8 с из 2 с
    await gesture.up();
    await _frames(tester, 25);

    expect(fired, 0, reason: 'недодержали — отмена');
  });

  testWidgets('Выключенная кнопка не срабатывает даже при удержании',
      (tester) async {
    var fired = 0;
    await _pumpButton(tester, enabled: false, onConfirmed: () async => fired++);

    final gesture =
        await tester.startGesture(tester.getCenter(find.byType(HoldToConfirmButton)));
    await _frames(tester, 25);
    await gesture.up();

    expect(fired, 0);
  });

  testWidgets('Стоп-кнопка трекера реально ставит запись на паузу',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'toke_rider_on': true,
      'toke_rider_team': 'severyane',
      'toke_rider_member': 0,
    });
    final state = AppState(onlineOverride: false);
    state.riderTracking = true;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: RiderScreen(state: state)),
    ));
    await tester.pump(const Duration(milliseconds: 300));

    expect(state.riderTracking, isTrue);
    final stop = find.byKey(const Key('stop-tracker'));
    expect(stop, findsOneWidget, reason: 'стоп трекера — полноценная кнопка');

    // Короткое касание — запись продолжается.
    await tester.tap(stop);
    await _frames(tester, 4);
    expect(state.riderTracking, isTrue);

    // Удержание — пауза.
    final gesture = await tester.startGesture(tester.getCenter(stop));
    await _frames(tester, 25);
    await gesture.up();
    await _frames(tester, 2);

    expect(state.riderTracking, isFalse, reason: 'удержание останавливает запись');
    expect(state.riderPaused, isTrue, reason: 'пауза не снимается сама');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    state.dispose();
  });
}
