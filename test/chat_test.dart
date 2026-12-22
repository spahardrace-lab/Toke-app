// Переписка гонщик ↔ штаб: то, на что жаловались —
// «видно количество, но не открывается, должен быть чат как чат».
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/models/models.dart';
import 'package:toke_app/screens/team_chat.dart';
import 'package:toke_app/state/app_state.dart';

Future<AppState> _state() async {
  SharedPreferences.setMockInitialValues({});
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
  test('Переписка команды — один поток: и сообщения команды, и штаба', () async {
    final state = await _state();
    final team = state.teams.first;

    await state.sendRiderComment(
      teamId: team.id,
      memberIndex: 0,
      comment: 'Пробили кайт',
      kind: RiderMessageKind.broken,
    );
    final noticeId =
        await state.sendStaffNotice('Держитесь правее острова', urgent: true);

    expect(state.chatForTeam(team.id), isNotEmpty);
    final chat = state.chatForTeam(team.id);
    // Оба сообщения в одном списке — раньше они лежали в разных и в
    // интерфейсе это было «сколько-то сообщений», без возможности открыть.
    expect(chat.any((m) => !m.fromStaff && m.text == 'Пробили кайт'), isTrue);
    expect(chat.any((m) => m.fromStaff && m.text.contains('правее острова')), isTrue);
    // Свежие сверху.
    for (var i = 1; i < chat.length; i++) {
      expect(chat[i - 1].sentAt.isBefore(chat[i].sentAt), isFalse);
    }
    expect(state.chatCountForTeam(team.id), chat.length);
    expect(noticeId, isNotNull);
    state.dispose();
  });

  test('Счётчик в списке команд = числу сообщений в чате', () async {
    final state = await _state();
    final team = state.teams.first;
    expect(state.chatCountForTeam(team.id), 0);
    await state.sendRiderComment(
        teamId: team.id, memberIndex: 0, comment: 'Стоим, чиним весло');
    expect(state.riderMessageCountFor(team.id), 1);
    expect(state.chatCountForTeam(team.id), 1);
    state.dispose();
  });

  test('Штаб отвечает в чат: сообщение помечено «[штаб]» и видно в чате', () async {
    final state = await _state();
    final team = state.teams.first;
    await state.sendRiderComment(
      teamId: team.id,
      memberIndex: 0,
      comment: 'Понял, ждём тебя у Пяльмы',
      fromStaff: true,
    );
    final chat = state.chatForTeam(team.id);
    expect(chat.first.fromStaff, isTrue,
        reason: 'сообщение штаба должно быть справа, а не как от команды');
    expect(chat.first.text, 'Понял, ждём тебя у Пяльмы',
        reason: 'служебная пометка не должна быть видна человеку');
    // В базу уходит с пометкой, чтобы старые сборки не приняли за гонщика.
    final queued =
        state.pendingQueue.where((q) => q['kind'] == 6).toList().last['comment']!;
    expect(queued.toString(), startsWith('[штаб] '));
    state.dispose();
  });

  test('«Принял» подтверждается и видно, кто ещё не подтвердил', () async {
    final state = await _state();
    final team = state.teams.first;
    final id = await state.sendStaffNotice('Срочно: сдвиньтесь к берегу',
        urgent: true);

    // Пока никто не подтвердил — кнопка доступна, статус «не подтверждено».
    expect(state.noticeAcknowledged(id!, team.id), isFalse);
    expect(state.canAckNotice(id, team.id), isTrue);

    final ok = await state.acknowledgeStaffNotice(
        messageId: id, teamId: team.id);
    expect(ok, isTrue);
    expect(state.noticeAcknowledged(id, team.id), isTrue);
    // Повторно подтвердить нельзя — кнопка исчезнет.
    expect(state.canAckNotice(id, team.id), isFalse);
    expect(state.noticeAckedTeams(id).map((t) => t.id), contains(team.id));

    // И в чате это видно: сообщение помечено как подтверждённое.
    final msg =
        state.chatForTeam(team.id).firstWhere((m) => m.id == id);
    expect(msg.acked, isTrue);
    expect(msg.needsAck, isFalse);
    state.dispose();
  });

  test('Отменённое штабом сообщение не требует подтверждения', () async {
    final state = await _state();
    final team = state.teams.first;
    final id = await state.sendStaffNotice('Черновик', urgent: true);
    await state.recallStaffNotice(id!);
    expect(state.canAckNotice(id, team.id), isFalse);
    final chat = state.chatForTeam(team.id);
    final msg = chat.any((m) => m.id == id) ? chat.firstWhere((m) => m.id == id) : null;
    if (msg != null) {
      expect(msg.recalled, isTrue);
      expect(msg.needsAck, isFalse);
    }
    state.dispose();
  });

  testWidgets('Экран чата: сообщения видны, кнопка «ПРИНЯЛ» работает',
      (tester) async {
    // В widget-тесте нельзя ждать реальные таймеры (время идёт только через
    // pump), поэтому состояние готовим без delay.
    SharedPreferences.setMockInitialValues({});
    final state = AppState(onlineOverride: false);
    state.role = AppRole.staff;
    state.judgeUnlocked = true;
    for (final t in state.teams) {
      t.memberIds.clear();
    }
    final team = state.teams.first;
    await state.sendRiderComment(
        teamId: team.id,
        memberIndex: 0,
        comment: 'Пробили камеру',
        kind: RiderMessageKind.emergency);
    final noticeId =
        await state.sendStaffNotice('Проверка связи', urgent: true);

    await tester.pumpWidget(MaterialApp(
      home: TeamChatScreen(state: state, teamId: team.id),
    ));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Пробили камеру'), findsOneWidget);
    expect(find.textContaining('Проверка связи'), findsOneWidget);
    expect(find.text('ПРИНЯЛ'), findsOneWidget);

    await tester.tap(find.text('ПРИНЯЛ'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    expect(state.noticeAcknowledged(noticeId!, team.id), isTrue);
    expect(find.text('Принял — подтверждено'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    state.dispose();
  });
}
