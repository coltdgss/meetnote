part of '../meeting_screen.dart';

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.error, required this.onRetry});
  final String error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.errorContainer,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Icon(Icons.error, color: scheme.onErrorContainer),
          const SizedBox(width: 12),
          Expanded(
            child: ErrorNote(
              error,
              color: scheme.onErrorContainer,
              recordingKept: true,
            ),
          ),
          if (isPlayEdition && Account.instance.outOfMinutes)
            TextButton(
              onPressed: () => openPlans(context, 'quota'),
              child: Text(t('plan_see')),
            )
          else
            TextButton(onPressed: onRetry, child: Text(t('retry'))),
        ],
      ),
    );
  }
}

class _PlayerBar extends StatelessWidget {
  const _PlayerBar({required this.player});
  final AudioPlayer player;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            StreamBuilder<PlayerState>(
              stream: player.playerStateStream,
              builder: (_, snap) {
                final playing = snap.data?.playing ?? false;
                return IconButton(
                  icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                  onPressed: playing ? player.pause : player.play,
                );
              },
            ),
            Expanded(
              child: StreamBuilder<Duration>(
                stream: player.positionStream,
                builder: (_, snap) {
                  final pos = snap.data ?? Duration.zero;
                  final total = player.duration ?? Duration.zero;
                  final max = total.inMilliseconds.toDouble();
                  return Row(
                    children: [
                      Expanded(
                        child: Slider(
                          value: max <= 0
                              ? 0
                              : pos.inMilliseconds
                                    .clamp(0, max.toInt())
                                    .toDouble(),
                          max: max <= 0 ? 1 : max,
                          onChanged: (v) =>
                              player.seek(Duration(milliseconds: v.round())),
                        ),
                      ),
                      Text(
                        '${fmtTime(pos.inSeconds)} / ${fmtTime(total.inSeconds)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tells the user which parts of the meeting were recorded without sound,
/// e.g. because a phone call took the microphone. One line until opened, and
/// never tall enough to push the report off the screen.
class _MicGapsBanner extends StatefulWidget {
  const _MicGapsBanner({required this.gaps, required this.seek});
  final List<MicGap> gaps;
  final Future<void> Function(Object?) seek;

  @override
  State<_MicGapsBanner> createState() => _MicGapsBannerState();
}

class _MicGapsBannerState extends State<_MicGapsBanner> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final gaps = widget.gaps;
    // A quiet meeting is only worth a note; a microphone taken away is not.
    final lost = gaps.any((g) => g.reason != 'no_sound');
    final color = lost ? scheme.onErrorContainer : scheme.onSurfaceVariant;
    final total = gaps.fold<double>(0, (a, g) => a + g.end - g.start);
    return Material(
      color: lost ? scheme.errorContainer : scheme.surfaceContainerHigh,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            key: const ValueKey('mic_gaps'),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                children: [
                  Icon(Icons.mic_off, size: 18, color: color),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${t('mic_gaps_title')} ${gaps.length} (${fmtTime(total)})',
                      style: TextStyle(color: color),
                    ),
                  ),
                  Icon(
                    _open ? Icons.expand_less : Icons.expand_more,
                    color: color,
                  ),
                ],
              ),
            ),
          ),
          if (_open)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 120),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final g in gaps)
                      ActionChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          '${fmtTime(g.start)}–${fmtTime(g.end)} · ${t('gap_${g.reason}')}',
                        ),
                        onPressed: () => widget.seek(g.start),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Parts the device heard while the live service could not be reached. They
/// are used as they are; [provider] (null: not possible) can do one again.
class _DeviceSpansBanner extends StatelessWidget {
  const _DeviceSpansBanner({
    required this.spans,
    required this.seek,
    required this.provider,
    required this.busy,
    required this.onAgain,
  });
  final List<MicGap> spans;
  final Future<void> Function(Object?) seek;
  final String? provider;
  final bool busy;
  final void Function(MicGap) onAgain;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final again = provider == null
        ? null
        : t('rehear_online').replaceAll('{p}', providerLabel(provider!));
    return Material(
      key: const ValueKey('device_spans'),
      color: scheme.surfaceContainerHigh,
      child: ExpansionTile(
        dense: true,
        shape: const Border(),
        leading: const Icon(Icons.smartphone, size: 18),
        title: Text(
          t('heard_offline')
              .replaceAll('{n}', '${spans.length}')
              .replaceAll(
                '{time}',
                fmtTime(spans.fold<double>(0, (a, g) => a + g.end - g.start)),
              ),
        ),
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 160),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 8),
              children: [
                for (final g in spans)
                  ListTile(
                    dense: true,
                    title: Text('${fmtTime(g.start)}–${fmtTime(g.end)}'),
                    onTap: () => seek(g.start),
                    trailing: again == null
                        ? null
                        : TextButton(
                            key: ValueKey('rehear_${g.start.round()}'),
                            onPressed: busy ? null : () => onAgain(g),
                            child: Text(again),
                          ),
                  ),
              ],
            ),
          ),
          if (busy) const LinearProgressIndicator(),
          if (busy && isPlayEdition)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                t('rehear_wait'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}

