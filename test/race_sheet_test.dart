// Ведомость: промежуточная на любом этапе и итоговая после закрытия финиша.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/data/race_sheet.dart';
import 'package:toke_app/models/models.dart';
import 'package:toke_app/state/app_state.dart';

Team _team(String id, int number, {String cat = 'mix'}) => Team(
      id: id,
      name: 'Команда $id',
      colorValue: 0xFF2A9D8F,
      progress: 0,
      startNumber: number,
      cat: cat,
    )..legacyMembers = 'Иванов Иван, Петров Пётр';

Visit _visit(int cpId, String arrival) =>
    Visit(cpId: cpId, arrival: arrival, departure: arrival);

void main() {
  test('Промежуточная ведомость считается на любом этапе', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    state.role = AppRole.staff;

    final a = _team('a', 1);
    final b = _team('b', 2);
    state.teams = [a, b];
    // Команда A дошла до 3-го КП, B — до 2-го.
    a.visits.addAll([
      _visit(state.checkpoints[0].id, '13.12 10:00:00'),
      _visit(state.checkpoints[1].id, '13.12 11:00:00'),
      _visit(state.checkpoints[2].id, '13.12 12:00:00'),
    ]);
    b.visits.addAll([
      _visit(state.checkpoints[0].id, '13.12 10:05:00'),
      _visit(state.checkpoints[1].id, '13.12 11:30:00'),
    ]);

    final builder = SheetBuilder(state);

    // Этап 2 (первые три КП): обе команды в зачёте, на первом месте A.
    final stage2 = builder.build(category: 'all', stageIndex: 2, forceFinal: false);
    expect(stage2.kind, SheetKind.interim);
    expect(stage2.rows.length, 2);
    expect(stage2.rows.first.team.id, 'a');
    expect(stage2.rows.first.km, state.checkpoints[2].km);
    expect(stage2.rows[1].missing, isNotEmpty); // у B 3-й КП не взят

    // Этап 12 — тоже промежуточная, а не «нет данных».
    final stage12 =
        builder.build(category: 'all', stageIndex: 12, forceFinal: false);
    expect(stage12.kind, SheetKind.interim);
    expect(stage12.stageKm, state.checkpoints[12].km);
    expect(stage12.rows.length, 2);

    state.dispose();
  });

  test('Итоговая недоступна, пока не все на финише', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final a = _team('a', 1);
    final b = _team('b', 2);
    state.teams = [a, b];
    a.status = 'Финиш ✅';
    final last = state.checkpoints.length - 1;
    final sheet =
        SheetBuilder(state).build(category: 'all', stageIndex: last, forceFinal: true);

    expect(sheet.closed, isFalse);
    expect(sheet.kind, SheetKind.interim, reason: 'B ещё на дистанции');
    expect(sheet.notes.join(' '), contains('не все команды'));
    state.dispose();
  });

  test('После финиша всех команд ведомость итоговая и по времени', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final last = state.checkpoints.length - 1;
    final finishCp = state.checkpoints[last].id;

    final slow = _team('slow', 1);
    final fast = _team('fast', 2);
    state.teams = [slow, fast];

    // Обе финишировали; fast прошла быстрее.
    state.teamStartTimes['slow'] = DateTime.utc(2026, 12, 13, 7, 0);
    state.teamStartTimes['fast'] = DateTime.utc(2026, 12, 13, 7, 0);
    slow.status = 'Финиш ✅';
    fast.status = 'Финиш ✅';
    // Старт 07:00 UTC = 10:00 МСК; отметки — подписи МСК.
    slow.visits.add(_visit(finishCp, '14.12 04:00:00')); // 18 ч от старта 10:00 МСК
    fast.visits.add(_visit(finishCp, '13.12 19:30:00')); // 9 ч 30 мин

    final sheet =
        SheetBuilder(state).build(category: 'all', stageIndex: last, forceFinal: true);

    expect(sheet.closed, isTrue);
    expect(sheet.kind, SheetKind.final_);
    expect(sheet.rows.first.team.id, 'fast', reason: 'быстрее — выше');
    expect(sheet.rows.first.elapsedLabel, '09:30');
    expect(sheet.rows[1].elapsedLabel, '18:00');
    state.dispose();
  });

  test('Время разбирается из подписи и переживает Новый год', () {
    final start = DateTime.utc(2026, 12, 31, 20, 0);
    final finish = SheetBuilder.parseStamp('01.01 04:30:00', around: start);
    expect(finish, isNotNull);
    expect(finish!.year, 2027);
    expect(finish.difference(start), const Duration(hours: 8, minutes: 30));
  });

  test('Сход не поднимается в таблице выше дошедших', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final out = _team('out', 1);
    final alive = _team('alive', 2);
    state.teams = [out, alive];
    // Сход на 5-м КП, но у него отметка далеко вперёд по индексу — не важно.
    out.withdrawalCpId = state.checkpoints[5].id;
    out.progress = 12;
    alive.visits.add(_visit(state.checkpoints[6].id, '13.12 15:00:00'));

    final sheet =
        SheetBuilder(state).build(category: 'all', stageIndex: 10, forceFinal: false);
    // Сход считается по сохранённому КП (5-й), а не по прогрессу 12.
    final outRow = sheet.rows.firstWhere((r) => r.team.id == 'out');
    expect(outRow.km, state.checkpoints[5].km);
    expect(outRow.status, contains('Сход'));
    state.dispose();
  });
}
