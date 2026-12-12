import 'package:flutter/material.dart';
import '../config.dart';
import '../state/app_state.dart';

class JudgeScreen extends StatefulWidget {
  final AppState state;
  const JudgeScreen({super.key, required this.state});
  @override
  State<JudgeScreen> createState() => _JudgeScreenState();
}

class _JudgeScreenState extends State<JudgeScreen> {
  int? cpId;
  String? teamId;
  final commentCtrl = TextEditingController();
  final pinCtrl = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final serviced = state.checkpoints.where((c) => c.serviced).toList();
    cpId ??= serviced.first.id;
    teamId ??= state.teams.first.id;

    return AnimatedBuilder(
      animation: state,
      builder: (_, __) {
        if (!state.judgeUnlocked) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.lock, size: 42, color: Color(0xFF0E4A7A)),
                      const SizedBox(height: 10),
                      const Text("Вход для судьи КП",
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      const Text("Введите PIN вашего КП или мастер-PIN (2025)",
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.black54)),
                      const SizedBox(height: 14),
                      TextField(
                        controller: pinCtrl,
                        keyboardType: TextInputType.number,
                        obscureText: true,
                        decoration: const InputDecoration(
                            labelText: "PIN-код",
                            border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () {
                            if (!state.unlockJudge(pinCtrl.text)) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content: Text("Неверный PIN-код")));
                            }
                          },
                          child: const Text("Войти"),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        final effectiveCpId = state.judgeCpId ?? cpId!;
        final lockedCp = state.judgeCpId != null
            ? serviced.firstWhere((c) => c.id == state.judgeCpId)
            : null;

        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Row(
              children: [
                Expanded(
                    child: Text(
                        lockedCp != null
                            ? "Судья КП: ${lockedCp.name}"
                            : "Главный судья (все КП)",
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold))),
                IconButton(
                  tooltip: "Выйти",
                  onPressed: state.lockJudge,
                  icon: const Icon(Icons.logout),
                ),
                Chip(
                  avatar: Icon(
                    AppConfig.isOnlineEnabled
                        ? Icons.cloud_done
                        : Icons.cloud_off,
                    size: 16,
                  ),
                  label: Text(AppConfig.isOnlineEnabled
                      ? "Онлайн • ${state.pendingQueue.length}"
                      : "Офлайн • ${state.pendingQueue.length}"),
                ),
              ],
            ),
            if (state.pendingQueue.isNotEmpty && AppConfig.isOnlineEnabled)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: ElevatedButton.icon(
                  onPressed: state.syncing ? null : state.syncPending,
                  icon: const Icon(Icons.sync),
                  label: Text(state.syncing
                      ? "Отправка..."
                      : "Отправить накопленные отметки (${state.pendingQueue.length})"),
                ),
              ),
            const SizedBox(height: 12),
            if (lockedCp != null)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.green.shade50,
                  border: Border.all(color: Colors.green),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                    "Закреплённый КП: ${lockedCp.id}. ${lockedCp.name} (${lockedCp.km} км)",
                    style: const TextStyle(fontWeight: FontWeight.bold)),
              )
            else
              DropdownButtonFormField<int>(
                value: effectiveCpId,
                decoration: const InputDecoration(
                    labelText: "Контрольный пункт",
                    border: OutlineInputBorder()),
                items: serviced
                    .map((c) => DropdownMenuItem(
                        value: c.id,
                        child: Text("${c.id}. ${c.name} (${c.km} км)")))
                    .toList(),
                onChanged: (v) => setState(() => cpId = v),
              ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: teamId,
              decoration: const InputDecoration(
                  labelText: "Команда", border: OutlineInputBorder()),
              items: state.teams
                  .map((t) => DropdownMenuItem(
                      value: t.id, child: Text("${t.name} — ${t.kmPassed} км")))
                  .toList(),
              onChanged: (v) => setState(() => teamId = v),
            ),
            const SizedBox(height: 12),
            TextField(
                controller: commentCtrl,
                decoration: const InputDecoration(
                    labelText: "Комментарий (необязательно)",
                    border: OutlineInputBorder())),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                  child: ElevatedButton.icon(
                      onPressed: () => _act(true),
                      icon: const Icon(Icons.check),
                      label: const Text("Приход"))),
              const SizedBox(width: 10),
              Expanded(
                  child: ElevatedButton.icon(
                      onPressed: () => _act(false),
                      icon: const Icon(Icons.flag),
                      label: const Text("Уход"))),
            ]),
            const SizedBox(height: 10),
            OutlinedButton.icon(
                onPressed: () {
                  state.addNight(teamId!);
                  ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text("Ночёвка добавлена")));
                },
                icon: const Icon(Icons.bedtime),
                label: const Text("Ночёвка команды")),
            if (state.activeCpTimers.entries
                .any((e) => e.key.startsWith('${effectiveCpId}_'))) ...[
              const SizedBox(height: 16),
              const Text("Сейчас на КП (отсечка 30 мин):",
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 6),
              for (final entry in state.activeCpTimers.entries
                  .where((e) => e.key.startsWith('${effectiveCpId}_')))
                Builder(builder: (_) {
                  final tid = entry.key.split('_').sublist(1).join('_');
                  final team = state.teams.firstWhere((t) => t.id == tid);
                  final elapsed = DateTime.now().difference(entry.value);
                  final left = const Duration(minutes: 30) - elapsed;
                  final warn = left.inMinutes < 5;
                  final mm = left.inMinutes.abs().toString().padLeft(2, '0');
                  final ss =
                      (left.inSeconds.abs() % 60).toString().padLeft(2, '0');
                  return Card(
                    color: warn ? Colors.orange.shade50 : Colors.blue.shade50,
                    child: ListTile(
                      title: Text(team.name,
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(
                        left.isNegative
                            ? "Пересидели: +$mm:$ss — ПОРА ВЫПУСКАТЬ!"
                            : warn
                                ? "Осталось $mm:$ss — скоро выход!"
                                : "Осталось $mm:$ss",
                        style: TextStyle(
                            color: warn ? Colors.red.shade800 : Colors.black87,
                            fontWeight:
                                warn ? FontWeight.bold : FontWeight.normal),
                      ),
                      trailing: ElevatedButton(
                        onPressed: () => state.addVisit(
                            cpId: effectiveCpId,
                            teamId: tid,
                            isArrival: false),
                        child: const Text("Выпустить"),
                      ),
                    ),
                  );
                }),
            ],
            const SizedBox(height: 18),
            const Text("Журнал отметок",
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 8),
            for (final l in state.logEntries)
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(l)),
          ],
        );
      },
    );
  }

  void _act(bool isArrival) {
    final targetCp = widget.state.judgeCpId ?? cpId!;
    widget.state.addVisit(
        cpId: targetCp,
        teamId: teamId!,
        isArrival: isArrival,
        comment: commentCtrl.text.trim());
    commentCtrl.clear();
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(isArrival ? "Приход записан" : "Уход записан")));
  }
}
