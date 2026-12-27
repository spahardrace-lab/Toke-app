import 'package:flutter/material.dart';
import '../config.dart';
import '../state/app_state.dart';
import '../state/update_service.dart';
import 'cp_editor.dart';
import 'race_setup_screen.dart';
import 'team_editor.dart';

/// Вкладка «Связь / Настройки»: команды, КП, обмен данными с базой.
class SettingsScreen extends StatefulWidget {
  final AppState state;
  final UpdateService updates;
  const SettingsScreen(
      {super.key, required this.state, required this.updates});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  int seg = 0; // 0 = команды, 1 = КП

  Future<void> _askSteward(BuildContext context, AppState state) async {
    final ctrl = TextEditingController(text: state.stewardName);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Кто судит на этом устройстве?"),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
              labelText: "Фамилия судьи / волонтёра",
              helperText: "Подписывает каждую отметку — видно, кто записал",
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

  Future<void> _restoreBackup(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Восстановить ведомость?'),
        content: const Text(
            'Текущие отметки, сходы и статусы будут заменены последней копией из базы.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Восстановить')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final err = await widget.state.restoreVisitsBackup();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(err ?? 'Ведомость восстановлена из бэкапа')));
  }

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
                  if (state.clockSkewWarning.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(state.clockSkewWarning,
                          style: TextStyle(
                              fontSize: 12, color: Colors.orange.shade900)),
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

          // ─────────── время: МСК и пояс телефона ───────────
          Card(
            color: state.zoneLooksWrong ? Colors.orange.shade50 : Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Icon(Icons.schedule,
                        color: state.zoneLooksWrong
                            ? Colors.orange.shade900
                            : const Color(0xFF0E4A7A)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text("Время: МОСКОВСКОЕ",
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Text("Сейчас в Москве: ${state.moscowNowFull}",
                      style: const TextStyle(
                          fontSize: 22, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text("Часовой пояс телефона: ${state.deviceZoneLabel}",
                      style: const TextStyle(fontSize: 12.5)),
                  const SizedBox(height: 4),
                  Text(
                    state.zoneLooksWrong
                        ? "Пояс телефона не московский — это НЕ страшно: "
                            "приложение всё равно пишет время по Москве. "
                            "Но если в телефоне вручную сбиты сами часы, "
                            "исправьте их: интернет-время в приложении "
                            "взять неоткуда."
                        : "Всё верно: время отметок совпадает с московским.",
                    style: TextStyle(
                        fontSize: 12,
                        color: state.zoneLooksWrong
                            ? Colors.orange.shade900
                            : Colors.black54),
                  ),
                ],
              ),
            ),
          ),

          // ─────────── боевой режим / защита от ошибок ───────────
          Card(
            color: state.liveMode ? Colors.blue.shade50 : Colors.orange.shade50,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Icon(state.liveMode ? Icons.shield : Icons.science,
                        color: state.liveMode
                            ? Colors.green.shade800
                            : Colors.orange.shade900),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                          state.liveMode
                              ? "Боевой режим: реальное время"
                              : "Демо: виртуальное время",
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ]),
                  const SizedBox(height: 6),
                  Text(
                    state.liveMode
                        ? "Отметки пишутся по часам телефона, тест-симуляция "
                            "выключена. Судья указывает фамилию — она попадает "
                            "в каждую отметку."
                        : "Идёт демонстрация: время виртуальное, доступна кнопка "
                            "«Тест» на карте.",
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text("Боевой режим"),
                    subtitle: const Text("Реальное время, без симуляции"),
                    value: state.liveMode,
                    onChanged: (v) async {
                      if (v) {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text("Включить боевой режим?"),
                            content: const Text(
                                "Время отметок пойдёт по часам телефона, "
                                "а симуляция отключится.\n\n"
                                "Проверьте, что на телефоне верные дата и время."),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text("Отмена")),
                              ElevatedButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text("Включить")),
                            ],
                          ),
                        );
                        if (ok != true) return;
                      }
                      await state.setMode(live: v);
                    },
                  ),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _askSteward(context, state),
                        icon: const Icon(Icons.badge, size: 18),
                        label: Text(state.stewardName.trim().isEmpty
                            ? "Указать судью"
                            : "Судья: ${state.stewardName}"),
                      ),
                    ),
                  ]),
                  if (state.liveMode)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        "Для проверки перед гонкой переключите в демо, "
                        "потом верните боевой режим.",
                        style: TextStyle(
                            fontSize: 11.5, color: Colors.blueGrey.shade700),
                      ),
                    ),
                ],
              ),
            ),
          ),

          // ─────────── организатор: настройка гонки ───────────
          Card(
            color: state.organizerUnlocked ? Colors.teal.shade50 : null,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Icon(
                        state.organizerUnlocked
                            ? Icons.lock_open
                            : Icons.admin_panel_settings_outlined,
                        color: state.organizerUnlocked
                            ? Colors.teal.shade800
                            : Colors.blueGrey),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                          state.organizerUnlocked
                              ? 'Организатор: доступ открыт'
                              : 'Организатор',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ]),
                  const SizedBox(height: 6),
                  Text(
                      'Гонка: «${state.raceTitle}»'
                      '${state.autonomousMode ? ' · автономный режим' : ''}',
                      style: const TextStyle(fontSize: 12.5)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 4, children: [
                    if (state.organizerUnlocked) ...[
                      OutlinedButton.icon(
                        onPressed: () async {
                          await Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => RaceSetupScreen(state: state)));
                          if (mounted) setState(() {});
                        },
                        icon: const Icon(Icons.tune, size: 18),
                        label: const Text('Настройка гонки'),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          state.lockOrganizer();
                          setState(() {});
                        },
                        icon: const Icon(Icons.lock_outline, size: 18),
                        label: const Text('Заблокировать'),
                      ),
                    ] else
                      FilledButton.icon(
                        onPressed: () async {
                          await openOrganizerArea(context, state);
                          if (mounted) setState(() {});
                        },
                        icon: const Icon(Icons.lock_open, size: 18),
                        label: const Text('Войти как организатор'),
                      ),
                  ]),
                  const SizedBox(height: 4),
                  Text(
                      'Название гонки, PIN организатора и автономный режим '
                      '(работа без базы) — здесь.',
                      style: TextStyle(
                          fontSize: 11, color: Colors.blueGrey.shade700)),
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
                    const SizedBox(height: 2),
                    Text(
                        "Это то, что прислали телефоны команд. «Принять» — "
                        "просто отметка «судья увидел» (в базе acked=true); "
                        "сама запись не меняется. Точки трека (kind 5) "
                        "обрабатываются автоматически.",
                        style: TextStyle(
                            fontSize: 11, color: Colors.blueGrey.shade700)),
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
                        trailing: (e.kind == 5 || e.id == null)
                            ? const SizedBox(
                                width: 52,
                                child: Text("авто",
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        fontSize: 11, color: Colors.black45)))
                            : TextButton(
                                onPressed: () => state.ackEvent(e.id!),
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
                      "код: ${t.id}\n${state.kmFor(t)} км • ${state.statusLabel(t)}"),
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
          const SizedBox(height: 14),
          // ─────────── отметки и бэкап ведомости ───────────
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Отметки и ведомость',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Звук и вибро при отметке'),
                    subtitle:
                        const Text('Щелчок подтверждает запись прихода/ухода'),
                    value: state.markFeedbackEnabled,
                    onChanged: state.setMarkFeedback,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Авто-бэкап ведомости'),
                    subtitle: const Text(
                        'После отметок копия уходит в базу (не чаще раза в минуту)'),
                    value: state.backupEnabled,
                    onChanged: state.setBackupEnabled,
                  ),
                  Text(
                    state.lastBackupAt == null
                        ? 'Последний бэкап: ещё не делался'
                        : 'Последний бэкап: ${_hms(state.lastBackupAt!)}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final err = await state.backupVisitsNow();
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text(
                                  err ?? 'Бэкап ведомости записан в базу')));
                        },
                        icon: const Icon(Icons.save_alt, size: 18),
                        label: const Text('Бэкап сейчас'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _restoreBackup(context),
                        icon: const Icon(Icons.settings_backup_restore,
                            size: 18),
                        label: const Text('Восстановить'),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
          ),
          // ─────────── рамки времени (старт и движение) ───────────
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Рамки времени (по Москве)',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Применять рамки времени'),
                    subtitle: const Text('Старт и движение — по расписанию'),
                    value: state.scheduleEnabled,
                    onChanged: (v) => state.setRaceSchedule(enabled: v),
                  ),
                  if (!state.scheduleEnabled) ...[
                    const Text('Рамки времени выключены',
                        style: TextStyle(
                            fontSize: 12, color: Colors.black54)),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () =>
                            state.setRaceSchedule(enabled: true),
                        icon: const Icon(Icons.schedule, size: 18),
                        label: const Text('Включить рамки времени'),
                      ),
                    ),
                  ] else ...[
                    Text(
                      'Рамки: старт ${state.startOpenLabel}–${state.startCloseLabel}'
                      ' · движение ${state.moveWindowLabel}',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'МСК (сейчас ${state.moscowNow.hour.toString().padLeft(2, '0')}:'
                      '${state.moscowNow.minute.toString().padLeft(2, '0')})',
                      style: const TextStyle(
                          fontSize: 12, color: Colors.black54),
                    ),
                    const Divider(height: 16),
                    _scheduleRow(
                        context, state, 'Старт: открытие',
                        state.startOpenLabel,
                        (v) => state.setRaceSchedule(startOpen: v)),
                    _scheduleRow(
                        context, state, 'Старт: закрытие',
                        state.startCloseLabel,
                        (v) => state.setRaceSchedule(startClose: v)),
                    _scheduleRow(
                        context, state, 'Выход (движение) с',
                        state.moveWindowLabel.split('–').first,
                        (v) => state.setRaceSchedule(moveFrom: v)),
                    const Padding(
                      padding: EdgeInsets.only(left: 14, bottom: 2),
                      child: Text('МСК. Время выхода можно поставить вручную.',
                          style: TextStyle(
                              fontSize: 11.5, color: Colors.black54)),
                    ),
                    _scheduleRow(
                        context, state, 'Выход (движение) до',
                        state.moveWindowLabel.split('–').last,
                        (v) => state.setRaceSchedule(moveTo: v)),
                    if (_moveStatus(state).isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(_moveStatus(state),
                          style: TextStyle(
                              fontSize: 12,
                              color: _moveStatus(state)
                                      .startsWith('Движение запрещено')
                                  ? Colors.orange.shade900
                                  : Colors.black54)),
                    ],
                  ],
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

  /// Статус движения: до окна — когда разрешено, после — что окно закрыто.
  String _moveStatus(AppState state) {
    if (!state.scheduleEnabled) return '';
    final now = state.moscowMinutesOfDay();
    final parts = state.moveWindowLabel.split('–');
    int toMin(String s) {
      final hm = s.split(':');
      return int.parse(hm[0]) * 60 + int.parse(hm[1]);
    }
    if (now < toMin(parts.first)) return 'Движение разрешено с ${parts.first}';
    if (now >= toMin(parts.last)) {
      return 'Движение запрещено: окно ${state.moveWindowLabel}';
    }
    return '';
  }

  Widget _scheduleRow(
    BuildContext context,
    AppState state,
    String title,
    String value,
    Future<void> Function(int) save,
  ) {
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(title, style: const TextStyle(fontSize: 13.5)),
      trailing: TextButton(
        onPressed: () async {
          final parts = value.split('–').first.split(':');
          final t = await showTimePicker(
            context: context,
            initialTime: TimeOfDay(
                hour: int.parse(parts[0]), minute: int.parse(parts[1])),
          );
          if (t == null) return;
          await save(t.hour * 60 + t.minute);
        },
        child:
            Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
    );
  }

  String _hms(DateTime d) =>
      "${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:${d.second.toString().padLeft(2, '0')}";
}
