part of '../meeting_screen.dart';

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onRetry});
  final String message;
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
            child: SelectableText(
              message,
              style: TextStyle(color: scheme.onErrorContainer),
            ),
          ),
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

/// Tells the user which parts of the meeting were not recorded because the
/// microphone was taken away, e.g. by a phone call.
class _MicGapsBanner extends StatelessWidget {
  const _MicGapsBanner({required this.gaps, required this.seek});
  final List<MicGap> gaps;
  final Future<void> Function(Object?) seek;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: scheme.errorContainer,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(Icons.mic_off, size: 18, color: scheme.onErrorContainer),
          Text(
            t('mic_gaps_title'),
            style: TextStyle(color: scheme.onErrorContainer),
          ),
          for (final g in gaps)
            ActionChip(
              visualDensity: VisualDensity.compact,
              label: Text(
                '${fmtTime(g.start)}–${fmtTime(g.end)} · ${t('gap_${g.reason}')}',
              ),
              onPressed: () => seek(g.start),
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
