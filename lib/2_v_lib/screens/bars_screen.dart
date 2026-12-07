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
        final sorted = [...state.teams]..sort((a, b) => b.progress.compareTo(a.progress));
        return ListView.builder(
          padding: const EdgeInsets.all(14),
          itemCount: sorted.length,
          itemBuilder: (_, i) {
            final t = sorted[i];
            final pct = (t.progress / 20).clamp(0.0, 1.0);
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                SizedBox(width: 130, child: Text(t.name, style: const TextStyle(fontWeight: FontWeight.bold))),
                Expanded(
                  child: Stack(children: [
                    Container(height: 22, decoration: BoxDecoration(color: Colors.grey.shade200, borderRadius: BorderRadius.circular(8))),
                    FractionallySizedBox(widthFactor: pct, child: Container(height: 22, decoration: BoxDecoration(color: Color(t.colorValue), borderRadius: BorderRadius.circular(8)))),
                    for (int n = 0; n < t.nights.length; n++)
                      Positioned(left: (n + 1) * 22.0, child: Container(width: 10, height: 22, color: const Color(0xFF1E3A5F))),
                  ]),
                ),
                const SizedBox(width: 10),
                SizedBox(width: 60, child: Text("${t.kmPassed} км", textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.bold))),
              ]),
            );
          },
        );
      },
    );
  }
}
