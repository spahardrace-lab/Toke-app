import 'package:flutter/material.dart';
import '../state/app_state.dart';
import 'organizer_gate.dart';
import 'team_chat.dart';

/// Карточка команды: состав, номер, цвет, позиция на маршруте, удаление.
Future<void> showTeamSheet(BuildContext context, AppState state, String teamId) async {
  final t = state.teams.firstWhere((e) => e.id == teamId);
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSt) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(children: [
                CircleAvatar(backgroundColor: Color(t.colorValue)),
                const SizedBox(width: 10),
                Expanded(
                    child: Text(t.title,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold))),
              ]),
              const SizedBox(height: 10),
              Text("Код в базе: ${t.id}",
                  style: const TextStyle(color: Colors.black54, fontSize: 12)),
              const SizedBox(height: 4),
              Text(
                  "${state.kmFor(t)} км • ${state.statusLabel(t)} • "
                  "ночёвок: ${t.nights.length}",
                  style: const TextStyle(color: Colors.black54)),
              if (state.canEdit) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => TeamChatScreen(
                            state: state, teamId: teamId)));
                  },
                  icon: const Icon(Icons.chat_bubble_outline, size: 18),
                  label: Text(
                      'Чат с командой (${state.chatCountForTeam(teamId)})'),
                ),
              ],
              if (state.canEdit && !t.status.startsWith('Финиш')) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.deepOrange.shade800,
                    side: BorderSide(color: Colors.deepOrange.shade300),
                  ),
                  onPressed: t.withdrawalCpId != null
                      ? null
                      : () async {
                          final cp = state.lastTakenCheckpointFor(t);
                          if (cp == null) return;
                          final confirmed = await showDialog<bool>(
                            context: ctx,
                            barrierDismissible: false,
                            builder: (dialogContext) => AlertDialog(
                              title: const Text('Зафиксировать сход?'),
                              content: Text(
                                '${t.title} • последний отмеченный приход: '
                                '${cp.shortName.isNotEmpty ? cp.shortName : cp.name} '
                                '(${cp.km} км). Результат будет сохранён по этому КП.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(dialogContext, false),
                                  child: const Text('Отмена'),
                                ),
                                ElevatedButton.icon(
                                  onPressed: () => Navigator.pop(dialogContext, true),
                                  icon: const Icon(Icons.flag_circle_outlined),
                                  label: const Text('Сход'),
                                ),
                              ],
                            ),
                          );
                          if (confirmed != true || !ctx.mounted) return;
                          final saved = await state.markTeamWithdrawal(t.id);
                          if (!ctx.mounted) return;
                          setSt(() {});
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text(saved
                                ? 'Сход записан: ${state.statusLabel(t)}'
                                : 'Не удалось записать сход.'),
                          ));
                        },
                  icon: const Icon(Icons.flag_circle_outlined),
                  label: Text(t.withdrawalCpId == null
                      ? 'Сход • по последнему отмеченному КП'
                      : state.statusLabel(t)),
                ),
                if (state.raceStarted && !state.teamHasStarted(t.id) &&
                    t.withdrawalCpId == null && state.startWindowOpen) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final cp = state.startCheckpoint;
                      if (cp == null) return;
                      final confirmed = await showDialog<bool>(
                        context: ctx,
                        barrierDismissible: false,
                        builder: (dialogContext) => AlertDialog(
                          title: const Text('Отметить старт команды?'),
                          content: Text('${t.title} фактически выходит с ${cp.name}. Общий старт: ${state.raceStartLabel} МСК.'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Отмена')),
                            ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Стартовала')),
                          ],
                        ),
                      );
                      if (confirmed != true || !ctx.mounted) return;
                      final saved = await state.markTeamStarted(t.id);
                      if (!ctx.mounted) return;
                      setSt(() {});
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text(saved ? 'Старт команды записан.' : 'Окно старта закрыто или команда уже получила сход.'),
                      ));
                    },
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Отметить старт команды'),
                  ),
                ],
                if (state.teamHasStarted(t.id))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('Старт: ${state.teamStartLabel(t.id)} МСК',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 12, color: Colors.green)),
                  ),
              ],
              const SizedBox(height: 14),
              Slider(
                min: 0,
                max: (state.checkpoints.length - 1).toDouble(),
                divisions: state.checkpoints.length > 1
                    ? state.checkpoints.length - 1
                    : null,
                value: t.progress.clamp(
                    0.0, (state.checkpoints.length - 1).toDouble()),
                label: state.nextCp(t).name,
                onChanged: (v) {
                  state.setTeamProgress(t.id, v);
                  setSt(() {});
                },
              ),
              Text("Ручная корректировка позиции: ${state.nextCp(t).name}",
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: Colors.black54)),
              const SizedBox(height: 12),
              // Правка состава, названия и удаление команды — дело штаба:
              // в поле эта кнопка не должна открываться без PIN.
              ElevatedButton.icon(
                onPressed: () async {
                  if (!await requireOrganizer(context, state)) return;
                  if (!context.mounted) return;
                  Navigator.pop(ctx);
                  showTeamEditor(context, state, teamId);
                },
                icon: const Icon(Icons.edit),
                label: const Text("Изменить данные команды"),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text("Закрыть"),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Форма команды: добавление ([teamId] == null) или правка.
Future<void> showTeamEditor(BuildContext context, AppState state, [String? teamId]) async {
  final existing =
      teamId == null ? null : state.teams.firstWhere((e) => e.id == teamId);
  final nameCtrl = TextEditingController(text: existing?.name ?? "");
  final numCtrl =
      TextEditingController(text: existing == null ? "" : "${existing.startNumber}");
  final memCtrl = TextEditingController(text: existing?.members ?? "Участник 1, Участник 2");
  String cat = existing?.cat ?? 'mix';

  await showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(existing == null ? "Новая команда" : "Правка команды"),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                      labelText: "Название команды",
                      border: OutlineInputBorder())),
              const SizedBox(height: 8),
              TextField(
                  controller: numCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: "Стартовый номер",
                      border: OutlineInputBorder())),
              const SizedBox(height: 8),
              TextField(
                  controller: memCtrl,
                  decoration: const InputDecoration(
                      labelText: "Два участника (имена)",
                      helperText: "У команды два человека, у каждого свой телефон с трекером",
                      border: OutlineInputBorder())),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: cat,
                decoration: const InputDecoration(
                    labelText: "Категория награждения",
                    border: OutlineInputBorder()),
                items: const [
                  DropdownMenuItem(value: 'mix', child: Text('Смешанная (мужчина + женщина)')),
                  DropdownMenuItem(value: 'fem', child: Text('Женская (две женщины)')),
                  DropdownMenuItem(value: 'male', child: Text('Мужская (двое мужчин)')),
                ],
                onChanged: (v) { if (v != null) cat = v; },
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (existing != null)
          TextButton(
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: ctx,
                builder: (_) => AlertDialog(
                  title: const Text("Удалить команду?"),
                  content: Text("«${existing.title}» пропадёт из списка команд."),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(_, false),
                        child: const Text("Отмена")),
                    ElevatedButton(
                        onPressed: () => Navigator.pop(_, true),
                        child: const Text("Удалить")),
                  ],
                ),
              );
              if (ok == true) {
                await state.deleteTeam(existing.id);
                if (ctx.mounted) Navigator.pop(ctx);
              }
            },
            child: const Text("Удалить", style: TextStyle(color: Colors.red)),
          ),
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text("Отмена")),
        ElevatedButton(
          onPressed: () async {
            final people = memCtrl.text
                .split(RegExp(r'[,;\n]+'))
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
            if (people.length != 2) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text("Укажите ровно двух участников через запятую")),
              );
              return;
            }
            final num = int.tryParse(numCtrl.text) ?? 0;
            if (existing == null) {
              await state.addTeam(
                  name: nameCtrl.text,
                  members: memCtrl.text,
                  startNumber: num,
                  cat: cat);
            } else {
              await state.updateTeam(existing.id,
                  name: nameCtrl.text,
                  members: memCtrl.text,
                  startNumber: num,
                  cat: cat);
            }
            if (ctx.mounted) Navigator.pop(ctx);
          },
          child: const Text("Сохранить"),
        ),
      ],
    ),
  );
}
