import 'package:flutter/material.dart';
import '../state/app_state.dart';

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
                  "${state.kmFor(t)} км • ${t.status} • "
                  "ночёвок: ${t.nights.length}",
                  style: const TextStyle(color: Colors.black54)),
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
              ElevatedButton.icon(
                onPressed: () {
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
  final memCtrl = TextEditingController(text: existing?.members ?? "");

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
                      labelText: "Участники / примечание",
                      border: OutlineInputBorder())),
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
            final num = int.tryParse(numCtrl.text) ?? 0;
            if (existing == null) {
              await state.addTeam(
                  name: nameCtrl.text,
                  members: memCtrl.text,
                  startNumber: num);
            } else {
              await state.updateTeam(existing.id,
                  name: nameCtrl.text,
                  members: memCtrl.text,
                  startNumber: num);
            }
            if (ctx.mounted) Navigator.pop(ctx);
          },
          child: const Text("Сохранить"),
        ),
      ],
    ),
  );
}
