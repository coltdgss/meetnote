import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../l10n.dart';

/// Three dots that rise one after another where the next words will appear:
/// someone is being heard, or a sentence is being written down.
///
/// Only shown while that is true, so that dots that move always mean the
/// app is at work. With animations turned off on the device they stand
/// still and the words beside them say it.
class ListeningDots extends StatefulWidget {
  const ListeningDots({super.key});

  @override
  State<ListeningDots> createState() => _ListeningDotsState();
}

class _ListeningDotsState extends State<ListeningDots>
    with SingleTickerProviderStateMixin {
  late final _beat = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) {
      _beat.stop();
    } else if (!_beat.isAnimating) {
      _beat.repeat();
    }
  }

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  /// How far dot [i] is up, 0 to 1: each one a little after the last, then
  /// all rest for a moment.
  double _up(int i) {
    final x = (_beat.value - i * .15) % 1;
    return x < .5 ? math.sin(x * 2 * math.pi) : 0;
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final dots = SizedBox(
      width: 36,
      height: 24,
      child: AnimatedBuilder(
        animation: _beat,
        builder: (_, _) => Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var i = 0; i < 3; i++)
              Transform.translate(
                offset: Offset(0, _still ? 0 : -5 * _up(i)),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: color.withValues(
                      alpha: _still ? 1 : .45 + .55 * _up(i),
                    ),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    return Semantics(
      label: t('live_working'),
      excludeSemantics: true,
      child: !_still
          ? dots
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                dots,
                const SizedBox(width: 10),
                Text(
                  t('live_working'),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
    );
  }
}
