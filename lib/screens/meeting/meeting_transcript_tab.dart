part of '../meeting_screen.dart';

class _TranscriptTab extends StatefulWidget {
  const _TranscriptTab({
    required this.m,
    required this.seek,
    required this.edit,
    required this.dismiss,
    required this.renameSpeakers,
    required this.changeSpeaker,
    required this.delete,
    required this.merge,
    required this.split,
  });
  final Meeting m;
  final void Function(Object?) seek;
  final VoidCallback renameSpeakers;
  final void Function(int) changeSpeaker;
  final void Function(int) edit;
  final void Function(Doubt) dismiss;
  final void Function(int) delete;
  final void Function(int) merge;
  final void Function(int) split;

  @override
  State<_TranscriptTab> createState() => _TranscriptTabState();
}

class _TranscriptTabState extends State<_TranscriptTab> {
  /// Show only the lines worth a second listen.
  bool _onlyDoubts = false;

  /// Speaker labels to show; empty shows everyone.
  final Set<String> _only = {};

  static String _doubtLabel(Doubt d) => switch (d.kind) {
    'sound' => '${t('doubt_sound')}: ${d.text} → ${d.hint}?',
    'latin' => '${d.text} = ${d.hint}?',
    'unknown' => '${t('doubt_unknown')}: ${d.text}',
    _ => [
      t('doubt_unsure'),
      if (d.text.isNotEmpty) ': ${d.text}',
      if (d.hint.isNotEmpty) ' (${d.hint})',
    ].join(),
  };

