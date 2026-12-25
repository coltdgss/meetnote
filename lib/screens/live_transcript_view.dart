import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../languages.dart';
import '../models.dart';
import '../services/live_stt.dart';
import 'widgets.dart' show quickLangLabel;

/// Silence between two lines from which the second starts a new paragraph.
/// A line of its own already ends after half a second.
const paragraphGapSec = 1.5;

/// Whether line [i] of [lines] begins a paragraph: the first one, another
/// speaker, another language, or words after a noticeable pause.
bool startsParagraph(List<Segment> lines, int i) =>
    i == 0 ||
    lines[i].speaker != lines[i - 1].speaker ||
    (lines[i].lang != null &&
        lines[i - 1].lang != null &&
        lines[i].lang != lines[i - 1].lang) ||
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
    this.translate,
    this.show = 'both',
    this.columns = false,
  });
  final LiveTranscriber live;
  final Widget controls;
  final double controlsHeight;

  /// Holds the controls in place, e.g. while paused, so that going on is not
  /// forgotten.
  final bool keepControls;
  final VoidCallback? onTap;

  /// The two languages translated into each other, e.g. vi+ja; null when
  /// the meeting is only transcribed.
  final String? translate;

  /// Of a translated meeting: tr (translation), both or orig (as spoken).
  final String show;

  /// Original and translation side by side rather than one above the other.
  final bool columns;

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

  /// Languages of the pair, in its order.
  late final List<String> _pair = spokenParts(widget.translate);

  /// A line of a translated meeting. The translation is what is read, so it
  /// is the larger one; the words as spoken stay in sight to check them.
  Widget _translated(BuildContext context, int i) {
    final l = _lines[i];
    final start = startsParagraph(_lines, i);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final to = l.lang == null || !_pair.contains(l.lang)
        ? null
        : _pair.firstWhere((x) => x != l.lang, orElse: () => l.lang!);
    return Padding(
      padding: EdgeInsets.only(top: start && i > 0 ? 16 : 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (start)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: l.speaker,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: scheme.primary,
                      ),
                    ),
                    if (l.lang case final from?)
                      TextSpan(
                        text:
                            '   ${quickLangLabel(from)}'
                            '${to == null ? '' : ' → ${quickLangLabel(to)}'}',
                      ),
                  ],
                ),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          // A third language is not translated: shown as it was said.
          if (l.translation == null && to == null)
            Text(l.text, style: _bodyStyle(theme))
          else
            _both(theme, l.text, l.translation ?? '…'),
        ],
      ),
    );
  }

  TextStyle? _bodyStyle(ThemeData theme) =>
      theme.textTheme.bodyLarge?.copyWith(height: 1.5);

  /// [original] and [translation] as chosen in [LiveTranscriptView.show].
  /// [heard] is text still being heard: faint, as it may change.
  Widget _both(
    ThemeData theme,
    String original,
    String translation, {
    bool heard = false,
  }) {
    final scheme = theme.colorScheme;
    final italic = heard ? FontStyle.italic : null;
    final spoken = Text(
      original,
      style: widget.show == 'orig'
          ? _bodyStyle(
              theme,
            )?.copyWith(fontStyle: italic, color: heard ? scheme.outline : null)
          : theme.textTheme.bodyMedium?.copyWith(
              height: 1.5,
              fontStyle: italic,
              color: heard ? scheme.outline : scheme.onSurfaceVariant,
            ),
    );
    final other = Text(
      translation,
      style: theme.textTheme.titleMedium?.copyWith(
        fontSize: 18,
        height: 1.45,
        fontWeight: FontWeight.w600,
        fontStyle: italic,
        color: heard ? scheme.outline : null,
      ),
    );
    return switch (widget.show) {
      'tr' => other,
      'orig' => spoken,
      _ when widget.columns => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: spoken),
          const SizedBox(width: 24),
          Expanded(child: other),
        ],
      ),
      _ => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [other, spoken],
      ),
    };
  }

  /// The words still being heard, below the last line.
  Widget _interim(BuildContext context) {
    final live = widget.live;
    final theme = Theme.of(context);
    if (live.interim.isEmpty && live.interimTranslation.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: widget.translate != null
          ? _both(
              theme,
              live.interim,
              live.interimTranslation.isEmpty ? '…' : live.interimTranslation,
              heard: true,
            )
          : Text(
              live.interim,
              style: _bodyStyle(theme)?.copyWith(
                color: theme.colorScheme.outline,
                fontStyle: FontStyle.italic,
              ),
            ),
    );
  }

  Widget _line(BuildContext context, int i) {
    if (widget.translate != null) return _translated(context, i);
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
                          itemBuilder: (c, k) =>
                              k < later ? _line(c, _pivot + k) : _interim(c),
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
