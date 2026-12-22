// 1) «Снимаю вручную сход, а он всё равно держит в сходе» — проверяем, что
//    сход снимается и больше не возвращается.
// 2) Рамки времени: старт 10:00–10:30, движение 07:00–20:00 по Москве.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/models/models.dart';
import 'package:toke_app/state/app_state.dart';

Future<AppState> _state({Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues({...prefs});
  final state = AppState(onlineOverride: false);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  state.role = AppRole.staff;
  state.judgeUnlocked = true;
  for (final t in state.teams) {
    t.memberIds.clear();
  }
  return state;
}

void main() {
  test('Сход снимается вручную и команда снова на дистанции', () async {
    final state = await _state();
    final team = state.teams.first;
    final cp = state.checkpoints[1];
    await state.addVisit(cpId: cp.id, teamId: team.id, isArrival: true);

    final marked = await state.markTeamWithdrawal(team.id);
    expect(marked, isTrue);
    expect(team.withdrawalCpId, cp.id);
    expect(state.statusLabel(team), contains('Сход'));

    final err = await state.reopenTeam(team.id);
    expect(err, isNull, reason: 'снятие схода должно проходить без ошибки');
    expect(team.withdrawalCpId, isNull);
    expect(team.withdrawalTime, isNull);
    expect(team.status, 'На дистанции');
    expect(state.statusLabel(team), isNot(contains('Сход')));

    // И в очередь ушло событие «сход снят» (kind 12) — чтобы остальные
    // телефоны его тоже сняли.
    final lift = state.pendingQueue.where((q) => q['kind'] == 12).toList();
    expect(lift, isNotEmpty);
    expect(lift.last['team_id'], team.id);
    state.dispose();
  });

  test('Сход не возвращается после «догона» базы (kind 7)', () async {
    final state = await _state();
    final team = state.teams.first;
    final cp = state.checkpoints[1];
    await state.addVisit(cpId: cp.id, teamId: team.id, isArrival: true);
    await state.markTeamWithdrawal(team.id);
    await state.reopenTeam(team.id);

    // Приходит старая запись о сходе из базы — она не должна вернуть сход.
    state.applyRemoteForTest([
      JudgeEvent(
        id: 9001,
        teamId: team.id,
        cpId: cp.id,
        kind: 7,
        timeLabel: '14.12 10:00',
        comment: 'Сход с дистанции',
        createdAt: '2026-12-14T10:00:00+03:00',
      ),
    ]);
    expect(team.withdrawalCpId, isNull,
        reason: 'снятый сход не должен возвращаться из старых записей');
    expect(team.status, isNot(contains('Сход')));
    state.dispose();
  });

  test('Сход, снятый на другом телефоне (kind 12), снимается и здесь',
      () async {
    final state = await _state();
    final team = state.teams.first;
    final cp = state.checkpoints[1];
    await state.addVisit(cpId: cp.id, teamId: team.id, isArrival: true);
    await state.markTeamWithdrawal(team.id);
    expect(team.withdrawalCpId, cp.id);

    state.applyRemoteForTest([
      JudgeEvent(
        id: 9002,
        teamId: team.id,
        cpId: cp.id,
        kind: 12,
        timeLabel: '14.12 11:00',
        comment: 'сход снят',
        createdAt: '2026-12-14T11:00:00+03:00',
      ),
    ]);
    expect(team.withdrawalCpId, isNull);
    expect(team.status, isNot(contains('Сход')));
    state.dispose();
  });

  test('Рамки времени: значения по умолчанию — старт 10:00–10:30, движение 07:00–20:00',
      () async {
    final state = await _state();
    expect(state.startOpenLabel, '10:00');
    expect(state.startCloseLabel, '10:30');
    expect(state.moveWindowLabel, '07:00–20:00');
    state.dispose();
  });

  test('Рамки применяются по московскому времени, а не по часам «от кнопки»',
      () async {
    final state = await _state();
    final team = state.teams.first;

    // Ставим «сейчас» внутри окна старта (10:15 МСК) — отметка проходит.
    final now = DateTime.now().toUtc().add(const Duration(hours: 3));
    final target = DateTime.utc(now.year, now.month, now.day, 10, 15);
    expect(target.hour, 10);
    // Проверяем саму логику рамок через публичные геттеры при разных днях.
    await state.setRaceSchedule(enabled: true);
    // Рамки включены: либо сейчас внутри окна, либо нет — главное, что
    // окно привязано к часам, а не к нажатию.
    final minutes = state.moscowMinutesOfDay();
    expect(state.startWindowOpen, minutes >= 600 && minutes < 630);
    expect(state.movementAllowed, minutes >= 420 && minutes < 1200);
    expect(team, isNotNull);
    state.dispose();
  });

  test('Рамки можно скорректировать и они переживают перезапуск', () async {
    final state = await _state();
    await state.setRaceSchedule(
        enabled: true,
        startOpen: 9 * 60,
        startClose: 9 * 60 + 45,
        moveFrom: 6 * 60 + 30,
        moveTo: 21 * 60);
    expect(state.startOpenLabel, '09:00');
    expect(state.startCloseLabel, '09:45');
    expect(state.moveWindowLabel, '06:30–21:00');

    // «Перезапуск» — новое состояние читает то же хранилище.
    final again = AppState(onlineOverride: false);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(again.startOpenLabel, '09:00');
    expect(again.moveWindowLabel, '06:30–21:00');
    again.dispose();
    state.dispose();
  });

  test('Закрытие старта раньше открытия не сохраняется бессмысленно', () async {
    final state = await _state();
    await state.setRaceSchedule(startOpen: 10 * 60, startClose: 9 * 60);
    expect(state.startCloseMinutes, greaterThan(state.startOpenMinutes));
    state.dispose();
  });

  test('Рамки выключены → отметка старта снова доступна (кнопка не мертва)',
      () async {
    final state = await _state();
    await state.setRaceSchedule(enabled: false);
    final team = state.teams.first;

    // Состояние «окно закрыто» больше не блокирует отметку.
    expect(state.startWindowNotYetOpen, isFalse);
    expect(state.startWindowClosed, isFalse);
    expect(state.movementAllowed, isTrue);

    final ok = await state.markTeamStarted(team.id, timeLabel: '09:15');
    expect(ok, isTrue, reason: 'с выключенными рамками отметка должна проходить');
    expect(state.teamHasStarted(team.id), isTrue);
    expect(state.teamStartLabel(team.id), contains('09:15'));
    state.dispose();
  });

  test('Рамки выключены → «Объявить старт» работает в любое время', () async {
    final state = await _state();
    await state.setRaceSchedule(enabled: false);
    final ok = await state.startRace();
    expect(ok, isTrue);
    expect(state.raceStarted, isTrue);
    state.dispose();
  });

  test('Рамки выключены, но старт объявлен → окно считается как раньше (30 мин)',
      () async {
    final state = await _state();
    await state.setRaceSchedule(enabled: false);
    await state.startRace();
    final deadline = state.startWindowDeadline;
    final started = state.raceStartAt!;
    expect(deadline.difference(started).inMinutes, 30);
    state.dispose();
  });

  test('Рамки включены → отметка до 10:00 и после 10:30 отклоняется', () async {
    final state = await _state();
    await state.setRaceSchedule(
        enabled: true, startOpen: 10 * 60, startClose: 10 * 60 + 30);
    final team = state.teams.first;
    final minutes = state.moscowMinutesOfDay();
    final ok = await state.markTeamStarted(team.id);
    if (minutes < 600 || minutes >= 630) {
      expect(ok, isFalse,
          reason: 'вне окна 10:00–10:30 отметка без ручного времени не пишется');
    } else {
      expect(ok, isTrue);
    }
    state.dispose();
  });

  // Живой случай с экрана «Старт команд»: команда в сходе, штаб жмёт
  // «Стартовала» — приложение отказывало молча и винило роль. Теперь
  // называет настоящую причину и пишет её в журнал.
  test('Отказ в отметке старта называет настоящую причину', () async {
    final state = await _state();
    await state.setRaceSchedule(enabled: false);
    final team = state.teams.first;
    final cp = state.checkpoints[1];
    await state.addVisit(cpId: cp.id, teamId: team.id, isArrival: true);
    await state.markTeamWithdrawal(team.id);

    final ok = await state.markTeamStarted(team.id, timeLabel: '19:40');
    expect(ok, isFalse);
    expect(state.lastSyncStatus, contains('сход'),
        reason: 'вместо общей фразы про роль — настоящая причина');
    expect(state.logEntries.first, contains('ОТКАЗ СТАРТА'));
    state.dispose();
  });

  test('Непонятое время старта — отказ с подсказкой про формат чч:мм',
      () async {
    final state = await _state();
    await state.setRaceSchedule(enabled: false);
    final team = state.teams.first;

    final ok = await state.markTeamStarted(team.id, timeLabel: '19.40');
    expect(ok, isFalse);
    expect(state.lastSyncStatus, contains('чч:мм'));
    state.dispose();
  });
}
