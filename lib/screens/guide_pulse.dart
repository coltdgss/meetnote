import 'package:material_ui/material_ui.dart';

/// Shows where to tap next: a glow beats around [child] a few times when
/// [active] turns on, then a steady ring stays until it turns off. The
/// beating ends within five seconds, so it never flashes at someone who
/// is reading, and it is left out when the device asks for less motion.
class GuidePulse extends StatefulWidget {
  const GuidePulse({
    super.key,
    required this.active,
    required this.child,
    this.radius = 24,
  });
  final bool active;
  final double radius;
  final Widget child;

  @override
  State<GuidePulse> createState() => _GuidePulseState();
}

class _GuidePulseState extends State<GuidePulse>
    with SingleTickerProviderStateMixin {
  static const _beats = 5;
  late final _beat = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  );

  void _start() {
    if (!widget.active || MediaQuery.disableAnimationsOf(context)) return;
    _beat.repeat(count: _beats);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_beat.isAnimating && _beat.value == 0) _start();
  }

  @override
  void didUpdateWidget(GuidePulse old) {
    super.didUpdateWidget(old);
    if (old.active == widget.active) return;
    _beat.reset();
    _start();
  }

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.tertiary;
    return AnimatedBuilder(
      animation: _beat,
      builder: (_, child) {
        // Out and gone again within one beat.
        final x = _beat.isAnimating ? Curves.easeOut.transform(_beat.value) : 0;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            boxShadow: [
              if (widget.active) ...[
                BoxShadow(
                  color: color.withValues(alpha: .55 * (1 - x)),
                  spreadRadius: 3 + 9.0 * x,
                ),
                BoxShadow(color: color, spreadRadius: 2.5),
              ],
            ],
          ),
          child: child,
        );
      },
      child: widget.child,
    );
  }
}
