part of '../meeting_screen.dart';

/// A finished report of a customer without Premium: the parts it lacks come
/// with that plan.
bool _needsPremium(Meeting m) =>
    isPlayEdition &&
    Account.instance.state?.premium == false &&
    m.analysis != null &&
    !Pipeline.instance.isRunning(m.id);

/// What a report tab shows before it has content: a progress note while a
/// fast report is still writing this part, otherwise "no summary yet".
///
/// [premium]: a part only Premium includes; a finished report without it
/// says so.
Widget _empty(Meeting? m, {bool premium = false}) {
  if (premium && m != null && _needsPremium(m)) {
    return const SingleChildScrollView(
      padding: EdgeInsets.all(16),
      child: PremiumPartCard(),
    );
  }
  if (isPlayEdition &&
      m != null &&
      m.analysis == null &&
      m.segments.isNotEmpty &&
      m.status == MeetingStatus.done &&
      !Pipeline.instance.isRunning(m.id)) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Align(
        alignment: Alignment.topCenter,
        child: ReportWaitsCard(onWrite: () => Pipeline.instance.process(m.id)),
      ),
    );
  }
  final writing = m != null && Pipeline.instance.running[m.id] == 'analyze';
  return Padding(
    padding: const EdgeInsets.all(24),
    child: Center(
      child: SingleChildScrollView(
        child: writing
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(t('part_pending')),
                ],
              )
            : Text(
                // Transcribed with no AI key: the transcript is the result.
                m != null &&
                        m.analysis == null &&
                        m.segments.isNotEmpty &&
                        Settings.instance.llmChain.isEmpty
                    ? t('no_ai_report')
                    : t('not_analyzed'),
                textAlign: TextAlign.center,
              ),
      ),
    ),
  );
}

/// One line with how long each processing step took, e.g.
/// "Transcribe 1:12 · Terms 0:31 · Summary 0:24 · Total 2:40".
class _TimingsLine extends StatelessWidget {
  const _TimingsLine(this.timings);
  final Map<String, int> timings;

  static const _order = [
    'transcribe',
    'voices',
    'terms',
    'exec',
    'overview',
    'summary',
    'details',
    'logic',
    'timeline',
    'follow_up',
    'synthesis',
    'analysis',
    'total',
  ];

  @override
  Widget build(BuildContext context) {
    final parts = [
      for (final k in _order)
        if (timings[k] != null)
          '${t('time_$k')} ${fmtTime(timings[k]! / 1000)}',
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.timer_outlined, size: 16),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '${t('timings')}: ${parts.join(' · ')}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

Widget _bullets(Iterable<String> items) {
  final l = items.where((x) => x.isNotEmpty).toList();
  if (l.isEmpty) return Text(t('none'));
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [for (final x in l) Bullet(x)],
  );
}

/// A point of the report with the time it was said; tapping the time plays
/// it, tapping the quote shows the line in the transcript.
class _Point extends StatelessWidget {
  const _Point(this.x, {required this.seek, required this.open});
  final Object? x;
  final void Function(Object?) seek;
  final void Function(Object?) open;

  @override
  Widget build(BuildContext context) {
    final e = x;
    if (e is! Map) return Bullet(pointText(e));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_s(e['time']).isEmpty)
            const Text('•  ')
          else
            TimeChip(_s(e['time']), onTap: () => seek(e['time'])),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(pointText(e)),
                // A decision changed later in the meeting, or only
                // provisional: said plainly, with what replaced it.
                if (e['status'] == 'changed' || e['status'] == 'tentative')
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      [
                        t('decision_${e['status']}'),
                        if (_s(e['note']).isNotEmpty) _s(e['note']),
                      ].join(': '),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.tertiary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                _Quote(e, open: open),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The big picture: what the meeting was for, how it went, where it ended
/// and its main conclusions, each with its source line.
extension on _SummaryTab {
  List<Widget> _overview(Map o) {
    Widget line(String key) => _s(o[key]).isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: SelectableText.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${t('overview_$key')}: ',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  TextSpan(text: _s(o[key])),
                ],
              ),
            ),
          );
    return [
      SectionTitle(t('overview'), icon: Icons.map_outlined),
      line('goal'),
      if (participantsLine(o).isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: SelectableText.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${t('overview_participants')}: ',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                TextSpan(text: participantsLine(o)),
              ],
            ),
          ),
        ),
      line('flow'),
      line('outcome'),
      if (_list(o['conclusions']).isNotEmpty) ...[
        Text(
          t('overview_conclusions'),
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        _points(_list(o['conclusions']), this),
      ],
    ];
  }
}

