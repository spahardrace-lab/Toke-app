import 'package:flutter/material.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import 'map_screen.dart';
import 'table_screen.dart';
import 'team_chat.dart';
import 'team_editor.dart';

/// Вкладка «Гонка»: статусы команд, чат со штабом и фокус на карте —
/// одним экраном (как в шапке вкладки и было задумано).
class RaceScreen extends StatelessWidget {
  final AppState state;
  const RaceScreen({super.key, required this.state});

  Future<void> _openChat(BuildContext context, String teamId) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => TeamChatScreen(state: state, teamId: teamId),
    ));
  }

  Future<void> _focusMap(BuildContext context, String teamId) async {
    await state.requestMapFocus(teamId);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(const SnackBar(
        content: Text('Карта показывает эту команду'),
        duration: Duration(seconds: 2),
      ));
    // У штаба нет вкладки «Карта» — открываем карту поверх списка,
    // иначе фокус некуда показать (так и не «работало»). MapScreen —
    // страница вкладки, без своего Scaffold, поэтому оборачиваем.
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(body: MapScreen(state: state)),
    ));
  }

  Future<void> _clearSos(BuildContext context, Team team) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Снять SOS?'),
        content: Text(
            'Подтвердите, что помощь команде «${team.title}» больше не нужна. '
            'В журнал уйдёт запись «SOS снят».'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Оставить SOS')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Снять SOS')),
        ],
      ),
    );
    if (yes != true) return;
    await state.clearSos(team.id);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(const SnackBar(
        content: Text('SOS снят'),
        duration: const Duration(seconds: 3),
      ));
  }

  Future<void> _confirmWithdraw(
      BuildContext context, Team team, bool lifting) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(lifting ? 'Снять сход?' : 'Отметить сход?'),
        content: Text(lifting
            ? '${team.title} снова окажется на дистанции.'
            : '${team.title} будет снят(а) с дистанции.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(lifting ? 'Снять сход' : 'Отметить сход')),
        ],
      ),
    );
    if (yes != true) return;
    String? err;
    if (lifting) {
      err = await state.reopenTeam(team.id);
    } else {
      final ok = await state.markTeamWithdrawal(team.id);
      err = ok ? null : 'не удалось отметить сход';
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(err ?? (lifting ? 'Сход снят' : 'Сход отмечен')),
        duration: const Duration(seconds: 3),
      ));
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (_, __) {
        final teams = [...state.teams]
          ..sort((a, b) => a.startNumber.compareTo(b.startNumber));
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: Row(children: [
                Expanded(
                  child: Text(
                    'Гонка • команд ${teams.length}\n'
                    'Тап по строке — чат со штабом',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
                if (state.multiDay)
                  const Chip(
                    label: Text('Многодневка', style: TextStyle(fontSize: 11)),
                    visualDensity: VisualDensity.compact,
                  ),
              ]),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  for (final t in teams)
                    Card(
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      child: ListTile(
                        dense: true,
                        leading: CircleAvatar(
                          radius: 14,
                          backgroundColor: Color(t.colorValue),
                          child: Text(
                            t.startNumber > 0 ? '${t.startNumber}' : '?',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold),
                          ),
                        ),
                        title: Text(t.title,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14)),
                        subtitle: Text(
                          '${state.statusLabel(t)}'
                          ' • чат: ${state.chatCountForTeam(t.id)}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        onTap: () => _openChat(context, t.id),
                        onLongPress: state.canEdit
                            ? () => showTeamSheet(context, state, t.id)
                            : null,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Чат со штабом',
                              icon: const Icon(Icons.chat_outlined, size: 20),
                              onPressed: () => _openChat(context, t.id),
                            ),
                            IconButton(
                              tooltip: 'Показать на карте',
                              icon: const Icon(Icons.my_location, size: 20),
                              onPressed: () => _focusMap(context, t.id),
                            ),
                            PopupMenuButton<String>(
                              tooltip: 'Действия с командой',
                              icon: const Icon(Icons.more_horiz, size: 20),
                              onSelected: (v) {
                                if (v == 'withdraw') {
                                  _confirmWithdraw(context, t, false);
                                } else if (v == 'reopen') {
                                  _confirmWithdraw(context, t, true);
                                } else if (v == 'sos') {
                                  _clearSos(context, t);
                                }
                              },
                              itemBuilder: (_) => [
                                if (t.withdrawalCpId == null)
                                  const PopupMenuItem(
                                    value: 'withdraw',
                                    child: Text('Отметить сход'),
                                  )
                                else
                                  const PopupMenuItem(
                                    value: 'reopen',
                                    child: Text('Снять сход'),
                                  ),
                                if (t.status.contains('SOS'))
                                  const PopupMenuItem(
                                    value: 'sos',
                                    child: Text('Снять SOS'),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Вкладка «Отметки»: таблица отметок и прогресс по маршруту —
/// то же ядро, что у судьи, но со всеми командами.
class RaceTableScreen extends StatelessWidget {
  final AppState state;
  const RaceTableScreen({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return TableScreen(state: state);
  }
}
