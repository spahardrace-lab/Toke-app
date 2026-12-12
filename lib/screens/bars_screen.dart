import 'package:flutter/material.dart';
import '../state/app_state.dart';

class BarsScreen extends StatelessWidget {
  final AppState state;
  const BarsScreen({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (_, __) {
        final sorted = [...state.teams]
          ..sort((a, b) => state.kmFor(b).compareTo(state.kmFor(a)));
        final maxP = state.checkpoints.isEmpty
            ? 1.0
            : (state.checkpoints.length - 1).toDouble();
        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            const Text("Прогресс команд по маршруту",
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            const Text("от старта до финиша, реальные километры КП",
                style: TextStyle(fontSize: 12, color: Colors.black54)),
            const SizedBox(height: 12),
            for (final t in sorted)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                          child: Text(t.title,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold))),
                      if (t.status.contains("SOS"))
                        const Text("🆘 ",
                            style: TextStyle(
                                color: Colors.red,
                                fontWeight: FontWeight.bold)),
                      Text("${state.kmFor(t)} / 300 км",
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                    ]),
                    Padding(
                      padding: const EdgeInsets.only(top: 2, bottom: 2),
                      child: Text(state.statusLabel(t),
                          style: TextStyle(
                              fontSize: 11,
                              color: state.isWithdrawn(t)
                                  ? Colors.deepOrange.shade800
                                  : Colors.black54)),
                    ),
                    const SizedBox(height: 4),
                    Stack(children: [
                      Container(
                          height: 22,
                          decoration: BoxDecoration(
                              color: Colors.grey.shade200,
                              borderRadius: BorderRadius.circular(8))),
                      FractionallySizedBox(
                        widthFactor:
                            (t.progress / maxP).clamp(0.0, 1.0),
                        child: Container(
                            height: 22,
                            decoration: BoxDecoration(
                                color: Color(t.colorValue),
                                borderRadius: BorderRadius.circular(8))),
                      ),
                      for (int n = 0; n < t.nights.length; n++)
                        Positioned(
                            left: 20.0 + n * 14,
                            child: Container(
                                width: 8,
                                height: 22,
                                color: const Color(0xFF1E3A5F))),
                    ]),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
