import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models.dart';
import '../services/live_stt.dart';

/// Silence between two lines from which the second starts a new paragraph.
/// A line of its own already ends after half a second.
const paragraphGapSec = 1.5;

/// Whether line [i] of [lines] begins a paragraph: the first one, another
/// speaker, or words after a noticeable pause.
bool startsParagraph(List<Segment> lines, int i) =>
    i == 0 ||
    lines[i].speaker != lines[i - 1].speaker ||
    lines[i].start - lines[i - 1].end >= paragraphGapSec;

/// What live transcription heard so far, over the whole screen, newest at
/// the bottom.
///
/// It follows the newest line until the user scrolls up; from then on new
/// lines are added below without moving what is being read. [controls] lie
/// over the bottom edge: they slide away by themselves while the text runs
/// or is read, and come back when the user pulls to the very end or taps
/// the small button there.
class LiveTranscriptView extends StatefulWidget {
  const LiveTranscriptView({
    super.key,
    required this.live,
    required this.controls,
    required this.controlsHeight,
    this.keepControls = false,
    this.onTap,
  });
  final LiveTranscriber live;
  final Widget controls;
  final double controlsHeight;

  /// Holds the controls in place, e.g. while paused, so that going on is not
  /// forgotten.
  final bool keepControls;
  final VoidCallback? onTap;

  /// How long the controls stay before they slide away.
  static const controlsFor = Duration(seconds: 6);

  @override
  State<LiveTranscriptView> createState() => _LiveTranscriptViewState();
}

class _LiveTranscriptViewState extends State<LiveTranscriptView> {
  final _scroll = ScrollController();
  final _center = GlobalKey();
  Timer? _hide;
  bool _shown = true;

  /// At the newest line, and staying there.
  bool _following = true;

  /// Lines before this one grow upwards from the centre of the scroll view,
  /// the later ones downwards. It stands still while the user reads, so
  /// added lines leave the reading position alone.
  int _pivot = 0;

  List<Segment> get _lines => widget.live.lines;

  @override
  void initState() {
    super.initState();
    _pivot = _lines.length;
    _toEnd();
    _arm();
  }

  @override
  void didUpdateWidget(LiveTranscriptView old) {
    super.didUpdateWidget(old);
    if (_following || _pivot > _lines.length) _pivot = _lines.length;
    if (widget.keepControls != old.keepControls) {
      _shown = true;
      _arm();
    }
  }

