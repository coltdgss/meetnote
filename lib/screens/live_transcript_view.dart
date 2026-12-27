import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models.dart';
import '../services/keep_meaning.dart';
import '../services/live_stt.dart';
import '../services/live_translate.dart';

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
    this.still = false,
    this.translator,
    this.onFixTerm,
  });
  final LiveTranscriber live;
  final Widget controls;
  final double controlsHeight;

  /// Holds the controls in place, e.g. while paused, so that going on is not
  /// forgotten.
  final bool keepControls;

  /// Nothing is recorded now (paused, stopping): the waiting dots stand
  /// still.
  final bool still;

  /// Shows its translation under each line; null: the transcript alone.
  final LiveTranslator? translator;

  /// A translated line was tapped, to correct one of its terms.
  final void Function(Segment line)? onFixTerm;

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
    final translator = widget.translator;
    final translated = translator != null && l.translation != null;
    final line = Padding(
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
            if (translated && l.lang != null)
              ...markedWords(l.text, l.lang!, translator)
            else
              TextSpan(text: l.text),
          ],
        ),
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.5),
      ),
    );
    if (!translated) return line;
    final fix = widget.onFixTerm;
    return InkWell(
      onTap: fix == null ? null : () => fix(l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          line,
          TranslationLine(
            l,
            spans: markedWords(
              l.translation!,
              translator.targetOf(l) ?? '',
              translator,
            ),
          ),
        ],
      ),
    );
  }

  /// Words of the sentence going on now. A line that is full already reads
  /// like the ones above; the one being filled is grey, as it may change.
  Widget _spoken(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.5);
    final lines = widget.live.interimLines;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, line) in lines.indexed)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              line,
              style: i < lines.length - 1
                  ? style
                  : style?.copyWith(
                      color: Theme.of(context).colorScheme.outline,
                      fontStyle: FontStyle.italic,
                    ),
            ),
          ),
      ],
    );
  }

  /// Where the next words will appear, while they are on their way.
  Widget _waiting(LiveWork work) => work == LiveWork.idle
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: WaitingDots(
            moving: !widget.still,
            label: t(
              widget.still
                  ? 'paused'
                  : work == LiveWork.writing
                  ? 'live_writing'
                  : 'live_hearing',
            ),
          ),
        );

  @override
  Widget build(BuildContext context) {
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
                        itemCount: later + 2,
                        itemBuilder: (c, k) => k < later
                            ? _line(c, _pivot + k)
                            : k > later
                            ? _waiting(live.work)
                            : live.interim.isEmpty
                            ? const SizedBox.shrink()
                            : _spoken(context),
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
        if (_lines.isEmpty &&
            live.interim.isEmpty &&
            live.work == LiveWork.idle)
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

/// Three dots that hop one after another: words are on their way. They stand
/// still when not [moving], or when the device asks for less motion.
class WaitingDots extends StatefulWidget {
  const WaitingDots({super.key, required this.moving, required this.label});
  final bool moving;
  final String label;

  @override
  State<WaitingDots> createState() => _WaitingDotsState();
}

class _WaitingDotsState extends State<WaitingDots>
    with SingleTickerProviderStateMixin {
  late final _run = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  void _sync() {
    if (widget.moving && !MediaQuery.disableAnimationsOf(context)) {
      if (!_run.isAnimating) _run.repeat();
    } else {
      _run.reset();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(WaitingDots old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  /// How far up dot [i] is, 0 to 1: each hops for half of the round, a
  /// little after the one before it.
  double _up(int i) {
    final x = (_run.value - i * .15) % 1.0;
    return _run.isAnimating && x < .5 ? math.sin(x * 2 * math.pi) : 0;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        RepaintBoundary(
          child: AnimatedBuilder(
            animation: _run,
            builder: (_, _) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < 3; i++)
                  Transform.translate(
                    offset: Offset(0, -6 * _up(i)),
                    child: Container(
                      width: 9,
                      height: 9,
                      margin: const EdgeInsets.only(right: 6),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: widget.moving
                            ? scheme.primary.withValues(
                                alpha: .45 + .55 * _up(i),
                              )
                            : scheme.outlineVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            widget.label,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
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

/// [text] with its key words in bold: terms, names and numbers, so the
/// reader finds the same ones in the line and in its translation.
List<InlineSpan> markedWords(String text, String lang, LiveTranslator t) {
  final out = <InlineSpan>[];
  var at = 0;
  for (final (a, b) in keyWords(text, lang, t.terms(), t.names)) {
    if (a > at) out.add(TextSpan(text: text.substring(at, a)));
    out.add(
      TextSpan(
        text: text.substring(a, b),
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    );
    at = b;
  }
  if (at < text.length) out.add(TextSpan(text: text.substring(at)));
  return out;
}

/// The translation of a line, set apart from what was really said.
class TranslationLine extends StatelessWidget {
  const TranslationLine(this.line, {super.key, this.spans});
  final Segment line;

  /// The translation with its key words marked.
  final List<InlineSpan>? spans;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.only(top: 2, bottom: 6),
      padding: const EdgeInsets.only(left: 10),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: scheme.tertiary, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(children: spans ?? [TextSpan(text: line.translation)]),
            style: text.bodyLarge?.copyWith(
              height: 1.45,
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (line.translationDoubt)
            Row(
              children: [
                Icon(Icons.help_outline, size: 14, color: scheme.error),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    t('translate_doubt'),
                    style: text.bodySmall?.copyWith(color: scheme.error),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