Widget _points(Iterable<Object?> items, _SummaryTab tab) {
  final l = items.where((x) => pointText(x).isNotEmpty).toList();
  if (l.isEmpty) return Text(t('none'));
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [for (final x in l) _Point(x, seek: tab.seek, open: tab.open)],
  );
}

class _SummaryTab extends StatelessWidget {
  const _SummaryTab({
    required this.m,
    required this.seek,
    required this.open,
    required this.tick,
  });

  /// Marks a to-do done, or open again.
  final void Function(String text, bool done) tick;
  final Meeting m;
  final void Function(Object?) seek;
  final void Function(Object?) open;

  @override
  Widget build(BuildContext context) {
    final a = m.analysis;
    if (a == null || !a.containsKey('summary')) {
      // Notes made while recording, until the report's summary arrives.
      if (m.liveChunks.isNotEmpty && Pipeline.instance.running[m.id] != null) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(t('part_pending'))),
              ],
            ),
            const SizedBox(height: 12),
            DraftSummary(chunks: m.liveChunks),
          ],
        );
      }
      return _empty(m);
    }
    final actions = _list(a['action_items']);
    final speakers = meetingSpeakers(m);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (m.analysisMode != null)
          Align(
            alignment: Alignment.centerLeft,
            child: Chip(
              avatar: const Icon(Icons.psychology, size: 18),
              label: Text(
                [
                  '${t('analysis_mode')}: ${t('mode_${m.analysisMode}')}',
                  if (m.llmProvider != null) providerLabel(m.llmProvider!),
                ].join(' · '),
              ),
            ),
          ),
        if (m.llmSkipped.isNotEmpty && m.llmProvider != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.swap_horiz, size: 16),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    t('llm_switched')
                        .replaceAll(
                          '{x}',
                          m.llmSkipped.map(providerLabel).join(', '),
                        )
                        .replaceAll('{p}', providerLabel(m.llmProvider!)),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        if (a['verification'] is Map) _VerificationLine(a['verification']),
        if (_list(a['shortened']).isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.content_cut, size: 16, color: Colors.orange),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    t('report_shortened').replaceAll(
                      '{x}',
                      _list(a['shortened']).map((p) => t('time_$p')).join(', '),
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        if (Pipeline.instance.running[m.id] == null) _TimingsLine(m.timings),
        if (a['overview'] is Map) ..._overview(a['overview'] as Map),
        SectionTitle(t('summary'), icon: Icons.notes),
        SelectableText(_s(a['summary'])),
        _Unseen(a['summary_unseen']),
        if (followUpShown(a).isNotEmpty) ...[
          SectionTitle(t('follow_up'), icon: Icons.history),
          for (final e in followUpShown(a))
            _FollowUpCard(e, seek: seek, open: open, tick: tick),
        ],
        if (_list(a['topics']).isNotEmpty) ...[
          SectionTitle(t('topics'), icon: Icons.view_agenda_outlined),
          for (final e in _list(a['topics']))
            if (e is Map) _TopicCard(e, seek: seek),
        ],
        SectionTitle(t('key_points'), icon: Icons.star_outline),
        _points(_list(a['key_points']), this),
        if (a['customer_intent'] case final Map ci
            when _s(ci['primary']).isNotEmpty) ...[
          SectionTitle(t('customer_intent'), icon: Icons.person_search),
          for (final line in intentLines(ci))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: _boldLabel(line),
            ),
          if (_list(ci['evidence']).isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              t('intent_evidence'),
              style: Theme.of(context).textTheme.labelLarge,
            ),
            _points(_list(ci['evidence']), this),
          ],
        ],
        if (_list(a['customer_questions']).isNotEmpty) ...[
          SectionTitle(t('customer_questions'), icon: Icons.help_outline),
          for (final q in _list(a['customer_questions']))
            if (q is Map) _QuestionCard(q, seek: seek, open: open),
        ],
        if (_list(a['highlights']).isNotEmpty) ...[
          SectionTitle(t('highlights'), icon: Icons.auto_awesome),
          _points(_list(a['highlights']), this),
        ],
        if (_list(a['risks']).isNotEmpty) ...[
          SectionTitle(t('risks'), icon: Icons.warning_amber_outlined),
          _points(_list(a['risks']), this),
        ],
        SectionTitle(t('decisions'), icon: Icons.gavel),
        _points(_list(a['decisions']), this),
        SectionTitle(t('action_items'), icon: Icons.task_alt),
        if (actions.isEmpty) Text(t('none')),
        for (final e in actions)
          Card(
            child: ListTile(
              leading: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Checkbox(
                    value: (e as Map)['done'] == true,
                    onChanged: (v) => tick(_s(e['task']), v == true),
                  ),
                  if (speakerFor(speakers, _s(e['owner'])) case final who?)
                    SpeakerAvatar(who, size: 30),
                ],
              ),
              title: SelectableText(
                _s(e['task']),
                style: e['done'] == true
                    ? const TextStyle(decoration: TextDecoration.lineThrough)
                    : null,
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [
                      if (_s(e['owner']).isNotEmpty)
                        '${t('owner')}: ${_s(e['owner'])}',
                      if (_s(e['due']).isNotEmpty)
                        '${t('due')}: ${_s(e['due'])}',
                    ].join(' · '),
                  ),
                  _Quote(e, open: open),
                ],
              ),
              trailing: _s(e['time']).isEmpty
                  ? null
                  : IconButton(
                      tooltip: _s(e['time']),
                      icon: const Icon(Icons.play_circle_outline),
                      onPressed: () => seek(e['time']),
                    ),
            ),
          ),
        if (_list((a['logic'] as Map?)?['open_questions']).isNotEmpty) ...[
          SectionTitle(t('open_questions'), icon: Icons.pending_outlined),
          _bullets(_list((a['logic'] as Map?)?['open_questions']).map(_s)),
        ],
        SectionTitle(t('recommendations'), icon: Icons.lightbulb_outline),
        if (!a.containsKey('recommendations') &&
            Pipeline.instance.running[m.id] == 'analyze')
          Text(t('part_pending'))
        else
          _bullets(_list(a['recommendations']).map(_s)),
        if (m.terms.isNotEmpty) ...[
          SectionTitle(t('terms_in_meeting'), icon: Icons.menu_book),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final term in m.terms)
                // Without the dictionary only the AI's meaning can open.
                if (isPlayEdition &&
                    Settings.instance.termMeanings[term] == null)
                  Chip(visualDensity: VisualDensity.compact, label: Text(term))
                else
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(term),
                    tooltip: isPlayEdition ? null : t('dict_lookup'),
                    onPressed: () => showTermLookup(context, term),
                  ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        ReportAiButton(
          place: 'report',
          text: () => plainAiText([a['overview'], a['summary']]),
        ),
        const SizedBox(height: 24),
        const Center(child: Watermark()),
        const SizedBox(height: 16),
      ],
    );
  }
}

