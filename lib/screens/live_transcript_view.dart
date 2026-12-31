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

/// What a [LiveTranscriptView] shows of each line.
enum LiveShow {
  /// What was said, its translation below it.
  both,

  /// What was said on the left, its translation on the right.
  columns,

  /// Only what was said, or only its translation.
  said,
  translated,
}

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
    this.controls,
    this.controlsHeight = 0,
    this.show = LiveShow.both,
    this.keepControls = false,
    this.still = false,
    this.translator,
    this.onFixTerm,
    this.onControls,
    this.guide,
  });
  final LiveTranscriber live;

  /// Null: a half of a split screen whose other half has them.
  final Widget? controls;
  final double controlsHeight;
  final LiveShow show;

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

  /// The controls came or went, for what shares the screen with this view.
  final ValueChanged<bool>? onControls;

  /// Fills the place for translations while it would be empty: what is
  /// missing and what to tap. Only where they have a place of their own.
  final Widget? guide;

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

  /// What [LiveTranscriptView.onControls] was told last.
  bool? _told;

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
    if (widget.keepControls || widget.controls == null) return;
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
    final gap = EdgeInsets.only(top: start && i > 0 ? 16 : 4);
    if (widget.show == LiveShow.translated) {
      return Padding(
        padding: gap,
        child: _translation(l, start: start),
      );
    }
    final line = Padding(
      padding: gap,
      child: Text.rich(
        TextSpan(
          children: [
            // The first line of a paragraph is set in a little.
            if (start)
              const WidgetSpan(
                child: SizedBox(key: ValueKey('indent'), width: 24),
              ),
            if (widget.live.heardOnDevice(l)) ...[
              if (start)
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Icon(
                      Icons.smartphone,
                      size: 14,
                      color: scheme.outline,
                      semanticLabel: t('heard_offline_mark'),
                    ),
                  ),
                ),
            ] else if (liveHasSpeakers(widget.live.provider))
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
    if (widget.show == LiveShow.said) return line;
    if (widget.show == LiveShow.columns) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: line),
          const SizedBox(width: 24),
          Expanded(
            child: Padding(padding: gap, child: _translation(l, named: true)),
          ),
        ],
      );
    }
    if (!translated) {
      return translator == null
          ? line
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [line, _untranslated(l, quiet: true)],
            );
    }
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

  /// The translation of [l] in a half of its own: dots while it is on its
  /// way, nothing when there is none. [start]: name who speaks, as beside
  /// what was said.
  /// [named]: who speaks, without the indent.
  Widget _translation(Segment l, {bool start = false, bool named = false}) {
    final translator = widget.translator;
    if (translator == null) return const SizedBox.shrink();
    if (l.translation == null) return _untranslated(l);
    final fix = widget.onFixTerm;
    return InkWell(
      onTap: fix == null ? null : () => fix(l),
      child: TranslationLine(
        l,
        framed: false,
        spans: [
          if (start) const WidgetSpan(child: SizedBox(width: 24)),
          if ((named || widget.show == LiveShow.translated) &&
              liveHasSpeakers(widget.live.provider) &&
              !widget.live.heardOnDevice(l))
            TextSpan(
              text: '${l.speaker}  ',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ...markedWords(
            l.translation!,
            translator.targetOf(l) ?? '',
            translator,
          ),
        ],
      ),
    );
  }

  /// Lets [child] keep to the left half when the right one is for
  /// translations.
  Widget _half(Widget child, {Widget? other}) => widget.show == LiveShow.columns
      ? Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: child),
            const SizedBox(width: 24),
            Expanded(child: other ?? const SizedBox.shrink()),
          ],
        )
      : child;

  /// The place for translations shows [LiveTranscriptView.guide] instead.
  bool get _guided => widget.guide != null;

  /// Said in the middle while there is nothing to read yet.
  String? _hint() {
    final live = widget.live;
    return widget.show != LiveShow.translated &&
            _lines.isEmpty &&
            live.interim.isEmpty &&
            live.work == LiveWork.idle
        ? t('live_waiting')
        : null;
  }

  /// Stands for a translation still to come.
  Widget _comes() => _grey('…');

  Widget _grey(String what) => Text(
    what,
    style: Theme.of(context).textTheme.bodyLarge
        ?.copyWith(height: 1.5, color: Theme.of(context).colorScheme.outline),
  );

  /// What stands where the translation of [l] is missing. With [quiet] only
  /// what the user can do something about.
  Widget _untranslated(Segment l, {bool quiet = false}) {
    final translator = widget.translator;
    if (translator == null || _guided) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    switch (translator.waitOf(l)) {
      case LineWait.failed:
        return InkWell(
          key: const ValueKey('translate_line_retry'),
          onTap: () => translator.retryLine(l),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Icon(Icons.refresh, size: 16, color: scheme.error),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    t('translate_line_failed'),
                    style: text.bodySmall?.copyWith(color: scheme.error),
                  ),
                ),
              ],
            ),
          ),
        );
      case LineWait.pending || LineWait.pack:
        return quiet ? const SizedBox.shrink() : _comes();
      case LineWait.nothing:
        // Numbers and the like read the same.
        return quiet ? const SizedBox.shrink() : _grey(l.text);
      case LineWait.unknown:
        return Text(
          t('translate_line_unknown'),
          key: const ValueKey('translate_line_unknown'),
          style: text.bodySmall?.copyWith(color: scheme.outline),
        );
    }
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
            child: Text.rich(
              TextSpan(
                children: [
                  if (i == 0) ..._speakingNow(context),
                  TextSpan(text: line),
                ],
              ),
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

  /// Who says the sentence going on now, when the service tells.
  List<InlineSpan> _speakingNow(BuildContext context) => [
    if (widget.live.interimSpeaker case final who when who.isNotEmpty)
      TextSpan(
        text: '$who  ',
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontStyle: FontStyle.normal,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
  ];

  /// The translation of the sentence going on now, for a service that
  /// translates while it hears.
  Widget _speakingTranslation({bool framed = true}) => TranslationLine(
    key: const ValueKey('live_translation_now'),
    Segment(speaker: '', text: '', start: 0, end: 0),
    framed: framed,
    spans: [
      if (!framed) ..._speakingNow(context),
      TextSpan(
        text: widget.live.interimTranslation,
        style: TextStyle(
          color: Theme.of(context).colorScheme.outline,
          fontStyle: FontStyle.italic,
        ),
      ),
    ],
  );

  /// The words going on now, with their translation where this view has one.
  Widget _now(BuildContext context) {
    final live = widget.live;
    final translated =
        widget.translator != null && live.interimTranslation.isNotEmpty;
    switch (widget.show) {
      case LiveShow.translated:
        return translated
            ? Padding(
                padding: const EdgeInsets.only(top: 4),
                child: _speakingTranslation(framed: false),
              )
            : const SizedBox.shrink();
      case LiveShow.columns when translated:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _spoken(context)),
            const SizedBox(width: 24),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: _speakingTranslation(framed: false),
              ),
            ),
          ],
        );
      case LiveShow.both when translated:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [_spoken(context), _speakingTranslation()],
        );
      default:
        return _half(
          _spoken(context),
          other: _guided
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: _comes(),
                ),
        );
    }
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
    final controls = widget.controls;
    final shown =
        _shown ||
        widget.keepControls ||
        controls == null ||
        media.accessibleNavigation;
    // Room for the controls below the text. It is only given back while
    // following: less room in the middle of a drag would end the drag.
    final roomy = shown || !_following;
    final slide = media.disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 200);
    final later = _lines.length - _pivot;
    final onlyTranslated = widget.show == LiveShow.translated;
    final side = widget.show == LiveShow.columns ? 12.0 : 20.0;
    final hint = _hint();
    if (_told != shown && widget.onControls != null) {
      _told = shown;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onControls?.call(shown);
      });
    }
    return Stack(
      children: [
        if (widget.show == LiveShow.columns)
          const Positioned.fill(
            child: Center(child: VerticalDivider(width: 1)),
          ),
        Positioned.fill(
          child: Listener(
            onPointerSignal: _onPointer,
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: Scrollbar(
                controller: _scroll,
                child: CustomScrollView(
                  key: ValueKey(
                    onlyTranslated ? 'live_translated' : 'live_text',
                  ),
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
                      padding: EdgeInsets.symmetric(horizontal: side),
                      sliver: SliverList.builder(
                        itemCount: later + 2,
                        itemBuilder: (c, k) => k < later
                            ? _line(c, _pivot + k)
                            : k > later
                            ? onlyTranslated
                                  ? const SizedBox.shrink()
                                  : _half(_waiting(live.work))
                            : live.interim.isEmpty
                            ? const SizedBox.shrink()
                            : _now(c),
                      ),
                    ),
                    SliverPadding(
                      key: _center,
                      padding: EdgeInsets.fromLTRB(side, 12, side, 0),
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
        if (hint != null)
          Positioned.fill(
            bottom: widget.controlsHeight,
            child: IgnorePointer(
              child: Row(
                children: [
                  Expanded(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          hint,
                          textAlign: TextAlign.center,
                          style: text.bodyMedium,
                        ),
                      ),
                    ),
                  ),
                  // The other half has the guide.
                  if (widget.show == LiveShow.columns) const Spacer(),
                ],
              ),
            ),
          ),
        if (widget.guide case final guide?)
          Positioned.fill(
            bottom: shown ? widget.controlsHeight : 0,
            child: Row(
              children: [
                if (widget.show == LiveShow.columns) const Spacer(),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(12),
                      child: guide,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (controls != null) _controls(controls, shown, slide),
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

  Widget _controls(Widget controls, bool shown, Duration slide) => Positioned(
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
                  child: controls,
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
  const TranslationLine(this.line, {super.key, this.spans, this.framed = true});
  final Segment line;

  /// Set in, with a line on its left. Not needed in a half of its own.
  final bool framed;

  /// The translation with its key words marked.
  final List<InlineSpan>? spans;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      margin: framed ? const EdgeInsets.only(top: 2, bottom: 6) : null,
      padding: framed ? const EdgeInsets.only(left: 10) : null,
      decoration: framed
          ? BoxDecoration(
              border: Border(
                left: BorderSide(color: scheme.tertiary, width: 3),
              ),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(children: spans ?? [TextSpan(text: line.translation)]),
            style: text.bodyLarge?.copyWith(
              height: framed ? 1.45 : 1.5,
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