  @override
  void dispose() {
    _hide?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  /// Starts the time after which the controls slide away.
  void _arm() {
    _hide?.cancel();
    if (widget.keepControls) return;
    _hide = Timer(LiveTranscriptView.controlsFor, () {
      if (!mounted) return;
      // Nothing to read yet: the room is not needed.
      if (_lines.isEmpty) return _arm();
      setState(() => _shown = false);
    });
  }

  void _show() {
    if (!_shown) setState(() => _shown = true);
    _arm();
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && _scroll.hasClients) {
      _scroll.jumpTo(_scroll.position.minScrollExtent);
    }
  });

  void _latest() {
    setState(() {
      _following = true;
      _pivot = _lines.length;
    });
    _toEnd();
    _show();
  }

  bool _onScroll(ScrollNotification n) {
    if (n is OverscrollNotification) {
      // Pulled on at the very end.
      if (n.overscroll < 0 && n.dragDetails != null) _show();
    } else if (n is ScrollUpdateNotification) {
      final away = n.metrics.pixels - n.metrics.minScrollExtent;
      if (away <= 1 && !_following) {
        setState(() {
          _following = true;
          _pivot = _lines.length;
        });
        _show();
      } else if (away > 12 && _following) {
        setState(() {
          _following = false;
          if (!widget.keepControls) _shown = false;
        });
      }
    }
    return false;
  }

  /// A mouse wheel turned on at the very end sends no scroll of its own.
  void _onPointer(PointerSignalEvent e) {
    if (e is PointerScrollEvent && e.scrollDelta.dy > 0 && _following) _show();
  }

  Widget _line(BuildContext context, int i) {
    final l = _lines[i];
    final start = startsParagraph(_lines, i);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(top: start && i > 0 ? 16 : 4),
      child: Text.rich(
        TextSpan(
          children: [
            // The first line of a paragraph is set in a little.
            if (start)
              const WidgetSpan(
                child: SizedBox(key: ValueKey('indent'), width: 24),
              ),
            if (liveHasSpeakers(widget.live.provider))
              TextSpan(
                text: '${l.speaker}  ',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: scheme.primary,
                ),
              ),
            TextSpan(text: l.text),
          ],
        ),
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final live = widget.live;
    final media = MediaQuery.of(context);
    // Someone using a screen reader cannot pull: nothing hides from them.
    final shown = _shown || widget.keepControls || media.accessibleNavigation;
    // Room for the controls below the text. It is only given back while
    // following: less room in the middle of a drag would end the drag.
    final roomy = shown || !_following;
    final slide = media.disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 200);
    final later = _lines.length - _pivot;
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: Listener(
              onPointerSignal: _onPointer,
              child: NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: Scrollbar(
                  controller: _scroll,
                  child: CustomScrollView(
                    key: const ValueKey('live_text'),
                    controller: _scroll,
                    reverse: true,
                    center: _center,
                    physics: const _StayAtEnd(
                      parent: AlwaysScrollableScrollPhysics(
                        parent: ClampingScrollPhysics(),
                      ),
                    ),
                    slivers: [
                      // Before the centre: from it down to the bottom.
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: roomy ? widget.controlsHeight + 12 : 64,
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        sliver: SliverList.builder(
                          itemCount: later + 1,
                          itemBuilder: (c, k) => k < later
                              ? _line(c, _pivot + k)
                              : live.interim.isEmpty
                              ? const SizedBox.shrink()
                              : Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    live.interim,
                                    style: text.bodyLarge?.copyWith(
                                      height: 1.5,
                                      color: scheme.outline,
                                      fontStyle: FontStyle.italic,
                                    ),
                                  ),
                                ),
                        ),
                      ),
                      SliverPadding(
                        key: _center,
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                        sliver: SliverList.builder(
                          itemCount: _pivot,
                          itemBuilder: (c, k) => _line(c, _pivot - 1 - k),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_lines.isEmpty && live.interim.isEmpty)
          Positioned.fill(
            bottom: widget.controlsHeight,
            child: IgnorePointer(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    t('live_waiting'),
                    textAlign: TextAlign.center,
                    style: text.bodyMedium,
                  ),
                ),
              ),
            ),
          ),
        _controls(shown, slide),
        if (!shown || !_following)
          AnimatedPositioned(
            duration: slide,
            right: 12,
            bottom: 8 + (shown ? widget.controlsHeight : 0),
            child: IconButton.filledTonal(
              key: const ValueKey('live_more'),
              constraints: const BoxConstraints(minWidth: 64, minHeight: 44),
              tooltip: t(_following ? 'rec_show_controls' : 'rec_to_latest'),
              icon: Icon(
                _following ? Icons.keyboard_arrow_up : Icons.arrow_downward,
              ),
              onPressed: _following ? _show : _latest,
            ),
          ),
      ],
    );
  }

  Widget _controls(bool shown, Duration slide) => Positioned(
    left: 0,
    right: 0,
    bottom: 0,
    height: widget.controlsHeight,
    child: ClipRect(
      child: AnimatedSlide(
        key: const ValueKey('live_controls'),
        offset: Offset(0, shown ? 0 : 1),
        duration: slide,
        child: IgnorePointer(
          ignoring: !shown,
          child: ExcludeSemantics(
            excluding: !shown,
            child: ExcludeFocus(
              excluding: !shown,
              child: Listener(
                onPointerDown: (_) => _arm(),
                child: Material(
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(20),
                  ),
                  child: widget.controls,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Keeps the view at the newest line when text is added or its room
/// changes, within the same frame. Anywhere else the position is left alone.
class _StayAtEnd extends ScrollPhysics {
  const _StayAtEnd({super.parent});

  @override
  _StayAtEnd applyTo(ScrollPhysics? ancestor) =>
      _StayAtEnd(parent: buildParent(ancestor));

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) =>
      // [oldPosition] has the pixels of the last layout; a drag since then
      // is only in the new one.
      newPosition.pixels <= oldPosition.minScrollExtent + 1
      ? newPosition.minScrollExtent
      : super.adjustPositionForNewDimensions(
          oldPosition: oldPosition,
          newPosition: newPosition,
          isScrolling: isScrolling,
          velocity: velocity,
        );
}
