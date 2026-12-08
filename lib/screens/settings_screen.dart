import 'package:flutter/material.dart';
import '../config.dart';
import '../state/app_state.dart';
import 'cp_editor.dart';
import 'team_editor.dart';

/// Вкладка «Связь / Настройки»: команды, КП, обмен данными с базой.
class SettingsScreen extends StatefulWidget {
  final AppState state;
  const SettingsScreen({super.key, required this.state});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  int seg = 0; // 0 = команды, 1 = КП

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return AnimatedBuilder(
      animation: state,
      builder: (_, __) => ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // ─────────── статус обмена данными ───────────
          Card(
            color: AppConfig.isOnlineEnabled
                ? Colors.green.shade50
                : Colors.orange.shade50,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Icon(
                        AppConfig.isOnlineEnabled
                            ? Icons.cloud_done
                            : Icons.cloud_off,
                        color: AppConfig.isOnlineEnabled
                            ? Colors.green.shade800
                            : Colors.orange.shade900),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                          AppConfig.isOnlineEnabled
                              ? "Обмен с базой включён"
                              : "Офлайн-режим (только это устройство)",
                          style:
                              const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Text("Отправлено: ${state.sentCount} • "
                      "в очереди: ${state.pendingQueue.length} • "
                      "принято: ${state.receivedCount}"),
                  if (state.remoteCpsCount > 0 || state.remoteTeamsCount > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                          "В базе: ${state.remoteTeamsCount} команд, "
                          "${state.remoteCpsCount} КП",
                          style: const TextStyle(fontSize: 12)),
                    ),
                  if (state.lastSyncStatus != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(state.lastSyncStatus!,
                          style: const TextStyle(fontSize: 12)),
                    ),
                  if (state.lastIncomingAt != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                          "Последний приём: ${_hms(state.lastIncomingAt!)}",
                          style: const TextStyle(fontSize: 12)),
                    ),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: state.syncing
                            ? null
                            : () => state.syncPending(),
                        icon: const Icon(Icons.upload),
                        label: Text("Отправить (${state.pendingQueue.length})"),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: state.pullFromCloud,
                        icon: const Icon(Icons.download),
                        label: const Text("Принять"),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 6),
                  OutlinedButton.icon(
                    onPressed: state.syncing ? null : state.pushDirectories,
                    icon: const Icon(Icons.cloud_upload),
                    label: const Text("Выгрузить команды и КП в базу"),
                  ),
                ],
              ),
            ),
          ),

          // ─────────── что пришло из базы ───────────
          if (state.incomingEvents.isNotEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text("Последние записи из базы",
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    for (final e in state.incomingEvents.take(10))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                            "${e.timeLabel} — ${e.teamId} — ${e.tag}",
                            style: const TextStyle(fontSize: 13)),
                        subtitle: e.comment.isEmpty && e.lat == null
                            ? null
                            : Text(
                                [
                                  if (e.comment.isNotEmpty) e.comment,
                                  if (e.lat != null)
                                    "${e.lat!.toStringAsFixed(5)}, ${e.lng!.toStringAsFixed(5)}",
                                ].join(' • '),
                                style: const TextStyle(fontSize: 11.5)),
                        trailing: TextButton(
                          onPressed: e.id == null
                              ? null
                              : () => state.ackEvent(e.id!),
                          child: const Text("Принять"),
                        ),
                      ),
                  ],
                ),
              ),
            ),

          // ─────────── переключатель команд / КП ───────────
          Row(
            children: [
              Expanded(
                child: SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 0, label: Text("Команды")),
                    ButtonSegment(value: 1, label: Text("КП")),
                  ],
                  selected: {seg},
                  onSelectionChanged: (s) => setState(() => seg = s.first),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          if (seg == 0) ...[
            ElevatedButton.icon(
              onPressed: () => showTeamEditor(context, state),
              icon: const Icon(Icons.person_add),
              label: const Text("Добавить команду"),
            ),
            const SizedBox(height: 8),
            for (final t in state.teams)
              Card(
                child: ListTile(
                  leading: CircleAvatar(backgroundColor: Color(t.colorValue)),
                  title: Text(t.title,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(
                      "код: ${t.id}\n${state.kmFor(t)} км • ${t.status}"),
                  isThreeLine: true,
                  trailing: const Icon(Icons.edit),
                  onTap: () => showTeamEditor(context, state, t.id),
                ),
              ),
            if (state.teams.isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text("Список команд пуст — нажмите «Добавить команду»",
                    textAlign: TextAlign.center),
              ),
          ] else ...[
            ElevatedButton.icon(
              onPressed: () => showCpEditor(context, state),
              icon: const Icon(Icons.add_location_alt),
              label: const Text("Добавить КП"),
            ),
            const SizedBox(height: 8),
            for (final c in state.checkpoints)
              Card(
                child: ListTile(
                  leading: CircleAvatar(
                      backgroundColor:
                          c.serviced ? Colors.green : Colors.lightBlue,
                      child: Text("${c.id}",
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold))),
                  title: Text(c.name),
                  subtitle: Text("${c.km} км • остановка ${c.stopMin} мин\n"
                      "${c.lat.toStringAsFixed(5)}, ${c.lng.toStringAsFixed(5)}"),
                  isThreeLine: true,
                  trailing: const Icon(Icons.edit),
                  onTap: () => showCpEditor(context, state, c.id),
                ),
              ),
          ],

          const SizedBox(height: 16),
          Card(
            color: Colors.blueGrey.shade50,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const Icon(Icons.info_outline, size: 18),
                    const SizedBox(width: 8),
                    Text("Версия ${AppConfig.appVersion}",
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  ]),
                  const SizedBox(height: 4),
                  const Text(AppConfig.buildTag, style: TextStyle(fontSize: 12)),
                  const SizedBox(height: 6),
                  Text("Сервер: ${AppConfig.supabaseUrl}",
                      style: const TextStyle(fontSize: 11)),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: state.pullFromCloud,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text("Проверить связь с базой"),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Divider(),
          TextButton.icon(
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (_) => AlertDialog(
                  title: const Text("Сбросить справочники?"),
                  content: const Text(
                      "Команды и КП вернутся к официальному списку ТОКЕ-2026. "
                      "Ваши правки будут потеряны."),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(_, false),
                        child: const Text("Отмена")),
                    ElevatedButton(
                        onPressed: () => Navigator.pop(_, true),
                        child: const Text("Сбросить")),
                  ],
                ),
              );
              if (ok == true) await state.resetDirectories();
            },
            icon: const Icon(Icons.restore),
            label: const Text("Сбросить команды и КП к официальным"),
          ),
        ],
      ),
    );
  }

  String _hms(DateTime d) =>
      "${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:${d.second.toString().padLeft(2, '0')}";
}
