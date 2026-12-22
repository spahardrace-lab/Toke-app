// Трекер: случайное касание не должно остановить запись,
// а пауза не должна теряться при перезапуске приложения.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/screens/rider_screen.dart';
import 'package:toke_app/state/app_state.dart';

void main() {
  testWidgets('Короткое касание «Остановить трекер» не останавливает запись',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'toke_rider_on': true,
      'toke_rider_team': 'severyane',
      'toke_rider_member': 0,
    });
    final state = AppState(onlineOverride: false);
    state.riderTracking = true; // трекер «пишет»
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: RiderScreen(state: state)),
    ));
    await tester.pump(const Duration(milliseconds: 300));

    // Кнопка на панели внизу — с подсказкой про удержание.
    // На экране две такие подписи (SOS вверху и стоп трекера внизу) —
    // берём именно кнопку трекера, она последняя в дереве.
    final stop = find.textContaining('удерживать 2 с').last;
    expect(stop, findsOneWidget);

    await tester.tap(stop);
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.riderTracking, isTrue,
        reason: 'после короткого касания запись обязана продолжаться');

    // А удержание 2 секунды — останавливает (ставит на паузу).
    final gesture = await tester.startGesture(tester.getCenter(stop));
    // анимацию ведёт ticker: без pumpAndSettle время не идёт
    await tester.pumpAndSettle(const Duration(milliseconds: 2300));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.riderTracking, isFalse);
    expect(state.riderPaused, isTrue);

    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  test('Пауза выживает перезапуск приложения и не снимается сама', () async {
    SharedPreferences.setMockInitialValues({});
    final s1 = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    s1.riderTeamId = 'severyane';
    s1.riderImei = '123';
    await s1.pauseRiderTracking();
    s1.dispose();

    final s2 = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(s2.riderPaused, isTrue);
    final resumed = await s2.resumeRiderIfNeeded();
    expect(resumed, isNull, reason: 'на паузе авто-возобновления быть не должно');
    expect(s2.riderTracking, isFalse);
    s2.dispose();
  });
}