/// A to-do or decision of an earlier meeting and what became of it. To-dos
/// can be ticked: the tick holds for the meetings after this one too.
class _FollowUpCard extends StatelessWidget {
  const _FollowUpCard(
    this.e, {
    required this.seek,
    required this.open,
    required this.tick,
  });
  final Map e;
  final void Function(Object?) seek;
  final void Function(Object?) open;
  final void Function(String text, bool done) tick;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = _s(e['status']);
    final done = status == 'done';
    return Card(
      child: ListTile(
        leading: e['kind'] == 'decision'
            ? const Padding(
                padding: EdgeInsets.all(12),
                child: Icon(Icons.gavel),
              )
            : Checkbox(
                value: done,
                onChanged: (v) => tick(_s(e['text']), v == true),
              ),
        title: SelectableText(
          _s(e['text']),
          style: done
              ? const TextStyle(decoration: TextDecoration.lineThrough)
              : null,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                t('follow_$status'),
                if (_s(e['note']).isNotEmpty) _s(e['note']),
              ].join(': '),
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: switch (status) {
                  'done' || 'confirmed' => scheme.primary,
                  'changed' => scheme.error,
                  'open' => scheme.tertiary,
                  _ => scheme.onSurfaceVariant,
                },
              ),
            ),
            if (_s(e['owner']).isNotEmpty || _s(e['due']).isNotEmpty)
              Text(
                [
                  if (_s(e['owner']).isNotEmpty)
                    '${t('owner')}: ${_s(e['owner'])}',
                  if (_s(e['due']).isNotEmpty) '${t('due')}: ${_s(e['due'])}',
                ].join(' · '),
              ),
            if (_s(e['quote']).isNotEmpty) _Quote(e, open: open),
          ],
        ),
        trailing: _s(e['time']).isEmpty
            ? null
            : IconButton(
                tooltip: _s(e['time']),
                icon: const Icon(Icons.play_circle_outline),
                onPressed: () => seek(e['time']),
              ),
      ),
    );
  }
}

