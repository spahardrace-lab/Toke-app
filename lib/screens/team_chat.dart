import 'package:flutter/material.dart';
import '../models/models.dart';
import '../state/app_state.dart';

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

  Future<void> _ack(RiderMessage m) async {
    await widget.state.acknowledgeStaffNotice(
      messageId: m.id,
      teamId: widget.teamId,
    );
  }

  Widget _bubble(RiderMessage m) {
    final fromStaff = m.fromStaff;
    return Align(
      alignment: fromStaff ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 300),
        decoration: BoxDecoration(
          color: fromStaff ? const Color(0xFFDCEAF5) : Colors.white,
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
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.state,
      builder: (_, __) {
        final chat = widget.state.chatForTeam(widget.teamId);
        return Scaffold(
          appBar: AppBar(title: const Text('Чат со штабом')),
          body: Column(children: [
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