  /// Play, edit, look up or rename, from a long press or right click on a line.
  Future<void> _lineActions(int i, SpeakerInfo who) async {
    final s = widget.m.segments[i];
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: SpeakerAvatar(who),
                title: Text(who.display),
                subtitle: Text('#${i + 1} · ${fmtTime(s.start)}'),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.play_arrow),
                title: Text(t('play_from_here')),
                onTap: () {
                  Navigator.pop(c);
                  widget.seek(s.start);
                },
              ),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: Text(t('edit_segment')),
                onTap: () {
                  Navigator.pop(c);
                  widget.edit(i);
                },
              ),
              ListTile(
                leading: const Icon(Icons.call_split),
                title: Text(t('split_line')),
                onTap: () {
                  Navigator.pop(c);
                  widget.split(i);
                },
              ),
              if (i + 1 < widget.m.segments.length)
                ListTile(
                  leading: const Icon(Icons.merge),
                  title: Text(t('merge_next')),
                  onTap: () {
                    Navigator.pop(c);
                    widget.merge(i);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: Text(t('delete_line')),
                onTap: () {
                  Navigator.pop(c);
                  widget.delete(i);
                },
              ),
              if (!isPlayEdition)
                ListTile(
                  leading: const Icon(Icons.translate),
                  title: Text(t('dict_lookup')),
                  onTap: () {
                    Navigator.pop(c);
                    showWordsInText(context, s.text);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.swap_horiz),
                title: Text(t('change_speaker')),
                onTap: () {
                  Navigator.pop(c);
                  widget.changeSpeaker(i);
                },
              ),
              ListTile(
                leading: const Icon(Icons.badge_outlined),
                title: Text(t('rename_speakers')),
                onTap: () {
                  Navigator.pop(c);
                  widget.renameSpeakers();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    if (m.segments.isEmpty) return _empty(null);
    final speakers = meetingSpeakers(m);
    final byLabel = {for (final s in speakers) s.label: s};
    final byLine = <int, List<Doubt>>{};
    for (final d in m.doubts) {
      byLine.putIfAbsent(d.line, () => []).add(d);
    }
    final lines = [
      for (var i = 0; i < m.segments.length; i++)
        if ((!_onlyDoubts || byLine.containsKey(i)) &&
            (_only.isEmpty || _only.contains(m.segments[i].speaker)))
          i,
    ];
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w400,
    );
    // With the keyboard open the tab can get very short: the panel and
    // banners then scroll on their own instead of overflowing the screen.
    return LayoutBuilder(
      builder: (context, box) => Column(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: box.maxHeight * .6),
            child: SingleChildScrollView(
              child: Column(
                children: [
                  _SpeakerPanel(
                    speakers: speakers,
                    selected: _only,
                    onToggle: (l) => setState(
                      () => _only.contains(l) ? _only.remove(l) : _only.add(l),
                    ),
                    onRename: widget.renameSpeakers,
                  ),
                  if (m.segments.any((s) => s.translation != null))
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
                      child: Row(
                        spacing: 12,
                        children: [
                          TranslateCredit(
                            byPc: m.translatedOnPc,
                            byAi: m.translatedByAi,
                            byDeviceToo: m.translatedOffline,
                          ),
                          Expanded(
                            child: Text(
                              t('translate_machine'),
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (byLine.isNotEmpty)
                    Material(
                      color: scheme.tertiaryContainer,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 2, 8, 2),
                        child: Row(
                          children: [
                            Icon(
                              Icons.hearing,
                              size: 18,
                              color: scheme.onTertiaryContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                t('doubt_count')
                                    .replaceAll('{n}', '${byLine.length}'),
                                style: TextStyle(
                                  color: scheme.onTertiaryContainer,
                                ),
                              ),
                            ),
                            FilterChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(t('doubt_only')),
                              selected: _onlyDoubts,
                              onSelected: (v) =>
                                  setState(() => _onlyDoubts = v),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(8, 8, 12, 24),
              itemCount: lines.length + 2,
              itemBuilder: (_, n) {
                if (n == 0) return SpeakerPlansCard(m: m);
                final k = n - 1;
                if (k == lines.length) {
                  return Column(
                    children: [
                      TranscriptFeedback(m: m),
                      const Padding(
                        padding: EdgeInsets.only(top: 16),
                        child: Center(child: Watermark()),
                      ),
                    ],
                  );
                }
                final i = lines[k];
                final s = m.segments[i];
                final who = byLabel[s.speaker]!;
                final color = who.color(context);
                // A new block starts when the speaker changes or lines were
                // skipped by a filter; the name is shown once per block.
                final first =
                    k == 0 ||
                    m.segments[lines[k - 1]].speaker != s.speaker ||
                    lines[k - 1] != i - 1;
                final doubts = byLine[i] ?? const <Doubt>[];
                return InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => widget.seek(s.start),
                  onLongPress: () => _lineActions(i, who),
                  onSecondaryTap: () => _lineActions(i, who),
                  child: Padding(
                    padding: EdgeInsets.only(top: first ? 10 : 0, bottom: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Gutter: avatar at the start of a block, time after.
                        SizedBox(
                          width: 44,
                          child: first
                              ? Padding(
                                  padding: const EdgeInsets.only(
                                    left: 4,
                                    top: 2,
                                  ),
                                  child: Align(
                                    alignment: Alignment.topLeft,
                                    child: SpeakerAvatar(who, size: 30),
                                  ),
                                )
                              : Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    fmtTime(s.start),
                                    textAlign: TextAlign.center,
                                    style: muted?.copyWith(fontSize: 10),
                                  ),
                                ),
                        ),
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              border: Border(
                                left: BorderSide(
                                  color: doubts.isEmpty
                                      ? color.withValues(alpha: .35)
                                      : scheme.tertiary,
                                  width: doubts.isEmpty ? 2 : 3,
                                ),
                              ),
                            ),
                            padding: const EdgeInsets.fromLTRB(10, 2, 0, 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (first)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 2),
                                    child: Text.rich(
                                      TextSpan(
                                        children: [
                                          TextSpan(
                                            text: who.display,
                                            style: TextStyle(
                                              color: color,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          TextSpan(
                                            text:
                                                '   ${fmtTime(s.start)} · #${i + 1}',
                                            style: muted,
                                          ),
                                          if (inSpans(m.deviceSpans, s))
                                            TextSpan(
                                              text:
                                                  ' · ${t('heard_offline_mark')}',
                                              style: muted,
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                Text(s.text, style: theme.textTheme.bodyMedium),
                                if (s.translation != null) TranslationLine(s),
                                if (s.original != null)
                                  Text(
                                    '${t('original_text')}: ${s.original}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      decoration: TextDecoration.lineThrough,
                                    ),
                                  ),
                                if (doubts.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Wrap(
                                      spacing: 4,
                                      runSpacing: 4,
                                      children: [
                                        for (final d in doubts)
                                          InputChip(
                                            visualDensity:
                                                VisualDensity.compact,
                                            avatar: Icon(
                                              d.kind == 'unsure'
                                                  ? Icons.hearing
                                                  : Icons.help_outline,
                                              size: 16,
                                            ),
                                            label: Text(
                                              _doubtLabel(d),
                                              style: theme.textTheme.bodySmall,
                                            ),
                                            onPressed: () => widget.edit(i),
                                            deleteButtonTooltipMessage: t(
                                              'doubt_ok',
                                            ),
                                            onDeleted: () => widget.dismiss(d),
                                          ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Who spoke and for how long: a share bar and one chip per speaker.
/// Tapping a chip shows only that speaker's lines.
class _SpeakerPanel extends StatelessWidget {
  const _SpeakerPanel({
    required this.speakers,
    required this.selected,
    required this.onToggle,
    required this.onRename,
  });
  final List<SpeakerInfo> speakers;
  final Set<String> selected;
  final void Function(String) onToggle;
  final VoidCallback onRename;

  @override
  Widget build(BuildContext context) {
    final total = speakers.fold<double>(0, (a, s) => a + s.seconds);
    final scheme = Theme.of(context).colorScheme;
    final guessed = speakers.any((s) => s.name == null && s.guess != null);
    return Material(
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (total > 0)
              Padding(
                padding: const EdgeInsets.only(right: 8, bottom: 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: SizedBox(
                    height: 6,
                    child: Row(
                      children: [
                        for (final s in speakers)
                          if (s.seconds > 0)
                            Expanded(
                              flex: (s.seconds * 10).round().clamp(1, 1 << 30),
                              child: Container(
                                color: s
                                    .color(context)
                                    .withValues(
                                      alpha:
                                          selected.isEmpty ||
                                              selected.contains(s.label)
                                          ? 1
                                          : .25,
                                    ),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: DragRow(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final s in speakers)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: FilterChip(
                                visualDensity: VisualDensity.compact,
                                showCheckmark: false,
                                selected: selected.contains(s.label),
                                avatar: SpeakerAvatar(s, size: 22),
                                labelPadding: const EdgeInsets.only(
                                  left: 2,
                                  right: 4,
                                ),
                                label: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      total > 0
                                          ? '${s.display}  ${(s.seconds * 100 / total).round()}%'
                                          : s.display,
                                    ),
                                    if (s.source == 'voice') ...[
                                      const SizedBox(width: 4),
                                      Icon(
                                        Icons.graphic_eq,
                                        size: 14,
                                        color: s.color(context),
                                      ),
                                    ],
                                  ],
                                ),
                                onSelected: (_) => onToggle(s.label),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: t('rename_speakers'),
                  visualDensity: VisualDensity.compact,
                  icon: Badge(
                    isLabelVisible: guessed,
                    smallSize: 8,
                    child: const Icon(Icons.badge_outlined),
                  ),
                  onPressed: onRename,
                ),
              ],
            ),
            if (guessed)
              Padding(
                padding: const EdgeInsets.only(top: 2, right: 8),
                child: Text(
                  t('speaker_guess_banner'),
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
