// Время: почему журнал показывал «03.03 19:40» вместо реального,
// и что происходит, если часы телефона сбиты.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/state/app_state.dart';

Future<AppState> _state({Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues({...prefs});
  final state = AppState(onlineOverride: false);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  return state;
}

void main() {
  test('В боевом режиме метка журнала — реальное МСК, а не виртуальные часы',
      () async {
    final state = await _state();
    state.liveMode = true;
    // clockLabel — виртуальные часы демо: 03.03 19:40.
    expect(state.clockLabel, startsWith('03.03 19:40'));
    // logStamp — то, что попадает в журнал: реальное московское время.
    expect(state.logStamp, isNot(startsWith('03.03 19:40')));
    final now = DateTime.now().toUtc().add(const Duration(hours: 3));
    expect(
        state.logStamp,
        startsWith('${now.day.toString().padLeft(2, '0')}.'
            '${now.month.toString().padLeft(2, '0')} '));
    state.dispose();
  });

  test('В демо-режиме журнал по-прежнему пишет виртуальное время', () async {
    final state = await _state();
    state.liveMode = false;
    expect(state.logStamp, state.clockLabel);
    state.dispose();
  });

  test('Добавление команды пишет в журнал реальное время, а не 03.03', () async {
    final state = await _state();
    state.liveMode = true;
    await state.addTeam(name: 'Проверка времени');
    expect(state.logEntries.first, contains('добавлена команда'));
    expect(state.logEntries.first, isNot(contains('03.03')));
    state.dispose();
  });

  test('Журнал не копит одинаковые строки подряд', () async {
    final state = await _state();
    state.liveMode = true;
    await state.addTeam(name: 'Раз');
    final before = state.logEntries.length;
    // Тот же справочник выгружаем ещё дважды — новых строк быть не должно.
    await state.pushDirectories(quiet: true);
    await state.pushDirectories(quiet: true);
    expect(state.logEntries.length, before,
        reason: 'тихая выгрузка справочника не должна засорять журнал');
    state.dispose();
  });

  test('Старый мусор из памяти телефона вычищается при загрузке', () async {
    SharedPreferences.setMockInitialValues({
      'toke_log_v2':
          '["03.03 19:40 — Справочники загружены ✅ (8 команд, 26 КП)",'
              '"03.03 19:40 — Справочники загружены ✅ (8 команд, 26 КП)",'
              '"03.03 19:40 — Справочники загружены ✅ (8 команд, 26 КП)",'
              '"14.12 14:31 — Ginger Jet: приход на КП ЯЛГУБА"]',
    });
    final state = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(state.logEntries.where((l) => l.contains('Справочники загружены')),
        isEmpty);
    expect(state.logEntries.single, contains('приход на КП ЯЛГУБА'));
    state.dispose();
  });

  test('Расхождение часов телефона с сервером подтягивается по заголовку Date',
      () async {
    final state = await _state();
    // Заголовок Date — RFC 1123. Ставим сервер на 20 минут впереди «сейчас».
    final serverNow = DateTime.now().toUtc().add(const Duration(minutes: 20));
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    String two(int v) => v.toString().padLeft(2, '0');
    final header = '${days[serverNow.weekday - 1]}, '
        '${two(serverNow.day)} ${months[serverNow.month - 1]} '
        '${serverNow.year} ${two(serverNow.hour)}:${two(serverNow.minute)}:'
        '${two(serverNow.second)} GMT';

    state.applyServerTimeHeaderForTest(header);

    // Часы телефона «спешат» на 20 минут → приложение должно их отставать.
    expect(state.clockSkewSeconds, isNotNull);
    expect(state.clockSkewSeconds!.abs(), greaterThan(600));
    expect(state.clockSkewWarning, contains('серверу'));
    // И moscowNow сдвинут в сторону сервера.
    final moscow = state.moscowNow;
    final naive = DateTime.now().toUtc().add(const Duration(hours: 3));
    expect(moscow.isBefore(naive), isTrue);
    state.dispose();
  });

  test('Мусорный заголовок Date (не таймзона) не ломает время', () async {
    final state = await _state();
    state.applyServerTimeHeaderForTest('not a date at all');
    expect(state.clockSkewSeconds, isNull);
    expect(state.clockSkewWarning, isEmpty);
    state.dispose();
  });
}
