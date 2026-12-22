import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models.dart' show fmtTime;
import 'record_screen.dart';
import '../services/record_habits.dart' show RecordSetup;

/// Keeps a recording going while the user looks at the rest of the app.
///
/// The recording screen lives above the app's own pages (see
/// [RecordingFrame]): going back hides it and a bar at the top of every
/// page shows the time and brings it back with one tap. Only Stop or
/// Discard end the recording.
class RecordingHost extends ChangeNotifier with WidgetsBindingObserver {
  RecordingHost._();

  static final instance = RecordingHost._();

  bool _attached = false;
  int _session = 0;
  RecordSetup? _setup;
  Completer<String?>? _done;
  bool _visible = false;
  final _nav = GlobalKey<NavigatorState>();

  /// Seconds recorded so far, for the bar.
  final seconds = ValueNotifier<int>(0);

  /// Whether the recording is paused, for the bar.
  final paused = ValueNotifier<bool>(false);

  /// A recording screen is open, shown or hidden.
  bool get active => _done != null;

  /// The recording screen is in front.
  bool get visible => active && _visible;

  /// Stops and saves the recording, set by the recording screen.
  void Function()? onStop;

  /// The app is about to close: a stopped recording is only saved, as its
  /// report would be cut off.
  bool closing = false;

  int get session => _session;
  RecordSetup? get setup => _setup;
  GlobalKey<NavigatorState> get navigatorKey => _nav;

  /// Listens to the system back button before the app's pages do, so
  /// back on the recording screen hides it instead of leaving the page
  /// underneath. Call once at start-up, before the app is built.
  void attach() {
    if (_attached) return;
    _attached = true;
    WidgetsBinding.instance.addObserver(this);
  }

  /// Opens the recording screen. Completes with the meeting id when the
  /// recording is stopped, or null when it is discarded or never started.
  /// While one recording runs, this brings it back instead.
  Future<String?> start(RecordSetup? setup) {
    final done = _done;
    if (done != null) {
      show();
      return done.future;
    }
    _session++;
    _setup = setup;
    seconds.value = 0;
    paused.value = false;
    _visible = true;
    final c = _done = Completer<String?>();
    notifyListeners();
    return c.future;
  }

  void show() {
    if (!active || _visible) return;
    _visible = true;
    notifyListeners();
  }

  /// Back to the app; the recording goes on.
  void hide() {
    if (!_visible) return;
    _visible = false;
    notifyListeners();
  }

  /// The recording screen closes for good.
  void end(String? meetingId) {
    final done = _done;
    if (done == null) return;
    _done = null;
    _visible = false;
    _setup = null;
    notifyListeners();
    done.complete(meetingId);
  }

  @override
  Future<bool> didPopRoute() async {
    if (!visible) return false;
    // Pages opened from the recording screen close first; on the
    // recording screen itself, back hides it (see RecordScreen).
    await _nav.currentState?.maybePop();
    return true;
  }
}

/// Wraps every page of the app: holds the recording screen above them and,
/// while it is hidden, the bar that brings it back.
class RecordingFrame extends StatelessWidget {
  const RecordingFrame({super.key, required this.child});

  final Widget child;

  static final _appKey = GlobalKey();

  /// Stands in for the recording screen in tests (no microphone there).
  @visibleForTesting
  static Widget Function(RecordSetup? setup)? screenForTest;

  @override
  Widget build(BuildContext context) {
    final host = RecordingHost.instance;
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) {
        final bar = host.active && !host.visible;
        return Stack(
          children: [
            Column(
              children: [
                if (bar) const _RecordingBar(),
                Expanded(
                  child: MediaQuery.removePadding(
                    context: context,
                    removeTop: bar,
                    child: KeyedSubtree(key: _appKey, child: child),
                  ),
                ),
              ],
            ),
            if (host.active)
              Positioned.fill(
                child: Offstage(
                  offstage: !host.visible,
                  child: TickerMode(
                    enabled: host.visible,
                    child: HeroControllerScope.none(
                      child: Navigator(
                        key: host.navigatorKey,
                        onGenerateInitialRoutes: (_, _) => [
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                screenForTest?.call(host.setup) ??
                                RecordScreen(
                                  key: ValueKey(host.session),
                                  setup: host.setup,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// "Recording 12:34 · Back to recording", at the top of every page while
/// the recording screen is hidden.
class _RecordingBar extends StatelessWidget {
  const _RecordingBar();

  @override
  Widget build(BuildContext context) {
    final host = RecordingHost.instance;
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.errorContainer,
      child: InkWell(
        onTap: host.show,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: ListenableBuilder(
              listenable: Listenable.merge([host.seconds, host.paused]),
              builder: (context, _) {
                final paused = host.paused.value;
                final style = TextStyle(
                  color: scheme.onErrorContainer,
                  fontWeight: FontWeight.w600,
                );
                return Row(
                  children: [
                    Icon(
                      paused ? Icons.pause_circle : Icons.fiber_manual_record,
                      size: 18,
                      color: paused ? scheme.onErrorContainer : scheme.error,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${t(paused ? 'paused' : 'recording')} · '
                      '${fmtTime(host.seconds.value)}',
                      style: style.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        t('rec_bar_back'),
                        style: style,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                      ),
                    ),
                    Icon(Icons.chevron_right, color: scheme.onErrorContainer),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
