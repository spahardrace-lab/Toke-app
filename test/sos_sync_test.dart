// SOS-статус должен отражать последнее событие в базе, а одна кривая
// запись — не съедать остальную пачку (жалоба: «снял sos с команды Skifs,
// а он всё равно висит»).
//
// Причины бага: курсор не персистится (история проигрывается с нуля),
// старое kind 3 переустанавливало SOS, а исключение в середине пачки
// теряло «снятие» (kind 4) вместе с остатком. Теперь:
// 1) каждое событие применяется в своём try — кривая запись логируется
//    и не трогает остальные события пачки;
// 2) курсор двигается только после успешного применения пачки;
// 3) self-heal сверяет статус с последним kind 3/4 в базе на каждом опросе
//    (непереданная очередь опережает базу и не трогается).
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/state/app_state.dart';

Future<AppState> _state() async {
  SharedPreferences.setMockInitialValues({});
  final state = AppState(onlineOverride: false);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  state.role = AppRole.staff;
  return state;
}

void main() {
  test('Self-heal снимает SOS, если последнее событие в базе — снятие',
      () async {
    final state = await _state();
    final team = state.teams.first;
    // История переигралась и поставила старый SOS поверх снятия.
    team.status = '🆘 SOS!';
    final changed = state.healSosForTest([
      {'team_id': team.id, 'kind': 4, 'id': 7536},
      {'team_id': team.id, 'kind': 3, 'id': 1166},
    ]);
    expect(changed, isTrue);
    expect(team.status, 'На дистанции');
    expect(state.logEntries.first, contains('сверка с базой'));
    state.dispose();
  });

  test('Self-heal снимает SOS у сошедшей команды в «Сход»', () async {
    final state = await _state();
    final team = state.teams.first;
    team.status = '🆘 SOS!';
    team.withdrawalCpId = 5;
    state.healSosForTest([
      {'team_id': team.id, 'kind': 4, 'id': 8000},
    ]);
    expect(team.status, 'Сход',
        reason: 'после снятия SOS возвращаем сход, а не «на дистанции»');
    state.dispose();
  });

  test('Self-heal ставит SOS, если последнее событие в базе — подача',
      () async {
    final state = await _state();
    final team = state.teams.first;
    team.status = 'На дистанции';
    final changed = state.healSosForTest([
      {'team_id': team.id, 'kind': 3, 'id': 1166},
    ]);
    expect(changed, isTrue);
    expect(team.status, '🆘 SOS!');
    state.dispose();
  });

  test('Self-heal не ставит SOS поверх финиша', () async {
    final state = await _state();
    final team = state.teams.first;
    team.status = 'Финиш ✅';
    final changed = state.healSosForTest([
      {'team_id': team.id, 'kind': 3, 'id': 1166},
    ]);
    expect(changed, isFalse);
    expect(team.status, 'Финиш ✅',
        reason: 'финиш терминален: запоздавшая подача его не перетирает');
    state.dispose();
  });

  test('Непереданное снятие опережает базу: self-heal не возвращает SOS',
      () async {
    final state = await _state();
    final team = state.teams.first;
    // Гонщик снял SOS офлайн: локально статус чист, kind 4 ещё в очереди,
    // а в базе последним остаётся старая подача (kind 3).
    await state.clearSos(team.id);
    expect(team.status, isNot(contains('SOS')));
    final changed = state.healSosForTest([
      {'team_id': team.id, 'kind': 3, 'id': 1166},
    ]);
    expect(changed, isFalse,
        reason: 'снятие не ушло — база отстаёт, статус не трогаем');
    expect(team.status, isNot(contains('SOS')));
    state.dispose();
  });

  test('Непереданная подача опережает базу: self-heal не снимает SOS',
      () async {
    final state = await _state();
    final team = state.teams.first;
    // Гонщик подал SOS офлайн: локально SOS, kind 3 в очереди,
    // а в базе последним числится старое снятие (kind 4).
    await state.sendSos(teamId: team.id, lat: 61.0, lng: 34.0);
    expect(team.status, contains('SOS'));
    final changed = state.healSosForTest([
      {'team_id': team.id, 'kind': 4, 'id': 7536},
    ]);
    expect(changed, isFalse,
        reason: 'подача не ушла — свежий SOS не снимаем по старой базе');
    expect(team.status, contains('SOS'));
    state.dispose();
  });

  test('Кривая запись в пачке не съедает «снятие SOS»', () async {
    final state = await _state();
    final team = state.teams.first;
    // Яд: kind 3 с lat без lng — обрыв на null-операторе в case 3.
    // Раньше исключение роняло всю пачку, и kind 4 после него терялся:
    // статус оставался «🆘 SOS!» навсегда.
    state.applyRemoteForTest([
      JudgeEvent(
          id: 950,
          teamId: team.id,
          cpId: 0,
          kind: 3,
          timeLabel: '15.12 15:00',
          lat: 61.0),
      JudgeEvent(
          id: 951,
          teamId: team.id,
          cpId: 0,
          kind: 4,
          timeLabel: '15.12 15:01',
          comment: 'SOS снят'),
    ]);
    expect(team.status, isNot(contains('SOS')),
        reason: 'kind 4 после кривой записи обязан примениться');
    expect(state.logEntries.any((l) => l.contains('пропущена запись')), isTrue,
        reason: 'кривая запись попадает в журнал, а не роняет приём');
    state.dispose();
  });

  test('sendSos с неизвестной командой не падает', () async {
    final state = await _state();
    await state.sendSos(teamId: 'ghost-team', lat: 61.0, lng: 34.0);
    expect(state.pendingQueue, isEmpty,
        reason: 'без команды ничего не ставим и не ставим в очередь');
    state.dispose();
  });
}
