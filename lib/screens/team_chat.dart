import 'package:flutter/material.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import 'team_editor.dart';

/// «Чат со штабом»: один поток сообщений команды и штаба.
/// Порядок как в мессенджерах — свежие внизу у поля ввода, старые наверху.
class TeamChatScreen extends StatefulWidget {
  final AppState state;
  final String teamId;
  const TeamChatScreen({super.key, required this.state, required this.teamId});

  @override
  State<TeamChatScreen> createState() => _TeamChatScreenState();
}

class _TeamChatScreenState extends State<TeamChatScreen> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    _ctrl.clear();
    final fromStaff =
        widget.state.role == AppRole.staff || widget.state.role == AppRole.judge;
    await widget.state.sendRiderComment(
      teamId: widget.teamId,
      memberIndex: widget.state.riderMemberIndex,
      comment: text,
      fromStaff: fromStaff,
    );
  }

  Future<void> _quick(String text, RiderMessageKind kind) async {
    await widget.state.sendRiderComment(
      teamId: widget.teamId,
      memberIndex: widget.state.riderMemberIndex,
      comment: text,
      kind: kind,
    );
    _snack('Отправлено: $text');
  }

  Color _kindBg(RiderMessageKind kind) {
    switch (kind) {
      case RiderMessageKind.stopped:
        return const Color(0xFFE5F5E9);
      case RiderMessageKind.broken:
        return const Color(0xFFFFF3E0);
      case RiderMessageKind.emergency:
        return const Color(0xFFFFEBEE);
      default:
        return Colors.white;
    }
  }

  bool get _canEdit =>
      widget.state.role == AppRole.staff || widget.state.role == AppRole.judge;

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        duration: const Duration(seconds: 3),
      ));
  }

  Future<void> _onLongPress(RiderMessage m) async {
    if (!_canEdit) {
      _snack('Правка доступна только штабу.');
      return;
    }
    if (!m.fromStaff) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.edit),
            title: const Text('Изменить сообщение'),
            onTap: () => Navigator.pop(sheetContext, 'edit'),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
            title: const Text('Удалить сообщение у всех'),
            onTap: () => Navigator.pop(sheetContext, 'delete'),
          ),
        ]),
      ),
    );
    if (action == 'edit') await _editDialog(m);
    if (action == 'delete') await _recallDialog(m);
  }

  Future<void> _editDialog(RiderMessage m) async {
    final ctrl = TextEditingController(text: m.text);
    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Изменить сообщение'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          minLines: 2,
          maxLines: 5,
          maxLength: 500,
          decoration: const InputDecoration(
              labelText: 'Текст сообщения', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Отмена')),
          ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Сохранить')),
        ],
      ),
    );
    final text = ctrl.text;
    ctrl.dispose();
    if (save != true || !mounted) return;
    if (text.trim().isEmpty) {
      _snack('Текст сообщения пуст.');
      return;
    }
    final err = await widget.state.editStaffNotice(m.id, text);
    if (!mounted) return;
    _snack(err ?? 'Сохранено: ${text.trim()}');
  }

  Future<void> _recallDialog(RiderMessage m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Удалить сообщение у всех?'),
        content:
            Text(m.text, maxLines: 6, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Отмена')),
          ElevatedButton(
            style:
                ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Удалить у всех'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await widget.state.recallStaffNotice(m.id);
    if (!mounted) return;
    _snack('ШТАБ: сообщение отменено');
  }

  Future<void> _ack(RiderMessage m) async {
    await widget.state.acknowledgeStaffNotice(
      messageId: m.id,
      teamId: widget.teamId,
    );
  }

  Widget _bubble(RiderMessage m) {
    final fromStaff = m.fromStaff;
    return GestureDetector(
      onLongPress: () => _onLongPress(m),
      child: Align(
      alignment: fromStaff ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 300),
        decoration: BoxDecoration(
          color: fromStaff ? const Color(0xFFDCEAF5) : _kindBg(m.kind),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.black12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (fromStaff)
              const Text('Штаб',
                  style: TextStyle(
                      fontSize: 10.5,
                      color: Colors.black45,
                      fontWeight: FontWeight.bold)),
            Text(m.text, style: const TextStyle(fontSize: 14.5)),
            if (m.recalled)
              const Text('Отменено штабом',
                  style: TextStyle(fontSize: 11, color: Colors.redAccent))
            else if (m.acked)
              const Text('Принял — подтверждено',
                  style: TextStyle(fontSize: 11, color: Colors.green))
            else if (m.needsAck)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: FilledButton(
                  onPressed: () => _ack(m),
                  child: const Text('ПРИНЯЛ'),
                ),
              ),
          ],
        ),
        ),
      ),
    );
  }

  /// SOS во всю ширину: команда, время, координаты и «снять» — сразу видно.
  Widget _sosBanner(Team team) {
    final state = widget.state;
    final time = state.sosTimeFor(team.id);
    final pos = state.sosPositionFor(team.id);
    final canClear = state.role == AppRole.staff || state.role == AppRole.judge;
    return Material(
      color: const Color(0xFFB3261E),
      child: InkWell(
        key: const Key('chat-sos-banner'),
        onTap: () => _sosDetails(team),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          child: Row(children: [
            const Icon(Icons.sos, color: Colors.white, size: 30),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('СИГНАЛ SOS — помощь команде',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 14)),
                Text(
                  [
                    if (time != null && time.isNotEmpty) time,
                    if (pos != null)
                      '${pos[0].toStringAsFixed(4)}, ${pos[1].toStringAsFixed(4)}',
                    if (time == null && pos == null) 'нажмите — детали сигнала',
                  ].join(' • '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
              ]),
            ),
            if (canClear)
              TextButton(
                key: const Key('chat-sos-clear'),
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (dialogContext) => AlertDialog(
                      title: const Text('Снять сигнал SOS?'),
                      content: Text(
                          'Команда «${team.title}». Снятие записывается в журнал '
                          'и уходит в базу — команда увидит, что помощь не нужна.'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(dialogContext, false),
                            child: const Text('Отмена')),
                        ElevatedButton(
                            onPressed: () => Navigator.pop(dialogContext, true),
                            child: const Text('Снять SOS')),
                      ],
                    ),
                  );
                  if (ok != true) return;
                  await state.clearSos(team.id);
                  _snack('Сигнал SOS снят.');
                },
                child: const Text('СНЯТЬ'),
              )
            else
              const Icon(Icons.chevron_right, color: Colors.white),
          ]),
        ),
      ),
    );
  }

  /// Детали сигнала: команда, время, координаты — и что с этим делать.
  void _sosDetails(Team team) {
    final state = widget.state;
    final time = state.sosTimeFor(team.id);
    final pos = state.sosPositionFor(team.id);
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(Icons.sos, color: Color(0xFFB3261E)),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(team.title,
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold))),
              ]),
              const SizedBox(height: 10),
              _detailRow('Сигнал', time ?? 'время неизвестно'),
              _detailRow('Координаты',
                  pos == null
                      ? 'не переданы (SOS без GPS)'
                      : '${pos[0].toStringAsFixed(5)}, ${pos[1].toStringAsFixed(5)}'),
              _detailRow('Километраж',
                  '${state.kmFor(team).toStringAsFixed(0)} км на маршруте'),
              _detailRow('Состояние', state.statusLabel(team)),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      showTeamSheet(context, state, team.id);
                    },
                    icon: const Icon(Icons.info_outline),
                    label: const Text('Вся инфа'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFB3261E)),
                    onPressed: () async {
                      Navigator.pop(sheetContext);
                      await state.clearSos(team.id);
                      _snack('Сигнал SOS снят.');
                    },
                    icon: const Icon(Icons.check),
                    label: const Text('Снять SOS'),
                  ),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _detailRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
              width: 96,
              child: Text(label,
                  style: const TextStyle(fontSize: 12, color: Colors.black54))),
          Expanded(
              child: Text(value,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.state,
      builder: (_, __) {
        final chat = widget.state.chatForTeam(widget.teamId);
        final team = widget.state.teams
            .where((t) => t.id == widget.teamId)
            .toList();
        final t = team.isEmpty ? null : team.first;
        final sos = t?.status.contains('SOS') ?? false;
        final km = t == null ? 0.0 : widget.state.kmFor(t);
        return Scaffold(
          appBar: AppBar(
            backgroundColor:
                sos ? const Color(0xFFB3261E) : const Color(0xFF0B2A4A),
            foregroundColor: Colors.white,
            titleSpacing: 0,
            // Название команды и её состояние — сразу, без лишних переходов.
            // Тап по шапке открывает карточку «вся инфа» (участники, отметки,
            // сход, трек), не выходя из чата.
            title: InkWell(
              key: const Key('chat-team-header'),
              onTap: t == null
                  ? null
                  : () => showTeamSheet(context, widget.state, widget.teamId),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(children: [
                      if (sos) ...[
                        const Icon(Icons.sos, size: 18, color: Colors.white),
                        const SizedBox(width: 5),
                      ],
                      Expanded(
                        child: Text(
                          t == null ? 'Команда' : t.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ]),
                    Text(
                      t == null
                          ? 'Чат со штабом'
                          : '${sos ? 'СОС активен' : widget.state.statusLabel(t)}'
                              ' • ${km.toStringAsFixed(0)} км • вся инфа ›',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              if (t != null)
                IconButton(
                  key: const Key('chat-team-info'),
                  tooltip: 'Вся информация о команде',
                  icon: const Icon(Icons.info_outline),
                  onPressed: () =>
                      showTeamSheet(context, widget.state, widget.teamId),
                ),
            ],
          ),
          body: Column(children: [
            if (sos && t != null) _sosBanner(t),
            Expanded(
              child: chat.isEmpty
                  ? const Center(
                      child: Text('Сообщений пока нет — напишите первым.',
                          style: TextStyle(color: Colors.black45)))
                  : ListView.builder(
                      reverse: true,
                      itemCount: chat.length,
                      itemBuilder: (_, i) => _bubble(chat[i]),
                    ),
            ),
            if (widget.state.role == AppRole.rider)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
                child: Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () =>
                          _quick('✅ Выполняю', RiderMessageKind.stopped),
                      style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.green.shade800,
                          side: BorderSide(color: Colors.green.shade400)),
                      child: const Text('✅ Выполняю',
                          style: TextStyle(fontSize: 12.5)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () =>
                          _quick('⚠️ Проблема', RiderMessageKind.broken),
                      style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.orange.shade800,
                          side: BorderSide(color: Colors.orange.shade400)),
                      child: const Text('⚠️ Проблема',
                          style: TextStyle(fontSize: 12.5)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () =>
                          _quick('🚨 Срочно', RiderMessageKind.emergency),
                      style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.red.shade800,
                          side: BorderSide(color: Colors.red.shade400)),
                      child: const Text('🚨 Срочно',
                          style: TextStyle(fontSize: 12.5)),
                    ),
                  ),
                ]),
              ),
            const Divider(height: 1),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      textInputAction: TextInputAction.send,
                      decoration: const InputDecoration(
                        hintText: 'Сообщение…',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: 'Отправить',
                    icon: const Icon(Icons.send),
                    onPressed: _send,
                  ),
                ]),
              ),
            ),
          ]),
        );
      },
    );
  }
}