class _LogicTab extends StatelessWidget {
  const _LogicTab({
    required this.m,
    required this.seek,
    required this.open,
    required this.feedback,
  });
  final Meeting m;
  final void Function(Object?) seek;
  final void Function(Object?) open;
  final void Function(String) feedback;

  @override
  Widget build(BuildContext context) {
    final logic = m.analysis?['logic'];
    if (logic is! Map) return _empty(m, premium: true);
    final speakers = meetingSpeakers(m);
    final scheme = Theme.of(context).colorScheme;
    final score = (num.tryParse(_s(logic['score'])) ?? 0).clamp(0, 10);
    Color verdictColor(String v) => switch (v) {
      'strong' => Colors.green,
      'weak' => Colors.orange,
      _ => scheme.error,
    };
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      t('logic_score'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Spacer(),
                    Text(
                      '$score/10',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: score / 10, minHeight: 8),
                const SizedBox(height: 12),
                SelectableText(_s(logic['overall'])),
                if (isPlayEdition) ...[
                  const SizedBox(height: 8),
                  Text(
                    t('score_note'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                if (m.analysis?['verification'] is Map) ...[
                  const SizedBox(height: 8),
                  _VerificationLine(m.analysis!['verification'] as Map),
                ],
              ],
            ),
          ),
        ),
        SectionTitle(t('arguments'), icon: Icons.account_tree_outlined),
        if (_list(logic['arguments']).isEmpty) Text(t('none')),
        for (final e in _list(logic['arguments']))
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      TimeChip(
                        _s((e as Map)['time']),
                        onTap: () => seek(e['time']),
                      ),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: SpeakerTag(
                            speakers: speakers,
                            text: _s(e['speaker']),
                          ),
                        ),
                      ),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text(t('verdict_${_s(e['verdict'])}')),
                        side: BorderSide(color: verdictColor(_s(e['verdict']))),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SelectableText(
                    _s(e['claim']),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  _Quote(e, open: open),
                  if (_s(e['evidence']).isNotEmpty) ...[
                    const SizedBox(height: 4),
                    SelectableText('${t('evidence')}: ${_s(e['evidence'])}'),
                  ],
                  if (_s(e['comment']).isNotEmpty) ...[
                    const SizedBox(height: 4),
                    SelectableText(
                      _s(e['comment']),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  Align(
                    alignment: Alignment.centerRight,
                    child: _FeedbackButton(() => feedback(_s(e['claim']))),
                  ),
                ],
              ),
            ),
          ),
        SectionTitle(t('contradictions'), icon: Icons.compare_arrows),
        if (_list(logic['contradictions']).isEmpty) Text(t('none')),
        for (final e in _list(logic['contradictions']))
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: TimeChip(
              _s((e as Map)['time']),
              onTap: () => seek(e['time']),
            ),
            title: SelectableText(_s(e['description'])),
            subtitle: _Quote(e, open: open),
            trailing: _FeedbackButton(() => feedback(_s(e['description']))),
          ),
        SectionTitle(t('fallacies'), icon: Icons.report_gmailerrorred),
        if (_list(logic['fallacies']).isEmpty) Text(t('none')),
        for (final e in _list(logic['fallacies']))
          Card(
            child: ListTile(
              leading: TimeChip(
                _s((e as Map)['time']),
                onTap: () => seek(e['time']),
              ),
              title: Text('${_s(e['type'])} · ${_s(e['speaker'])}'),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Quote(e, open: open),
                  SelectableText(_s(e['explanation'])),
                ],
              ),
              trailing: _FeedbackButton(
                () => feedback('${_s(e['type'])}: ${_s(e['quote'])}'),
              ),
            ),
          ),
        SectionTitle(t('gaps'), icon: Icons.warning_amber),
        _bullets(_list(logic['gaps']).map(_s)),
        SectionTitle(t('open_questions'), icon: Icons.help_outline),
        _bullets(_list(logic['open_questions']).map(_s)),
        const SizedBox(height: 16),
        ReportAiButton(place: 'report', text: () => plainAiText(logic)),
        const SizedBox(height: 24),
      ],
    );
  }
}

