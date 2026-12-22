// Новые требования гонки: участники отдельным списком, правка времени на КП,
// сход, темы сообщений гонщика и отметки «кто прочитал».
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/config.dart';
import 'package:toke_app/models/models.dart';
import 'package:toke_app/state/app_state.dart';

Future<AppState> _state([Map<String, Object> prefs = const {}]) async {
  SharedPreferences.setMockInitialValues(prefs);
  // onlineOverride: false — без сети. Иначе тесты ждут HTTP и зависят от
  // реальной базы; проверяем логику, а не канал.
  final state = AppState(onlineOverride: false);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  state.role = AppRole.staff;
  state.judgeUnlocked = true;
  // Без сети: всё пишется локально, запросы к Supabase в тестах не нужны.
  for (final t in state.teams) {
    t.memberIds.clear();
  }
  return state;
}

void main() {
  test('Участник вносится в список и привязывается к команде галочками', () async {
    final state = await _state();
    final a = await state.addPerson('Иванов Иван');
    final b = await state.addPerson('Петров Пётр');
    expect(state.people.length, 2);
    // Одинаковое имя второй раз не создаёт дубль.
    final again = await state.addPerson('иванов иван');
    expect(again.id, a.id);
    expect(state.people.length, 2);

    final team = state.teams.first;
    final result = await state.setTeamMembers(team.id, {a.id, b.id});
    expect(result.added, 2);
    expect(team.memberIds.length, 2);
    expect(team.membersLabel(state.people), 'Иванов Иван, Петров Пётр');
    state.dispose();
  });

  test('Участник переходит в другую команду, код человека не меняется', () async {
    final state = await _state();
    final person = await state.addPerson('Сидоров Сидор');
    final first = state.teams[0];
    final second = state.teams[1];
    await state.assignPersonToTeam(person.id, first.id);
    expect(first.memberIds, contains(person.id));

    await state.assignPersonToTeam(person.id, second.id);
    expect(second.memberIds, contains(person.id));
    expect(first.memberIds, isNot(contains(person.id)),
        reason: 'в двух командах одновременно быть нельзя');
    expect(state.teamOfPerson(person.id), second.id);
    // Код человека тот же — история и GPS не потерялись.
    expect(state.personById(person.id)?.name, 'Сидоров Сидор');
    state.dispose();
  });

  test('Свободных участников можно удалить, занятых — нет', () async {
    final state = await _state();
    final person = await state.addPerson('Белов Бел');
    expect(await state.deletePerson(person.id), isTrue);
    final kept = await state.addPerson('Зайцев Заяц');
    await state.assignPersonToTeam(kept.id, state.teams.first.id);
    expect(await state.deletePerson(kept.id), isFalse);
    state.dispose();
  });

  test('Время на КП ставится вручную и правится позже', () async {
    final state = await _state();
    final team = state.teams.first;
    final cp = state.checkpoints[2];
    final err = await state.recordVisitTime(
      cpId: cp.id,
      teamId: team.id,
      isArrival: true,
      timeLabel: '14:35',
    );
    expect(err, isNull);
    final visit = team.visits.firstWhere((v) => v.cpId == cp.id);
    final msk = DateTime.now().toUtc().add(const Duration(hours: 3));
    final today =
        '${msk.day.toString().padLeft(2, '0')}.${msk.month.toString().padLeft(2, '0')}';
    expect(visit.arrival, '$today 14:35',
        reason: 'ручное время пишется с датой — иначе в многодневке '
            'отметка не попадёт в свой день');
    expect(visit.arrivalManual, isTrue);

    // Повтор без разрешения править — отказ.
    final repeat = await state.recordVisitTime(
        cpId: cp.id, teamId: team.id, isArrival: true, timeLabel: '14:40');
    expect(repeat, isNotNull);
    // А с разрешением — время меняется.
    final fixed = await state.recordVisitTime(
      cpId: cp.id,
      teamId: team.id,
      isArrival: true,
      timeLabel: '14:20',
      allowCorrect: true,
    );
    expect(fixed, isNull);
    expect(visit.arrival, '$today 14:20');

    // Уход раньше прихода не принимается.
    final bad = await state.recordVisitTime(
        cpId: cp.id, teamId: team.id, isArrival: false, timeLabel: '13:00');
    expect(bad, isNotNull);
    // Нормальный уход — принимается.
    final ok = await state.recordVisitTime(
        cpId: cp.id, teamId: team.id, isArrival: false, timeLabel: '14:52');
    expect(ok, isNull);
    expect(visit.departure, '$today 14:52');
    state.dispose();
  });

  test('Непонятное время не записывается и не портит ведомость', () async {
    final state = await _state();
    final team = state.teams.first;
    final cp = state.checkpoints[1];
    final err = await state.recordVisitTime(
        cpId: cp.id, teamId: team.id, isArrival: true, timeLabel: '25:99');
    expect(err, isNotNull);
    expect(team.visits.where((v) => v.cpId == cp.id), isEmpty);
    state.dispose();
  });

  test('После схода отметки не ставятся, сход можно снять', () async {
    final state = await _state();
    final team = state.teams.first;
    final cp = state.checkpoints[0];
    await state.recordVisitTime(
        cpId: cp.id, teamId: team.id, isArrival: true, timeLabel: '10:00');
    team.withdrawalCpId = cp.id;
    team.withdrawalTime = '10:30';
    team.status = 'Сход';

    final blocked = await state.recordVisitTime(
        cpId: state.checkpoints[3].id,
        teamId: team.id,
        isArrival: true,
        timeLabel: '12:00');
    expect(blocked, isNotNull);
    expect(blocked!.toLowerCase(), contains('сход'));

    final err = await state.reopenTeam(team.id);
    expect(err, isNull);
    expect(team.withdrawalCpId, isNull);
    expect(team.status, 'На дистанции');
    final afterReopen = await state.recordVisitTime(
        cpId: state.checkpoints[3].id,
        teamId: team.id,
        isArrival: true,
        timeLabel: '12:00');
    expect(afterReopen, isNull);
    state.dispose();
  });

  test('Сообщение гонщика приходит с темой и разбирается обратно', () {
    final (kind, text) = parseRiderMessage('[[emergency]] полынья у Кижи');
    expect(kind, RiderMessageKind.emergency);
    expect(text, 'полынья у Кижи');
    final (plainKind, plainText) = parseRiderMessage('просто комментарий');
    expect(plainKind, RiderMessageKind.info);
    expect(plainText, 'просто комментарий');
    expect(RiderMessageKind.broken.code, 'broken');
  });

  test('Штаб видит, кто принял сообщение, а кто нет', () async {
    final state = await _state();
    final id = await state.sendStaffNotice('Проверка связи', urgent: true);
    expect(id, isNotNull);
    final readers = state.noticeReaders(id!);
    expect(readers.pending.length, state.teams.length);
    expect(readers.accepted, isEmpty);

    // Одна команда подтвердила — она зелёная, остальные красные.
    state.noticeAckTeams.putIfAbsent(id, () => <String>{}).add(state.teams.first.id);
    final after = state.noticeReaders(id);
    expect(after.accepted.length, 1);
    expect(after.pending.length, state.noticeTargetCount(id) - 1);
    state.dispose();
  });

  test('Сообщение можно изменить и отменить у всех', () async {
    final state = await _state();
    final id = await state.sendStaffNotice('Черновик', urgent: false);
    final err = await state.editStaffNotice(id!, 'Готовый текст');
    expect(err, isNull);
    expect(
        state.staffNotices.where((n) => n.id == id).first.text, 'Готовый текст');
    expect(state.staffNotices.where((n) => n.id == id).first.edited, isTrue);

    await state.recallStaffNotice(id);
    expect(state.recalledNotices, contains(id));
    expect(state.staffNotices.where((n) => n.id == id).first.recalled, isTrue);
    state.dispose();
  });

  test('Смена роли не останавливает запись трека', () async {
    final state = await _state();
    // Изображаем включённую запись: сам GPS в тестах недоступен, проверяем
    // именно реакцию на смену роли.
    state.riderTracking = true;
    state.riderTeamId = state.teams.first.id;
    state.riderPoints = 42;
    expect(state.trackIsRecording, isTrue);

    // Логин под другой ролью — то, что делает кнопка «Роль».
    await state.loginAs(AppRole.staff, 'toke2026');
    expect(state.role, AppRole.staff);
    expect(state.riderTracking, isTrue,
        reason: 'запись трека не должна зависеть от роли в интерфейсе');
    expect(state.trackIsRecording, isTrue);

    await state.loginAs(AppRole.judge, '1005');
    expect(state.riderTracking, isTrue);
    expect(state.riderPoints, 42, reason: 'счётчик точек не сбрасывается');
    state.dispose();
  });

  test('Запрос фокуса на команде меняется и доходит до карты', () async {
    final state = await _state();
    final team = state.teams.first;
    expect(state.mapFocusTeamId, isNull);
    await state.requestMapFocus(team.id);
    expect(state.mapFocusTeamId, team.id);
    expect(state.mapFocusSeq, greaterThan(0));
    // Повторный запрос тоже виден: счётчик растёт, карта перереагирует.
    final first = state.mapFocusSeq;
    await state.requestMapFocus(team.id);
    expect(state.mapFocusSeq, first + 1);
    state.dispose();
  });

  test('Режимы записи: экономный пишет реже, точный чаще, но пишут оба', () async {
    final state = await _state();
    // «Стоим на месте»: скорость ниже порога
    state.setSpeedForTest(0.0);
    expect(state.preciseTracking, isFalse);
    expect(state.pointIntervalSeconds, AppConfig.idlePointSeconds,
        reason: 'на стоянке точки реже — это экономия батареи');
    expect(state.pollIntervalSeconds, AppConfig.idlePollSeconds);

    // «Едем»: точки и опрос чаще, карта должна быть живой
    state.setSpeedForTest(5.0);
    expect(state.pointIntervalSeconds, AppConfig.movingPointSeconds);
    expect(state.pollIntervalSeconds, AppConfig.movingPollSeconds);

    // Максимальная точность: чаще обоих экономичных режимов
    await state.setPreciseTracking(true);
    expect(state.pointIntervalSeconds, AppConfig.precisePointSeconds);
    expect(state.pointIntervalSeconds, lessThan(AppConfig.movingPointSeconds));
    expect(state.pollIntervalSeconds, AppConfig.precisePollSeconds);

    // Но даже самый редкий режим не даёт «молчания» дольше порога
    // «нет данных» — иначе штаб решит, что команда пропала.
    await state.setPreciseTracking(false);
    expect(AppConfig.idlePointSeconds,
        lessThan(state.fixSilenceMinutes * 60),
        reason: 'на стоянке точки должны идти чаще, чем наступает «нет данных»');
    state.dispose();
  });
}
