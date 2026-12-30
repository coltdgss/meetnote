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
  (id: 'soniox', stt: 'soniox', llm: 'claude'),
  (id: 'balanced', stt: 'assemblyai', llm: 'gemini'),
  (id: 'quality', stt: 'assemblyai', llm: 'claude'),
  (id: 'gemini', stt: 'gemini', llm: 'gemini'),
  (id: 'openai', stt: 'assemblyai', llm: 'openai'),
];

/// Ready-made combinations in one list, with the cost per meeting hour
/// and the keys still missing; picking one sets both providers. Any other
/// pair (set under "Advanced") shows as "custom".
class _Presets extends StatelessWidget {
  const _Presets();

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    final current = presets
        .where((p) => s.sttProvider == p.stt && s.llmProvider == p.llm)
        .firstOrNull;
    String costLine(String stt, String llm) {
      final cost =
          defaultCostPerHour(stt, s.modelFor(stt), 'stt') +
          defaultCostPerHour(llm, s.modelFor(llm), 'llm');
      final missing = [
        for (final x in {stt, llm})
          if (!s.hasKey(Settings.keyFor(x))) providerLabel(x),
      ];
      return [
        t('cost_per_hour_short').replaceAll('{cost}', fmtUsd(cost)),
        if (missing.isNotEmpty)
          t('preset_needs_key').replaceAll('{p}', missing.join(', ')),
      ].join(' · ');
    }

    return _Choice(
      // Shown again when "Advanced" changes the pair.
      key: ValueKey('preset-${current?.id}'),
      label: t('preset_pick'),
      value: current?.id ?? 'custom',
      options: {
        for (final p in presets) p.id: t('preset_${p.id}'),
        'custom': t('preset_custom'),
      },
      onChanged: (v) async {
        final p = presets.where((p) => p.id == v).firstOrNull;
        if (p == null) return;
        await s.set('sttProvider', p.stt);
        await s.set('llmProvider', p.llm);
        // Picked for how well it hears: also while recording, with the
        // translation running along.
        if (p.stt == 'soniox') {
          await s.set('liveStt', 'soniox');
          await s.set('translateBy', 'live');
        }
      },
      help: [
        if (current != null) t('preset_${current.id}_desc'),
        costLine(s.sttProvider, s.llmProvider),
      ].join('\n'),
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