/// The verbatim quote of a cited item, flagged when the app could not find
/// it in the transcript.
class _Quote extends StatelessWidget {
  const _Quote(this.e, {required this.open});
  final Map e;
  final void Function(Object?) open;

  @override
  Widget build(BuildContext context) {
    final quote = _s(e['quote']);
    final unverified = e['verified'] == false;
    final unseen = _list(e['unseen']);
    if (quote.isEmpty && !unverified && unseen.isEmpty) {
      return const SizedBox.shrink();
    }
    final error = Theme.of(context).colorScheme.error;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (quote.isNotEmpty)
            InkWell(
              onTap: e['seg'] == null ? null : () => open(e['seg']),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '“$quote”',
                      style: const TextStyle(fontStyle: FontStyle.italic),
                    ),
                    if (e['seg'] != null)
                      TextSpan(
                        text: '  #${e['seg']} ›',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          if (unverified)
            Tooltip(
              message: t('unverified_hint'),
              triggerMode: TooltipTriggerMode.tap,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.warning_amber, size: 16, color: error),
                  const SizedBox(width: 4),
                  Text(
                    t('unverified'),
                    style: TextStyle(color: error, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          _Unseen(unseen),
        ],
      ),
    );
  }
}

/// Numbers in the report that nobody said in the meeting.
class _Unseen extends StatelessWidget {
  const _Unseen(this.numbers);
  final Object? numbers;

