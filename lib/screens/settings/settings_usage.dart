part of '../settings_screen.dart';

String fmtUsd(double v) {
  if (v > 0 && v < 0.01) return '<\$0.01';
  return '\$${v.toStringAsFixed(2)}';
}

String fmtHours(double h) => h.isInfinite ? '∞' : h.toStringAsFixed(1);

String _hhmm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Suggested pairs of speech-to-text and analysis providers.
const presets = [
  (id: 'balanced', stt: 'assemblyai', llm: 'gemini'),
  (id: 'quality', stt: 'assemblyai', llm: 'claude'),
  (id: 'gemini', stt: 'gemini', llm: 'gemini'),
  (id: 'openai', stt: 'assemblyai', llm: 'openai'),
];

/// Ready-made combinations with their cost per meeting hour and the keys
/// they need; tapping one sets both providers.
class _Presets extends StatelessWidget {
  const _Presets();

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t('presets'), style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          for (final p in presets)
            Builder(
              builder: (context) {
                final selected =
                    s.sttProvider == p.stt && s.llmProvider == p.llm;
                final cost =
                    defaultCostPerHour(p.stt, s.modelFor(p.stt), 'stt') +
                    defaultCostPerHour(p.llm, s.modelFor(p.llm), 'llm');
                final missing = [
                  for (final x in {p.stt, p.llm})
                    if (!s.hasKey(Settings.keyFor(x))) providerLabel(x),
                ];
                return Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  color: selected ? theme.colorScheme.primaryContainer : null,
                  child: ListTile(
                    leading: Icon(
                      selected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                    ),
                    title: Text(t('preset_${p.id}')),
                    subtitle: Text(
                      '${t('preset_${p.id}_desc')}\n'
                      '${t('cost_per_hour_short').replaceAll('{cost}', fmtUsd(cost))}'
                      '${missing.isEmpty ? '' : ' · ${t('preset_needs_key').replaceAll('{p}', missing.join(', '))}'}',
                    ),
                    isThreeLine: true,
                    onTap: () async {
                      await s.set('sttProvider', p.stt);
                      await s.set('llmProvider', p.llm);
                    },
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// What has been used and what is left: free requests today, or money
/// spent this month, the budget and each provider's credit in hours of
/// meetings.
class _UsageCard extends StatelessWidget {
  const _UsageCard();

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    final u = Usage.instance;
    final lines = <String>[];
    if (s.isFree) {
      final left = u.freeRequestsLeft;
      lines.add(
        t('free_today')
            .replaceAll('{used}', '${u.freeDailyRequests - left}')
            .replaceAll('{limit}', '${u.freeDailyRequests}')
            .replaceAll('{meetings}', '${left ~/ 3}')
            .replaceAll('{time}', _hhmm(nextFreeReset())),
      );
    } else {
      final perHour = s.costPerHour();
      lines.add(
        t('month_spent')
            .replaceAll('{spent}', fmtUsd(u.spentThisMonth))
            .replaceAll('{today}', fmtUsd(u.spentToday)),
      );
      lines.add(t('cost_per_hour').replaceAll('{cost}', fmtUsd(perHour)));
      final left = u.budgetLeft;
      if (left != null) {
        lines.add(
          t('budget_left')
              .replaceAll('{left}', fmtUsd(left))
              .replaceAll('{hours}', fmtHours(Usage.hoursFor(left, perHour))),
        );
      }
      final n = DateTime.now();
      for (final p in {s.effectiveStt, s.effectiveLlm}) {
        final c = u.creditLeft(p);
        final name = providerLabel(p);
        lines.add(
          c == null
              ? t('credit_spent')
                    .replaceAll('{p}', name)
                    .replaceAll(
                      '{spent}',
                      fmtUsd(u.spentSince(DateTime(n.year, n.month), p)),
                    )
              : t('credit_left')
                    .replaceAll('{p}', name)
                    .replaceAll('{left}', fmtUsd(c))
                    .replaceAll(
                      '{hours}',
                      fmtHours(
                        Usage.hoursFor(
                          c,
                          u.costPerHour(p, s.listCostPerHour(p)),
                        ),
                      ),
                    ),
        );
      }
    }
    lines.add(
      t('meetings_today').replaceAll('{n}', '${u.meetingsToday}') +
          (u.dailyMeetings > 0 ? ' / ${u.dailyMeetings}' : ''),
    );
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final l in lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(l, style: Theme.of(context).textTheme.bodyMedium),
              ),
          ],
        ),
      ),
    );
  }
}
