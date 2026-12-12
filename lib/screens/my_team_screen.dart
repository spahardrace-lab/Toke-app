import 'package:flutter/material.dart';
import '../state/app_state.dart';

/// «МОЯ КОМАНДА» — экран гонщика: только своё, без служебной информации.
class MyTeamScreen extends StatefulWidget {
  final AppState state;
  const MyTeamScreen({super.key, required this.state});

  @override
  State<MyTeamScreen> createState() => _MyTeamScreenState();
}

class _MyTeamScreenState extends State<MyTeamScreen> {
  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return AnimatedBuilder(
      animation: state,
      builder: (_, __) {
        final team = state.myTeam;
        if (team == null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.my_location, size: 48, color: Color(0xFF0E4A7A)),
                  const SizedBox(height: 12),
                  const Text("Укажите свою команду",
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  const Text(
                      "Это устройство будет показывать только вашу команду.",
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.black54)),
                  const SizedBox(height: 20),
                  for (final t in state.teams)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          onPressed: () => state.setMyTeam(t.id),
                          child: Text(t.title),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        }

        final stats = state.statsFor(team);
        final track = state.liveTracks[team.id] ?? [];
        final km = state.kmFor(team);
        final total = state.checkpoints.isEmpty
            ? 300.0
            : state.checkpoints.last.km.toDouble();
        final nextCp = state.nextCp(team);

        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            // ── своя команда ──
            Card(
              color: const Color(0xFF0B2A4A),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(team.title,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text(state.statusLabel(team),
                        style: const TextStyle(color: Colors.white70)),
                    const SizedBox(height: 10),
                    Text("$km из ${total.toStringAsFixed(0)} км",
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: total <= 0 ? 0 : (km / total).clamp(0.0, 1.0),
                        minHeight: 10,
                        backgroundColor: Colors.white24,
                        valueColor:
                            const AlwaysStoppedAnimation(Colors.lightBlueAccent),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                        track.isEmpty
                            ? "GPS выключен — включите трекер, чтобы штаб видел вас"
                            : "GPS работает • точек в треке: ${track.length}",
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 12)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),

            // ── следующий КП ──
            if (nextCp != null)
              Card(
                color: Colors.amber.shade50,
                child: ListTile(
                  leading: const Icon(Icons.flag, color: Colors.orange),
                  title: Text("Следующий КП: ${nextCp.id}. ${nextCp.name}",
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(
                      "${nextCp.km} км от старта • до него ${(nextCp.km - km).clamp(0, 999)} км"
                      "${nextCp.stopMin > 0 ? " • стоянка ${nextCp.stopMin} мин" : ""}"),
                ),
              ),
            const SizedBox(height: 10),

            // ── свои отметки ──
            const Text("Ваши отметки",
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 6),
            if (team.visits.isEmpty)
              const Text("Пока нет отметок",
                  style: TextStyle(color: Colors.black54)),
            for (final v in team.visits)
              Builder(builder: (_) {
                final cp = state.checkpoints.where((c) => c.id == v.cpId).toList();
                if (cp.isEmpty) return const SizedBox.shrink();
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                      v.departure != null
                          ? Icons.check_circle
                          : Icons.radio_button_checked,
                      color: v.departure != null
                          ? Colors.green
                          : Colors.orange),
                  title: Text("${cp.first.id}. ${cp.first.name}"),
                  subtitle: Text(
                      "приход ${v.arrival ?? '—'} • уход ${v.departure ?? '—'}"),
                );
              }),

            const SizedBox(height: 10),
            Text("Последняя связь: ${stats.lastSeen}",
                style: const TextStyle(fontSize: 12, color: Colors.black54)),
            TextButton.icon(
              onPressed: () => state.setMyTeam(null),
              icon: const Icon(Icons.swap_horiz, size: 16),
              label: const Text("Сменить команду"),
            ),
          ],
        );
      },
    );
  }
}