  @override
  Widget build(BuildContext context) {
    final l = _list(numbers);
    if (l.isEmpty) return const SizedBox.shrink();
    final color = Colors.orange.shade800;
    return Tooltip(
      message: t('unseen_hint'),
      triggerMode: TooltipTriggerMode.tap,
      child: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.pin_outlined, size: 16, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                '${t('unseen_numbers')}: ${l.join(', ')}',
                style: TextStyle(color: color, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tells the app that an item of the report is wrong, so it learns.
class _FeedbackButton extends StatelessWidget {
  const _FeedbackButton(this.onPressed);
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: t('feedback'),
    visualDensity: VisualDensity.compact,
    icon: const Icon(Icons.thumb_down_alt_outlined, size: 18),
    onPressed: onPressed,
  );
}

class _VerificationLine extends StatelessWidget {
  const _VerificationLine(this.v);
  final Map v;

  @override
  Widget build(BuildContext context) {
    final checked = (v['checked'] as num?)?.toInt() ?? 0;
    final ok = (v['verified'] as num?)?.toInt() ?? 0;
    if (checked == 0) return const SizedBox.shrink();
    final all = ok == checked;
    return Row(
      children: [
        Icon(
          all ? Icons.verified : Icons.fact_check_outlined,
          size: 18,
          color: all ? Colors.green : Colors.orange,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '${t('verified_count')}: $ok/$checked'
            '${(v['unseen'] as num? ?? 0) > 0 ? ' · ${t('unseen_count').replaceAll('{n}', '${v['unseen']}')}' : ''}',
          ),
        ),
      ],
    );
  }
}

class _TimelineTab extends StatelessWidget {
  const _TimelineTab({required this.m, required this.seek});
  final Meeting m;
  final void Function(Object?) seek;

  @override
  Widget build(BuildContext context) {
    final items = _list(m.analysis?['timeline']);
    if (items.isEmpty) return _empty(m, premium: true);
    final scheme = Theme.of(context).colorScheme;
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 16),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final e = items[i] as Map;
        final last = i == items.length - 1;
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 48,
                child: Column(
                  children: [
                    const SizedBox(height: 14),
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    if (!last)
                      Expanded(
                        child: Container(
                          width: 2,
                          color: scheme.outlineVariant,
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: InkWell(
                  onTap: () => seek(e['start']),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(0, 8, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_s(e['start'])} – ${_s(e['end'])}',
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(color: scheme.primary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _s(e['topic']),
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(_s(e['summary'])),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A line written as "**Label:** text", with the label in bold.
Widget _boldLabel(String line) {
  final m = RegExp(r'^\*\*(.+?)\*\*\s*(.*)$', dotAll: true).firstMatch(line);
  if (m == null) return SelectableText(line);
  return SelectableText.rich(
    TextSpan(
      children: [
        TextSpan(
          text: '${m.group(1)} ',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        TextSpan(text: m.group(2)),
      ],
    ),
  );
}

/// One subject of the meeting with its time and concrete points.
class _TopicCard extends StatelessWidget {
  const _TopicCard(this.e, {required this.seek});
  final Map e;
  final void Function(Object?) seek;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (_s(e['start']).isNotEmpty) ...[
                TimeChip(_s(e['start']), onTap: () => seek(e['start'])),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  _s(e['title']),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          _bullets(_list(e['points']).map(_s)),
        ],
      ),
    ),
  );
}

/// A question the customer asked and the answer they got, or a mark that
/// it is still open.
class _QuestionCard extends StatelessWidget {
  const _QuestionCard(this.q, {required this.seek, required this.open});
  final Map q;
  final void Function(Object?) seek;
  final void Function(Object?) open;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final answered = q['answered'] != false && _s(q['answer']).isNotEmpty;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_s(q['time']).isNotEmpty) ...[
                  TimeChip(_s(q['time']), onTap: () => seek(q['time'])),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: SelectableText.rich(
                    TextSpan(
                      children: [
                        if (_s(q['asked_by']).isNotEmpty)
                          TextSpan(
                            text: '${_s(q['asked_by'])}: ',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        TextSpan(text: _s(q['question'])),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  answered ? Icons.reply : Icons.help_outline,
                  size: 18,
                  color: answered ? scheme.primary : scheme.error,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: SelectableText(
                    answered ? _s(q['answer']) : t('not_answered'),
                    style: answered ? null : TextStyle(color: scheme.error),
                  ),
                ),
              ],
            ),
            _Quote(q, open: open),
          ],
        ),
      ),
    );
  }
}

/// The director's report, laid out like the printed page: what needs a
/// decision and what happens next as tables, the rest as short lists.
class _ExecTab extends StatefulWidget {
  const _ExecTab({required this.m, required this.seek, required this.send});
  final Meeting m;
  final void Function(Object?) seek;
  final Future<void> Function({required bool pdf}) send;

  @override
  State<_ExecTab> createState() => _ExecTabState();
}

class _ExecTabState extends State<_ExecTab> {
  /// 'write', 'word' or 'pdf' while that is being made.
  String? _busy;

  Future<void> _do(String what, Future<void> Function() job) async {
    setState(() => _busy = what);
    await job();
    if (mounted) setState(() => _busy = null);
  }

  Future<void> _write() async {
    final messenger = ScaffoldMessenger.of(context);
    final noKey = Settings.instance.llmChain.isEmpty;
    if (!noKey && await Pipeline.instance.writeExecReport(widget.m.id)) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          noKey ? friendlyError('missing_llm_key') : t('exec_failed'),
        ),
      ),
    );
  }

  Widget _button(
    String what,
    IconData icon,
    String label,
    Future<void> Function() job,
  ) => OutlinedButton.icon(
    onPressed: _busy == null ? () => _do(what, job) : null,
    icon: _busy == what
        ? const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(icon),
    label: Text(label),
  );

