import 'dart:async';

import 'package:flutter/material.dart';

import '../state/app_state.dart';

/// Полоса состояния связи с базой — под шапкой, над содержимым экрана.
///
/// Судья и штаб должны видеть без лишних слов:
///   • связи нет — события копятся в очереди и уйдут сами (красная);
///   • связь есть, есть что отправить — жёлтая со счётчиком;
///   • связь вернулась — короткое зелёное подтверждение, гаснет само.
class ConnectionBanner extends StatefulWidget {
  const ConnectionBanner({super.key, required this.state});

  final AppState state;

  @override
  State<ConnectionBanner> createState() => _ConnectionBannerState();
}

class _ConnectionBannerState extends State<ConnectionBanner> {
  Timer? _hideGreen;
  /// Какое восстановление уже показано и скрыто (без часов — в тестах
  /// FakeAsync не двигает DateTime.now, окно по времени там не работает).
  DateTime? _hiddenRestoredAt;

  @override
  void dispose() {
    _hideGreen?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.state,
      builder: (context, _) {
        final s = widget.state;
        // Автономный режим: сети нет по решению организатора, и это важно
        // понимать судье — данные живут только на этом телефоне.
        if (s.autonomousMode) {
          return _strip(
            color: const Color(0xFF4A3B8C),
            icon: Icons.wifi_off,
            title: 'АВТОНОМНЫЙ РЕЖИМ',
            subtitle: 'Всё на этом телефоне — база не используется',
          );
        }
        // Офлайн-сборка: сервера нет по построению — плашка не о чём.
        if (!s.onlineOverride) return const SizedBox.shrink();

        final queued = s.pendingQueue.length;

        if (!s.netOk) {
          return _strip(
            color: const Color(0xFFB3261E),
            icon: Icons.cloud_off,
            title: 'НЕТ СВЯЗИ С БАЗОЙ',
            subtitle: queued > 0
                ? 'События сохраняются ($queued) и отправятся сами'
                : 'События сохраняются и отправятся сами',
          );
        }

        if (queued > 0) {
          return _strip(
            color: const Color(0xFF8A5A00),
            icon: s.syncing ? Icons.sync : Icons.cloud_upload,
            title: s.syncing ? 'Отправка событий…' : 'Ожидают отправки: $queued',
            subtitle: s.syncing
                ? 'Связь есть — отправляем ($queued)'
                : 'Отправятся автоматически',
          );
        }

        final restoredAt = s.netRestoredAt;
        final green =
            restoredAt != null && restoredAt != _hiddenRestoredAt;
        if (green) {
          _hideGreen ??= Timer(const Duration(seconds: 4), () {
            if (mounted) {
              setState(() {
                _hiddenRestoredAt = restoredAt;
                _hideGreen = null;
              });
            }
          });
          return _strip(
            color: const Color(0xFF1B5E20),
            icon: Icons.cloud_done,
            title: 'Связь восстановлена',
            subtitle: 'События уходят на сервер',
          );
        }

        return const SizedBox.shrink();
      },
    );
  }

  Widget _strip({
    required Color color,
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Material(
      color: color,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: Row(
          children: [
            Icon(icon, size: 16, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
