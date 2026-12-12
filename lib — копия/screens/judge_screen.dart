import 'package:flutter/material.dart';
import '../config.dart';
import '../state/app_state.dart';
import '../models/models.dart';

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
    final serviced = state.servicedCheckpoints;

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

        if (serviced.isEmpty) {
          return const Center(
              child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
                "В справочнике нет обслуживаемых КП.\n"
                "Добавьте их во вкладке «Связь» → КП и включите «Есть судья».",
                textAlign: TextAlign.center),
          ));
        }

        final effectiveCpId = state.judgeCpId ?? cpId ?? serviced.first.id;
        if (!serviced.any((c) => c.id == effectiveCpId)) cpId = serviced.first.id;
        final safeCpId = serviced.any((c) => c.id == effectiveCpId)
            ? effectiveCpId
            : serviced.first.id;
        teamId ??= state.teams.isNotEmpty ? state.teams.first.id : null;

        final lockedCp =
            state.judgeCpId != null ? serviced.firstWhere((c) => c.id == safeCpId) : null;

        final queue = state.activeCpTimers.entries
            .where((e) => e.key.startsWith('${safeCpId}_'))
            .toList()
          ..sort((a, b) => a.value.compareTo(b.value));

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
            Row(children: [
              Icon(state.liveMode ? Icons.shield : Icons.science,
                  size: 16,
                  color: state.liveMode ? Colors.green.shade700 : Colors.orange),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  state.liveMode
                      ? "Боевой режим • МСК ${state.moscowNowFull}"
                      : "ДЕМО • виртуальное время",
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: state.liveMode
                          ? Colors.green.shade700
                          : Colors.orange.shade900),
                ),
              ),
              TextButton.icon(
                onPressed: () => _editSteward(context, state),
                icon: const Icon(Icons.badge, size: 16),
                label: Text(
                    state.stewardName.trim().isEmpty
                        ? "Указать судью"
                        : state.stewardName,
                    style: const TextStyle(fontSize: 12)),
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
                value: safeCpId,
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
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: teamId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                      labelText: "Команда", border: OutlineInputBorder()),
                  items: state.teams
                      .map((t) => DropdownMenuItem(
                          value: t.id,
                          child: Text("${t.title} — ${state.kmFor(t)} км")))
                      .toList(),
                  onChanged: (v) => setState(() => teamId = v),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: "Быстро отправить гонщика на карте",
                onPressed: () => _quickArrive(safeCpId),
                icon: const Icon(Icons.bolt),
              ),
            ]),
            const SizedBox(height: 12),
            TextField(
                controller: commentCtrl,
                decoration: const InputDecoration(
                    labelText: "Комментарий (необязательно)",
                    border: OutlineInputBorder())),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                  child: SizedBox(
                      height: 56,
                      child: ElevatedButton.icon(
                          onPressed: () => _act(true),
                          icon: const Icon(Icons.check),
                          label: const Text("Приход",
                              style: TextStyle(fontSize: 18))))),
              const SizedBox(width: 10),
              Expanded(
                  child: SizedBox(
                      height: 56,
                      child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.blueGrey),
                          onPressed: () => _act(false),
                          icon: const Icon(Icons.flag),
                          label: const Text("Уход",
                              style: TextStyle(fontSize: 18))))),
            ]),
            const SizedBox(height: 8),
            OutlinedButton.icon(
                onPressed: () => _actBoth(),
                icon: const Icon(Icons.fast_forward),
                label: const Text("Уже уехали: приход + уход")),
            if (state.lastRecordInfo != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(children: [
                  Expanded(
                    child: Text("✔ Записано: ${state.lastRecordInfo}",
                        style: TextStyle(
                            fontSize: 12,
                            color: Colors.green.shade800,
                            fontWeight: FontWeight.w600)),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      final ok = await state.undoLastVisit();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text(ok
                              ? "Отметка отменена"
                              : "Отменять уже нечего")));
                    },
                    icon: const Icon(Icons.undo, size: 16),
                    label: const Text("Отменить", style: TextStyle(fontSize: 12)),
                  ),
                ]),
              ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
                onPressed: () async {
                  if (teamId == null) return;
                  final t = state.teams.firstWhere((e) => e.id == teamId);
                  final ok = await _confirm(
                    context,
                    title: "Ночёвка",
                    team: t.title,
                    cp: "Точка на треке (без КП)",
                    action: "Записать ночёвку",
                  );
                  if (!ok || !context.mounted) return;
                  await state.addNight(teamId!);
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text("Ночёвка добавлена")));
                },
                icon: const Icon(Icons.bedtime),
                label: const Text("Ночёвка команды")),
            if (queue.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text("Сейчас на КП (отсечка 30 мин):",
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 6),
              for (final entry in queue)
                Builder(builder: (_) {
                  final tid = entry.key.split('_').sublist(1).join('_');
                  final team = state.teams.where((t) => t.id == tid).toList();
                  if (team.isEmpty) return const SizedBox.shrink();
                  final elapsed = DateTime.now().difference(entry.value);
                  final left = const Duration(minutes: 30) - elapsed;
                  final warn = left.inMinutes < 5;
                  final mm = left.inMinutes.abs().toString().padLeft(2, '0');
                  final ss =
                      (left.inSeconds.abs() % 60).toString().padLeft(2, '0');
                  return Card(
                    color: warn ? Colors.orange.shade50 : Colors.blue.shade50,
                    child: ListTile(
                      title: Text(team.first.title,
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
                        onPressed: () async {
                          final ok = await _confirm(
                            context,
                            title: "Выпуск с КП",
                            team: team.first.title,
                            cp: "${safeCpId}. ${state.checkpoints.firstWhere((c) => c.id == safeCpId).name}",
                            action: "Записать уход",
                          );
                          if (!ok || !context.mounted) return;
                          await state.addVisit(
                              cpId: safeCpId, teamId: tid, isArrival: false);
                        },
                        child: const Text("Выпустить"),
                      ),
                    ),
                  );
                }),
            ],
            // маленькая кнопка снятия SOS (только если есть активный сигнал)
            if (state.teams.any((t) => t.status.contains('SOS'))) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  height: 30,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      foregroundColor: Colors.red.shade800,
                      side: BorderSide(color: Colors.red.shade300),
                      textStyle: const TextStyle(fontSize: 11),
                    ),
                    onPressed: () async {
                      final sos =
                          state.teams.where((t) => t.status.contains('SOS'));
                      final t = await showDialog<Team>(
                        context: context,
                        builder: (ctx) => SimpleDialog(
                          title: const Text("Снять сигнал SOS"),
                          children: [
                            for (final x in sos)
                              SimpleDialogOption(
                                onPressed: () => Navigator.pop(ctx, x),
                                child: Text(x.title),
                              ),
                          ],
                        ),
                      );
                      if (t != null) await state.clearSos(t.id);
                    },
                    icon: const Icon(Icons.check_circle_outline, size: 14),
                    label: const Text("снять SOS"),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            Row(children: [
              const Expanded(
                  child: Text("Журнал",
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
              TextButton.icon(
                  onPressed: state.clearLog,
                  icon: const Icon(Icons.clear_all, size: 18),
                  label: const Text("Очистить")),
            ]),
            const SizedBox(height: 4),
            for (final l in state.logEntries.take(60))
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(l, style: const TextStyle(fontSize: 13))),
          ],
        );
      },
    );
  }

  void _quickArrive(int cpIdToUse) {
    // быстрая кнопка идёт через тот же путь с подтверждением
    _act(true);
  }

  int _targetCp() {
    final state = widget.state;
    final serviced = state.servicedCheckpoints;
    return state.judgeCpId ??
        (serviced.any((c) => c.id == cpId) ? cpId! : serviced.first.id);
  }

  Future<void> _act(bool isArrival) async {
    final state = widget.state;
    final targetCp = _targetCp();
    if (teamId == null) return;

    // 1) жёсткая проверка: дубль / уход без прихода
    final block = state.checkVisit(
        cpId: targetCp, teamId: teamId!, isArrival: isArrival);
    if (block != null) {
      await _alert(context, "Запись невозможна", block);
      return;
    }

    // 2) подтверждение с крупным номером команды и названием КП
    final team = state.teams.firstWhere((e) => e.id == teamId);
    final cp = state.checkpoints.firstWhere((c) => c.id == targetCp);
    final warn = state.warnVisit(cpId: targetCp, teamId: teamId!);
    final ok = await _confirm(
      context,
      title: isArrival ? "ПРИХОД" : "УХОД",
      team: team.title,
      cp: "${cp.id}. ${cp.name}",
      action: isArrival ? "Записать приход" : "Записать уход",
      warning: warn,
    );
    if (!ok || !context.mounted) return;

    await state.addVisit(
        cpId: targetCp,
        teamId: teamId!,
        isArrival: isArrival,
        comment: commentCtrl.text.trim());
    commentCtrl.clear();
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(seconds: 4),
        content: Text("✔ ${state.lastRecordInfo ?? ''}")));
  }

  Future<void> _actBoth() async {
    final state = widget.state;
    final targetCp = _targetCp();
    if (teamId == null) return;
    final team = state.teams.firstWhere((e) => e.id == teamId);
    final cp = state.checkpoints.firstWhere((c) => c.id == targetCp);
    final ok = await _confirm(
      context,
      title: "ПРИХОД + УХОД",
      team: team.title,
      cp: "${cp.id}. ${cp.name}",
      action: "Записать оба времени",
      warning: "Оба времени получат текущее время. "
          "Если знаете точное время — записывайте по отдельности.",
    );
    if (!ok || !context.mounted) return;
    await state.addVisitBoth(
        cpId: targetCp, teamId: teamId!, comment: commentCtrl.text.trim());
    commentCtrl.clear();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("✔ ${state.lastRecordInfo ?? ''}")));
  }

  /// Крупное подтверждение: команда + КП + что именно пишем.
  Future<bool> _confirm(
    BuildContext context, {
    required String title,
    required String team,
    required String cp,
    required String action,
    String? warning,
  }) async {
    final res = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(title,
            style: const TextStyle(
                fontWeight: FontWeight.bold, color: Color(0xFF0E4A7A))),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("Команда",
                style: TextStyle(fontSize: 12, color: Colors.black54)),
            Text(team,
                style: const TextStyle(
                    fontSize: 26, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            const Text("Контрольный пункт",
                style: TextStyle(fontSize: 12, color: Colors.black54)),
            Text(cp,
                style: const TextStyle(
                    fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Text(
                widget.state.liveMode
                    ? "${widget.state.moscowNowFull} МСК"
                    : widget.state.liveClockLabel,
                style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0E4A7A))),
            const SizedBox(height: 4),
            Text(
                widget.state.liveMode
                    ? "московское время"
                    : "демо-время",
                style: const TextStyle(fontSize: 12, color: Colors.black54)),
            if (widget.state.zoneLooksWrong)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                    "⚠ Пояс телефона ${widget.state.deviceZoneLabel} — "
                    "время всё равно пишется по Москве.",
                    style: TextStyle(
                        fontSize: 11.5,
                        color: Colors.orange.shade900,
                        fontWeight: FontWeight.w600)),
              ),
            if (warning != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    border: Border.all(color: Colors.orange)),
                child: Text("⚠ $warning",
                    style: TextStyle(
                        fontSize: 13,
                        color: Colors.orange.shade900,
                        fontWeight: FontWeight.w600)),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text("ОТМЕНА"),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action.toUpperCase()),
          ),
        ],
      ),
    );
    return res ?? false;
  }

  Future<void> _alert(BuildContext context, String title, String body) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title,
            style: const TextStyle(
                fontWeight: FontWeight.bold, color: Colors.red)),
        content: Text(body, style: const TextStyle(fontSize: 15)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text("Понятно")),
        ],
      ),
    );
  }

  Future<void> _editSteward(BuildContext context, AppState state) async {
    final ctrl = TextEditingController(text: state.stewardName);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Кто судит?"),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
              labelText: "Фамилия судьи / волонтёра",
              border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text("Отмена")),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: const Text("Сохранить")),
        ],
      ),
    );
    if (res != null) await state.setSteward(res);
  }
}