  Widget _table(List<String> heads, List<double> shares, List<List<String>> r) {
    final scheme = Theme.of(context).colorScheme;
    final small = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(letterSpacing: 0);
    Widget cell(String text, {bool head = false}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      child: Text(
        text.isEmpty ? '—' : text,
        style: head ? small?.copyWith(fontWeight: FontWeight.w600) : small,
      ),
    );
    return SelectionArea(
      child: Table(
        border: TableBorder.all(color: scheme.outlineVariant),
        columnWidths: {
          for (final (i, w) in shares.indexed) i: FlexColumnWidth(w),
        },
        children: [
          TableRow(
            decoration: BoxDecoration(color: scheme.surfaceContainerHighest),
            children: [for (final h in heads) cell(t(h), head: true)],
          ),
          for (final row in r)
            TableRow(children: [for (final c in row) cell(c)]),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    final x = execOf(m);
    if (x == null) {
      if (m.analysis == null ||
          Pipeline.instance.isRunning(m.id) ||
          _needsPremium(m)) {
        return _empty(m, premium: true);
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(t('exec_missing'), textAlign: TextAlign.center),
              const SizedBox(height: 16),
              _button(
                'write',
                Icons.assignment_ind_outlined,
                t('exec_write'),
                _write,
              ),
            ],
          ),
        ),
      );
    }
    final theme = Theme.of(context).textTheme;
    final decide = execRows(x, 'decisions_needed', [
      'issue',
      'status',
      'proposal',
    ]);
    final figures = execFigures(x);
    final topics = execRows(x, 'topics', ['topic', 'detail', 'result']);
    final risks = execRows(x, 'risks', ['risk', 'impact', 'action']);
    final next = execRows(x, 'next_steps', ['task', 'owner', 'due']);
    final again = execRows(x, 'listen_again', ['time', 'text']);
    Widget labelled(String label, String text) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: SelectableText.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            TextSpan(text: text),
          ],
        ),
      ),
    );
    return ListView(
      key: const ValueKey('exec_report'),
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _button(
              'pdf',
              Icons.picture_as_pdf_outlined,
              'PDF',
              () => widget.send(pdf: true),
            ),
            _button(
              'word',
              Icons.description_outlined,
              'Word',
              () => widget.send(pdf: false),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SelectableText(_s(x['title']), style: theme.titleLarge),
        if (_s(x['participants']).isNotEmpty)
          labelled(t('people'), _s(x['participants'])),
        if (_s(x['written_for']).isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_s(x['written_for']), style: theme.bodySmall),
          ),
        labelled(t('exec_conclusion'), _s(x['conclusion'])),
        if (_s(x['background']).isNotEmpty)
          labelled(t('exec_background'), _s(x['background'])),
        _Unseen(x['unseen']),
        if (figures.isNotEmpty) ...[
          SectionTitle(t('exec_figures'), icon: Icons.pin_outlined),
          _table(
            const ['exec_item', 'exec_figure', 'exec_meaning'],
            const [3, 3, 5],
            figures,
          ),
        ],
        if (topics.isNotEmpty) ...[
          SectionTitle(t('exec_topics'), icon: Icons.forum_outlined),
          for (final [topic, detail, result] in topics)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(
                    topic,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (detail.isNotEmpty) SelectableText(detail),
                  if (result.isNotEmpty) labelled(t('exec_result'), result),
                ],
              ),
            ),
        ],
        if (decide.isNotEmpty) ...[
          SectionTitle(t('exec_decide'), icon: Icons.gavel),
          _table(
            const ['exec_issue', 'exec_status', 'exec_proposal'],
            const [3, 4, 4],
            decide,
          ),
        ],
        if (execAgreed(x).isNotEmpty) ...[
          SectionTitle(t('exec_agreed'), icon: Icons.handshake_outlined),
          _bullets(execAgreed(x)),
        ],
        if (risks.isNotEmpty) ...[
          SectionTitle(t('exec_risks'), icon: Icons.warning_amber_outlined),
          for (final (i, r) in risks.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SelectableText.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${i + 1}. ${r[0]}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    for (final p in r.skip(1))
                      if (p.isNotEmpty) TextSpan(text: '\n$p'),
                  ],
                ),
              ),
            ),
        ],
        if (next.isNotEmpty) ...[
          SectionTitle(t('exec_next'), icon: Icons.task_alt),
          _table(const ['exec_task', 'owner', 'due'], const [4, 3, 3], next),
        ],
        if (again.isNotEmpty) ...[
          SectionTitle(t('exec_again'), icon: Icons.hearing_outlined),
          for (final e in again)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (e[0].isEmpty)
                    const Text('•  ')
                  else
                    TimeChip(e[0], onTap: () => widget.seek(e[0])),
                  Expanded(child: SelectableText(e[1])),
                ],
              ),
            ),
        ],
        const SizedBox(height: 16),
        ReportAiButton(place: 'report', text: () => plainAiText(x)),
        const SizedBox(height: 24),
        const Center(child: Watermark()),
        const SizedBox(height: 16),
      ],
    );
  }
}