/// The meeting was edited on this phone and on another one before they
/// synced: both copies are kept until the user picks one.
class _ConflictBanner extends StatelessWidget {
  const _ConflictBanner({
    required this.mine,
    required this.other,
    required this.onChoose,
  });
  final Meeting mine;
  final Meeting other;

  /// Null while the meeting is processed (choose once it is done).
  final Future<void> Function({required bool keepMine})? onChoose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = TextStyle(color: scheme.onTertiaryContainer);
    String describe(Meeting x) => t('conflict_copy')
        .replaceAll('{title}', displayTitle(x))
        .replaceAll('{n}', '${x.segments.length}')
        .replaceAll(
          '{report}',
          x.analysis != null
              ? t('conflict_has_report')
              : t('conflict_no_report'),
        );
    final choose = onChoose;
    return Material(
      color: scheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.call_split, color: scheme.onTertiaryContainer),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    t('conflict_title'),
                    style: style.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${t('conflict_this_phone')}: ${describe(mine)}',
              style: style,
            ),
            Text(
              '${t('conflict_other_phone')}: ${describe(other)}',
              style: style,
            ),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: [
                TextButton(
                  onPressed: choose == null
                      ? null
                      : () => choose(keepMine: false),
                  child: Text(t('conflict_use_other')),
                ),
                FilledButton.tonal(
                  onPressed: choose == null
                      ? null
                      : () => choose(keepMine: true),
                  child: Text(t('conflict_keep_mine')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A few quick questions make the next meetings better understood: one tap
/// starts them, the cross puts them away for good.
class _ConfirmBanner extends StatelessWidget {
  const _ConfirmBanner({
    required this.count,
    required this.onStart,
    required this.onDismiss,
  });
  final int count;
  final VoidCallback onStart;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.primaryContainer,
      child: InkWell(
        key: const ValueKey('confirm_banner'),
        onTap: onStart,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
          child: Row(
            children: [
              Icon(Icons.touch_app_outlined, color: scheme.onPrimaryContainer),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  t('confirm_banner').replaceAll('{n}', '$count'),
                  style: TextStyle(color: scheme.onPrimaryContainer),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: onStart, child: Text(t('confirm_start'))),
              IconButton(
                tooltip: t('confirm_dismiss'),
                icon: const Icon(Icons.close),
                onPressed: onDismiss,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Part of the transcript reads as another language written down as
/// Vietnamese: one tap says which, and the recording is transcribed again.
class _OtherLangBanner extends StatelessWidget {
  const _OtherLangBanner({
    required this.windows,
    required this.choices,
    required this.onPick,
    required this.onMore,
    required this.onDismiss,
  });

  /// Start (seconds) of each two-minute stretch, see [otherSpeech].
  final List<int> windows;

  /// Language codes offered.
  final List<String> choices;
  final void Function(String code) onPick;
  final VoidCallback onMore;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: const ValueKey('other_lang_banner'),
      color: scheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        child: Row(
          children: [
            Icon(Icons.translate, color: scheme.onTertiaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t('other_lang_banner')
                        .replaceAll('{n}', '${windows.length * 2}')
                        .replaceAll('{t}', fmtTime(windows.first)),
                    style: TextStyle(color: scheme.onTertiaryContainer),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final c in choices)
                        ActionChip(
                          key: ValueKey('other-lang-$c'),
                          label: Text(languageOf(c)!.native),
                          onPressed: () => onPick(c),
                        ),
                      ActionChip(
                        label: Text(t('other_lang_more')),
                        onPressed: onMore,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: t('other_lang_none'),
              icon: const Icon(Icons.close),
              onPressed: onDismiss,
            ),
          ],
        ),
      ),
    );
  }
}
