// PIN-коды судей: у каждого КП дистанции должен быть свой код, и вход по нему
// должен открывать именно этот КП.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/config.dart';
import 'package:toke_app/data/toke_data.dart';
import 'package:toke_app/models/models.dart';
import 'package:toke_app/state/app_state.dart';

void main() {
  test('PIN есть у всех 26 КП, коды не повторяются', () {
    final cps = TokeData.checkpoints;
    expect(cps.length, 26);
    for (final cp in cps) {
      expect(AppConfig.pinForCheckpoint(cp.id), isNot('—'),
          reason: 'у КП ${cp.id} ${cp.name} нет PIN');
    }
    final pins = AppConfig.cpPins.keys.toList();
    expect(pins.length, cps.length, reason: 'кодов больше или меньше, чем КП');
    expect(pins.toSet().length, pins.length, reason: 'есть повторяющиеся PIN');
    expect(AppConfig.cpPins.values.toSet().length, cps.length,
        reason: 'два PIN ведут на один КП');
  });

  test('PIN каждого КП открывает ровно свой КП', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    for (final cp in TokeData.checkpoints) {
      final pin = AppConfig.pinForCheckpoint(cp.id);
      expect(state.loginAs(AppRole.judge, pin), completion(isNull),
          reason: 'PIN $pin не принимается');
      await Future<void>.delayed(Duration.zero);
      expect(state.judgeCpId, cp.id,
          reason: 'PIN $pin должен открывать КП ${cp.id} (${cp.name})');
    }

    // Мастер-PIN открывает всех, без привязки к КП.
    expect(await state.loginAs(AppRole.judge, AppConfig.masterJudgePin), isNull);
    expect(state.judgeCpId, isNull);

    // Мусорный PIN — отказ.
    expect(await state.loginAs(AppRole.judge, '0000'), isNotNull);
    state.dispose();
  });
}
