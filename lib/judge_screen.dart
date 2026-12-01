import 'package:flutter/material.dart';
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

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final serviced = state.checkpoints.where((c) => c.serviced).toList();
    cpId ??= serviced.first.id;
    teamId ??= state.teams.first.id;

    return AnimatedBuilder(
      animation: state,
      builder: (_, __) => ListView(
        padding: const EdgeInsets.all(14),
        children: [
          const Text("Панель судьи на КП", style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          const Text("Выбери КП, команду и нажми Приход/Уход. В боевом APK это работает офлайн и синхронизируется позже.", style: TextStyle(color: Colors.black54)),
          const SizedBox(height: 14),
          DropdownButtonFormField<int>(
            initialValue: cpId,
            decoration: const InputDecoration(labelText: "Контрольный пункт", border: OutlineInputBorder()),
            items: serviced.map((c) => DropdownMenuItem(value: c.id, child: Text("${c.id}. ${c.name} (${c.km} км)"))).toList(),
            onChanged: (v) => setState(() => cpId = v),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: teamId,
            decoration: const InputDecoration(labelText: "Команда", border: OutlineInputBorder()),
            items: state.teams.map((t) => DropdownMenuItem(value: t.id, child: Text("${t.name} — ${t.kmPassed} км"))).toList(),
            onChanged: (v) => setState(() => teamId = v),
          ),
          const SizedBox(height: 12),
          TextField(controller: commentCtrl, decoration: const InputDecoration(labelText: "Комментарий (необязательно)", border: OutlineInputBorder())),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: ElevatedButton.icon(onPressed: () => _act(true), icon: const Icon(Icons.check), label: const Text("Приход"))),
            const SizedBox(width: 10),
            Expanded(child: ElevatedButton.icon(onPressed: () => _act(false), icon: const Icon(Icons.flag), label: const Text("Уход"))),
          ]),
          const SizedBox(height: 10),
          OutlinedButton.icon(onPressed: () {
            state.addNight(teamId!);
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Ночёвка добавлена")));
          }, icon: const Icon(Icons.bedtime), label: const Text("Ночёвка команды")),
          const SizedBox(height: 18),
          const Text("Журнал отметок", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 8),
          for (final l in state.logEntries) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(l)),
        ],
      ),
    );
  }

  void _act(bool isArrival) {
    widget.state.addVisit(cpId: cpId!, teamId: teamId!, isArrival: isArrival, comment: commentCtrl.text.trim());
    commentCtrl.clear();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(isArrival ? "Приход записан" : "Уход записан")));
  }
}
