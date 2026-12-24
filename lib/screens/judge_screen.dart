import 'dart:async';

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
  Timer? _secTick;

  @override
  void initState() {
    super.initState();
    // Секундный тик очереди: «Осталось mm:ss» на карточке «Выпустить»
    // должно идти само, а не подскакивать раз в 15–60 секунд вместе с
    // notifyListeners (баг 24.12: «время не обновляется в реале»).
    _secTick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || widget.state.activeCpTimers.isEmpty) return;
      setState(() {});
    });
  }

  @override
  void dispose() {
    _secTick?.cancel();
    super.dispose();
  }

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
        if (teamId == null || !state.teams.any((t) => t.id == teamId)) {
          teamId = state.teams.isNotEmpty ? state.teams.first.id : null;
        }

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
            Card(
              color: state.raceStarted ? Colors.blue.shade50 : Colors.amber.shade50,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: state.raceStarted
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Общий старт: ${state.raceStartLabel} МСК',
                              style: const TextStyle(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 4),
                          Text('${state.teamStartTimes.length} из ${state.teams.length} команд стартовали'),
                          Text(state.startWindowStatus,
                              style: TextStyle(
                                  color: state.startWindowOpen ? Colors.deepOrange.shade800 : Colors.black54,
                                  fontWeight: FontWeight.w600)),
                          const Text('Не стартовавшие по истечении 30 минут автоматически получат сход на КП1.',
                              style: TextStyle(fontSize: 11, color: Colors.black54)),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Общий старт гонки',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 4),
                          Text('Стартовая точка: ${state.startCheckpoint?.name ?? 'КП1'} • окно выхода — 30 минут.'),
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              icon: const Icon(Icons.flag),
                              label: const Text('Объявить старт для всех команд'),
                              onPressed: () async {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (dialogContext) => AlertDialog(
                                    title: const Text('Объявить общий старт?'),
                                    content: const Text('Всем командам одновременно начнётся 30-минутное окно выхода. Не отметившиеся команды автоматически получат сход на КП1.'),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Отмена')),
                                      ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('СТАРТ')),
                                    ],
                                  ),
                                );
                                if (ok != true || !context.mounted) return;
                                final saved = await state.startRace();
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                    content: Text(saved ? 'Общий старт зафиксирован: ${state.raceStartLabel} МСК' : 'Не удалось объявить старт.')));
                              },
                            ),
                          ),
                        ],
                      ),
              ),
            ),
            if (state.role == AppRole.staff)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('Системные сообщения гонщикам',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      const Text('Рассылка всем командам. Срочные сообщения требуют подтверждения «Принял».',
                          style: TextStyle(fontSize: 12, color: Colors.black54)),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () => _composeStaffNotice(context, state),
                        icon: const Icon(Icons.campaign),
                        label: const Text('Новое сообщение всем гонщикам'),
                      ),
                      for (final notice in state.staffNoticeHistory.take(3))
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(notice.urgent ? Icons.priority_high : Icons.info_outline,
                              color: notice.urgent ? Colors.deepOrange : Colors.blueGrey),
                          title: Text('${notice.urgent ? 'СРОЧНО • ' : ''}${notice.timeLabel}',
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(notice.text, maxLines: 2, overflow: TextOverflow.ellipsis),
                          trailing: notice.urgent
                              ? Text('${state.noticeAckCount(notice.id)}/${state.noticeTargetCount(notice.id)}',
                                  style: const TextStyle(fontWeight: FontWeight.bold))
                              : null,
                        ),
                    ],
                  ),
                ),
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
                isExpanded: true,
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
                          child: Text("${t.title} — ${state.kmFor(t)} км • ${state.statusLabel(t)}")))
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
            if (teamId != null) ...[
              const SizedBox(height: 8),
              Builder(builder: (context) {
                final selected = state.teams.firstWhere((t) => t.id == teamId);
                final lastCp = state.lastTakenCheckpointFor(selected);
                final alreadyWithdrawn = selected.withdrawalCpId != null;
                final finished = selected.status.startsWith('Финиш');
                final cpLabel = lastCp == null
                    ? '—'
                    : '${lastCp.shortName.isNotEmpty ? lastCp.shortName : lastCp.name} (${lastCp.km} км)';
                final buttonLabel = alreadyWithdrawn
                    ? state.statusLabel(selected)
                    : finished
                        ? 'Команда уже финишировала'
                        : 'Сход • последний КП: $cpLabel';
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (state.teamHasStarted(selected.id))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text('Старт отмечен ${state.teamStartLabel(selected.id)} МСК',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.green.shade800, fontWeight: FontWeight.w600)),
                      ),
                    if (state.raceStarted && !state.teamHasStarted(selected.id) &&
                        !alreadyWithdrawn && !finished)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: OutlinedButton.icon(
                          onPressed: state.startWindowOpen ? _actStart : null,
                          icon: const Icon(Icons.play_arrow),
                          label: Text(state.startWindowOpen
                              ? 'Отметить старт команды'
                              : 'Окно старта закрыто'),
                        ),
                      ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.deepOrange.shade800,
                        side: BorderSide(color: Colors.deepOrange.shade400),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: alreadyWithdrawn || finished ? null : _actWithdrawal,
                      icon: const Icon(Icons.flag_circle_outlined),
                      label: Text(buttonLabel),
                    ),
                    if (alreadyWithdrawn && selected.withdrawalTime != null)
                      Text('Зафиксировано ${selected.withdrawalTime} МСК',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 11, color: Colors.black54)),
                  ],
                );
              }),
            ],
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
                  if (!state.lastRecordInfo!.contains('СХОД') &&
                      !state.lastRecordInfo!.contains('СТАРТ'))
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

  Future<void> _composeStaffNotice(BuildContext context, AppState state) async {
    final controller = TextEditingController();
    var urgent = false;
    final send = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Сообщение всем командам'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                minLines: 2,
                maxLines: 5,
                maxLength: 500,
                onChanged: (_) => setDialogState(() {}),
                decoration: const InputDecoration(
                    labelText: 'Текст сообщения', border: OutlineInputBorder()),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: urgent,
                onChanged: (value) => setDialogState(() => urgent = value ?? false),
                title: const Text('Срочно • потребовать подтверждение'),
                subtitle: const Text('У гонщиков появится заметная плашка и звуковой сигнал.'),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Отмена')),
            ElevatedButton.icon(
              onPressed: controller.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(dialogContext, true),
              icon: const Icon(Icons.send),
              label: const Text('Разослать'),
            ),
          ],
        ),
      ),
    );
    final text = controller.text;
    controller.dispose();
    if (send != true || text.trim().isEmpty || !context.mounted) return;
    final id = await state.sendStaffNotice(text, urgent: urgent);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(id == null
            ? (state.teams.isEmpty
                ? 'Не нашёл получателей этого сообщения.'
                : 'Не удалось разослать сообщение.')
            : 'Сообщение поставлено в рассылку всем командам.')));
  }

  Future<void> _actStart() async {
    final state = widget.state;
    if (teamId == null) return;
    final team = state.teams.firstWhere((item) => item.id == teamId);
    final cp = state.startCheckpoint;
    if (cp == null) return;
    final ok = await _confirm(
      context,
      title: 'СТАРТ КОМАНДЫ',
      team: team.title,
      cp: '${cp.id}. ${cp.name}',
      action: 'Записать фактический выход',
      warning: 'Отметка должна соответствовать реальному выходу с КП1. Окно закрывается через 30 минут после общего старта.',
    );
    if (!ok || !context.mounted) return;
    final saved = await state.markTeamStarted(team.id);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(saved
            ? 'Старт команды записан: ${state.teamStartLabel(team.id)} МСК'
            : 'Не удалось записать старт: окно могло закрыться или команда уже получила сход.')));
  }

  Future<void> _actWithdrawal() async {
    final state = widget.state;
    if (teamId == null) return;
    final team = state.teams.firstWhere((e) => e.id == teamId);
    final cp = state.lastTakenCheckpointFor(team);
    if (cp == null) {
      await _alert(context, 'Сход не записан', 'В справочнике нет контрольных пунктов.');
      return;
    }
    final ok = await _confirm(
      context,
      title: 'СХОД С ДИСТАНЦИИ',
      team: team.title,
      cp: '${cp.id}. ${cp.name} (${cp.km} км)',
      action: 'Зафиксировать сход',
      warning: 'В итогах сохранится последний КП с отмеченным приходом. Отметки следующих КП остаются доступны.',
    );
    if (!ok || !context.mounted) return;
    final saved = await state.markTeamWithdrawal(team.id);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(saved
          ? 'Сход записан: ${state.statusLabel(team)}'
          : 'Сход не записан: команда уже финишировала или сход отмечен ранее.'),
    ));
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
