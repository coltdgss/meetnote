import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../platform.dart';
import '../settings.dart';
import 'recording_host.dart';

/// A "coach mark" on [child]: once, the first time it is on screen, the
/// whole page goes dark except [child], with [text] beside it, for a few
/// seconds. A tap anywhere closes it, and a tap on the lit spot also does
/// what the button does ([onTap]).
///
/// Each [id] is shown once (see Settings.hintsSeen); one hint at a time,
/// and not two in a row unless [follows] says it is the next step of the
/// same task. Never while a meeting is being recorded.
class Spotlight extends StatefulWidget {
  const Spotlight({
    super.key,
    required this.id,
    required this.text,
    required this.child,
    this.when = true,
    this.follows = false,
    this.radius = 24,
    this.onTap,
  });
  final String id;
  final String text;

  /// Whether now is the moment for it.
  final bool when;
  final bool follows;

  /// Corners of the lit spot.
  final double radius;
  final VoidCallback? onTap;
  final Widget child;

  /// Widget tests tap through pages: there it only shows when asked for.
  @visibleForTesting
  static bool enabled = !inFlutterTest;

  /// Forgets when the last hint was shown.
  @visibleForTesting
  static void reset() => _last = null;

  static bool _open = false;
  static DateTime? _last;

  /// Quiet time after a hint before an unrelated one may show.
  static const _gap = Duration(minutes: 1);

  @override
  State<Spotlight> createState() => _SpotlightState();
}

class _SpotlightState extends State<Spotlight> {
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    _plan();
  }

  @override
  void didUpdateWidget(Spotlight old) {
    super.didUpdateWidget(old);
    _plan();
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  bool get _wanted =>
      Spotlight.enabled &&
      widget.when &&
      !Settings.instance.hintsSeen.contains(widget.id);

  /// Waits for the page to stop moving (it slides in, cards load).
  void _plan() {
    if (!_wanted) {
      _wait?.cancel();
      _wait = null;
      return;
    }
    if (_wait?.isActive ?? false) return;
    _wait = Timer(const Duration(milliseconds: 700), _show);
  }

  Future<void> _show() async {
    if (!mounted || !_wanted || Spotlight._open) return;
    if (RecordingHost.instance.active) return;
    final last = Spotlight._last;
    if (!widget.follows &&
        last != null &&
        DateTime.now().difference(last) < Spotlight._gap) {
      return;
    }
    // Something else is in front (a dialog, another page).
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (MediaQuery.viewInsetsOf(context).bottom > 0) return;
    final nav = Navigator.of(context);
    final page = nav.context.findRenderObject();
    final box = context.findRenderObject();
    if (page is! RenderBox || box is! RenderBox || !box.hasSize) return;
    final spot = box.localToGlobal(Offset.zero, ancestor: page) & box.size;
    // Scrolled off, or only partly in view.
    if (spot.isEmpty || !(Offset.zero & page.size).contains(spot.topLeft)) {
      return;
    }
    if (spot.bottom > page.size.height || spot.right > page.size.width) return;
    Spotlight._open = true;
    unawaited(Settings.instance.seeHint(widget.id));
    try {
      final tapped = await nav.push(
        _SpotlightRoute(spot: spot, radius: widget.radius, text: widget.text),
      );
      if (tapped == true && mounted) widget.onTap?.call();
    } finally {
      Spotlight._open = false;
      Spotlight._last = DateTime.now();
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _SpotlightRoute extends PopupRoute<bool> {
  _SpotlightRoute({
    required this.spot,
    required this.radius,
    required this.text,
  });
  final Rect spot;
  final double radius;
  final String text;

  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => false;
  @override
  String? get barrierLabel => null;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 250);

  @override
  Widget buildPage(BuildContext context, Animation<double> a, _) =>
      FadeTransition(
        opacity: a,
        child: _SpotlightPage(
          route: this,
          spot: spot.inflate(6),
          radius: radius + 6,
          text: text,
        ),
      );
}

class _SpotlightPage extends StatefulWidget {
  const _SpotlightPage({
    required this.route,
    required this.spot,
    required this.radius,
    required this.text,
  });
  final _SpotlightRoute route;
  final Rect spot;
  final double radius;
  final String text;

  @override
  State<_SpotlightPage> createState() => _SpotlightPageState();
}

class _SpotlightPageState extends State<_SpotlightPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// How long it stays: a few seconds, with a quiet pulse on the spot.
  static const _stay = Duration(seconds: 6);
  static const _beats = 5;
  late final _time = AnimationController(vsync: this, duration: _stay);
  bool _started = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // A recording that starts by itself needs the whole screen.
    RecordingHost.instance.addListener(_close);
    _time.addStatusListener((s) {
      if (s == AnimationStatus.completed) _close();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // With a screen reader the text takes as long as it takes to read.
    if (!MediaQuery.accessibleNavigationOf(context)) _time.forward();
  }

  @override
  void didChangeMetrics() => _close(); // Turned or resized: the spot moved.

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    RecordingHost.instance.removeListener(_close);
    _time.dispose();
    super.dispose();
  }

  void _close([bool tapped = false]) {
    final route = widget.route;
    if (!mounted || !route.isActive) return;
    if (route.isCurrent) {
      Navigator.of(context).pop(tapped);
    } else {
      Navigator.of(context).removeRoute(route, tapped);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spot = widget.spot;
    final calm = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      container: true,
      liveRegion: true,
      button: true,
      onTap: _close,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTapUp: (d) => _close(spot.contains(d.localPosition)),
        child: LayoutBuilder(
          builder: (context, area) {
            final below = spot.center.dy < area.maxHeight / 2;
            final width = math.min(340.0, area.maxWidth - 32);
            final left = (spot.center.dx - width / 2)
                .clamp(16.0, area.maxWidth - width - 16)
                .toDouble();
            return Stack(
              children: [
                Positioned.fill(
                  child: AnimatedBuilder(
                    animation: _time,
                    builder: (_, _) => CustomPaint(
                      painter: _Dark(
                        spot: spot,
                        radius: widget.radius,
                        ring: theme.colorScheme.primaryContainer,
                        pulse: calm ? 0 : (_time.value * _beats) % 1,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: left,
                  width: width,
                  top: below ? spot.bottom + 20 : null,
                  bottom: below ? null : area.maxHeight - spot.top + 20,
                  child: Material(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(16),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(widget.text, style: theme.textTheme.titleSmall),
                          const SizedBox(height: 6),
                          Text(
                            t('spot_close'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The dark page with a hole over the spot and a ring around it.
class _Dark extends CustomPainter {
  _Dark({
    required this.spot,
    required this.radius,
    required this.ring,
    required this.pulse,
  });
  final Rect spot;
  final double radius;
  final Color ring;

  /// 0 to 1 within one beat.
  final double pulse;

  @override
  void paint(Canvas canvas, Size size) {
    RRect hole(double grow) => RRect.fromRectAndRadius(
      spot.inflate(grow),
      Radius.circular(radius + grow),
    );
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRRect(hole(0)),
      Paint()..color = Colors.black.withValues(alpha: .72),
    );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = ring;
    canvas.drawRRect(hole(0), line);
    if (pulse > 0) {
      canvas.drawRRect(
        hole(12 * pulse),
        line..color = ring.withValues(alpha: .6 * (1 - pulse)),
      );
    }
  }

  @override
  bool shouldRepaint(_Dark old) => old.pulse != pulse || old.spot != spot;
}
