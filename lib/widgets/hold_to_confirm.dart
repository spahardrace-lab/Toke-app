import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Кнопка, которую нужно УДЕРЖИВАТЬ [duration] секунд: пока держишь —
/// набегает шкала, отпустил раньше — ничего не произошло.
///
/// Зачем отдельный виджет: раньше SOS был сделан правильно (своя кнопка
/// со шкалой), а «Остановить трекер» — через GestureDetector поверх обычной
/// ElevatedButton. Жест проигрывал кнопке, и удержание не срабатывало:
/// трекер не останавливался. Теперь обе кнопки живут на одном механизме,
/// и ведут себя одинаково.
class HoldToConfirmButton extends StatefulWidget {
  /// Текст в спокойном состоянии, например «SOS • удерживать 2 с».
  final String label;

  /// Текст при удержании; по умолчанию «ДЕРЖИТЕ… 1.4 с».
  final String Function(String left)? holdingLabelBuilder;

  final IconData icon;
  final Color color;
  final bool enabled;
  final bool compact;
  final Duration duration;

  /// Высота кнопки. По умолчанию 56 (обычная) или 38 (compact).
  final double? height;

  final Future<void> Function() onConfirmed;

  const HoldToConfirmButton({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.onConfirmed,
    this.enabled = true,
    this.compact = false,
    this.duration = const Duration(seconds: 2),
    this.holdingLabelBuilder,
    this.height,
  });

  @override
  State<HoldToConfirmButton> createState() => _HoldToConfirmButtonState();
}

class _HoldToConfirmButtonState extends State<HoldToConfirmButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: widget.duration);
  bool _done = false;

  /// Кнопка уже убрана с экрана (например, стоп сработал и вместо неё
  /// показали «Запустить трекер»), а палец ещё не оторван. Без этого флага
  /// отпускание дёргало уже уничтоженный AnimationController и падало
  /// с «AnimationController.stop() called after dispose».
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    // Слушатель ставим один раз: иначе каждая попытка добавляла новый.
    _c.addStatusListener(_onStatus);
  }

  Future<void> _onStatus(AnimationStatus st) async {
    if (st != AnimationStatus.completed) return;
    await _confirm();
  }

  /// Действие выполняется один раз. Вызывается и по завершении шкалы,
  /// и при отпускании «почти у конца» (см. [_release]): иначе последние
  /// миллисекунды удержания уходили в отмену, и кнопка «не срабатывала».
  Future<void> _confirm() async {
    if (_done || _disposed) return;
    _done = true;
    HapticFeedback.mediumImpact();
    await widget.onConfirmed();
    if (!mounted || _disposed) return;
    _done = false;
    _c.reset();
  }

  @override
  void dispose() {
    _disposed = true;
    _c.removeStatusListener(_onStatus);
    _c.dispose();
    super.dispose();
  }

  void _start() {
    if (!widget.enabled || _done || _disposed || !mounted) return;
    HapticFeedback.selectionClick();
    _c.forward(from: 0);
  }

  /// Отпустили: если шкала почти добежала — это удержание, а не случайное
  /// касание. Иначе сбрасываем.
  void _release() {
    if (_done || _disposed || !mounted) return;
    if (_c.value >= 0.9) {
      _confirm();
    } else {
      _c.reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = widget.height ?? (widget.compact ? 38.0 : 56.0);
    // Listener, а не GestureDetector: жест-арена съедала удержание
    // (tap проигрывал long-press, приходил cancel и счётчик сбрасывался).
    // Сырые события указателя считают время с первого же касания.
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => _start(),
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) {
          final p = _c.value;
          final total = widget.duration.inMilliseconds / 1000.0;
          final left = (total - total * p).toStringAsFixed(1);
          return Container(
            height: height,
            decoration: BoxDecoration(
              color: widget.enabled
                  ? Color.lerp(widget.color.withOpacity(0.65), widget.color, p)
                  : Colors.grey.shade400,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Stack(
              children: [
                // Набегающая шкала: видно, сколько ещё держать.
                // Positioned.fill — чтобы ширину брать у самой кнопки,
                // а не у неограниченного Row (иначе NaN в layout).
                Positioned.fill(
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: p,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.22),
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(widget.icon,
                            color: Colors.white,
                            size: widget.compact ? 16 : 20),
                        SizedBox(width: widget.compact ? 4 : 8),
                        Flexible(
                          child: Text(
                            p > 0
                                ? (widget.holdingLabelBuilder?.call(left) ??
                                    "ДЕРЖИТЕ… $left с")
                                : widget.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: widget.compact ? 11 : 14),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
