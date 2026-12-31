import '../l10n.dart';
import '../languages.dart';
import '../models.dart';
import 'export.dart';
import 'export_mark.dart';

/// The report an executive assistant hands to the director, written inside
/// the app: the same sections and rules as the 'exec' one in ai_prompts.dart, which asks a
/// chat app of the user's for it. Kept under `analysis['exec']`.
Map<String, dynamic> _obj(Map<String, dynamic> props) => {
  'type': 'object',
  'properties': props,
  'required': props.keys.toList(),
  'additionalProperties': false,
};
const _str = {'type': 'string'};
Map<String, dynamic> _arr(Map<String, dynamic> items) => {
  'type': 'array',
  'items': items,
};

final Map<String, dynamic> execSchema = _obj({
  'exec': _obj({
    'title': _str,
    'participants': _str,
    'written_for': _str,
    'conclusion': _str,
    'background': _str,
    'figures': _arr(
      _obj({
        'item': _str,
        'figure': _str,
        'note': _str,
        'seg': {'type': 'integer'},
      }),
    ),
    'topics': _arr(_obj({'topic': _str, 'detail': _str, 'result': _str})),
    'decisions_needed': _arr(
      _obj({'issue': _str, 'status': _str, 'proposal': _str}),
    ),
    'agreed': _arr(_str),
    'risks': _arr(_obj({'risk': _str, 'impact': _str, 'action': _str})),
    'next_steps': _arr(_obj({'task': _str, 'owner': _str, 'due': _str})),
    'listen_again': _arr(
      _obj({
        'seg': {'type': 'integer'},
        'text': _str,
      }),
    ),
  }),
});

const execHint = '''
Reply with one JSON object only:
{"exec":{"title":"","participants":"","written_for":"","conclusion":"","background":"",
 "figures":[{"item":"","figure":"","note":"","seg":0}],
 "topics":[{"topic":"","detail":"","result":""}],
 "decisions_needed":[{"issue":"","status":"","proposal":""}],"agreed":[""],
 "risks":[{"risk":"","impact":"","action":""}],"next_steps":[{"task":"","owner":"","due":""}],
 "listen_again":[{"seg":0,"text":""}]}}''';

String execSystemPrompt(String outputLang) {
  final pair = writtenPair(outputLang);
  final lang = pair != null
      ? '${pair.$1}, with each text followed by a line break and the same text in ${pair.$2}'
      : writtenName(outputLang);
  return '''
You are the director's executive assistant. From the meeting transcript, write a report for the director. Report language: $lang. Write every text value in that language, also when the transcript is in another one: translate ordinary words, and keep names, figures and product names exact.

FIELDS
- title: what the meeting was about, in one line.
- participants: who took part, by side, with roles as far as the transcript shows them.
- written_for: when the meeting had two or more sides, one short sentence saying which side's director this report is written for, and that it is an assumption if the transcript does not say. Take that side in the whole report. "" when everybody is from one side.
- conclusion: the main conclusion in 4-6 sentences, with the figures that matter most.
- background: why the meeting was held and what led to it, in 2-4 sentences.
- figures: the amounts, quantities, rates, sizes, prices and durations that matter to the outcome, one row each, grouped by subject. item (what it is about); figure (the number as said, with its unit); note (what it means: compared with what, for which period, on which condition, whether it is decided, planned or only proposed, and the earlier value if it changed); seg (the line number N of [#N] where it was said).
- topics: the discussion, one entry for each main subject in the order it came up. topic; detail (3-5 sentences: who raised what and why, the arguments and conditions on each side, the figures and dates used); result (how the subject ended, in one sentence).
- decisions_needed: what the director must decide. issue; status (what was said so far, and what is unknown); proposal (your recommendation and why).
- agreed: what was agreed, one point each, with its figures, dates and conditions. Say so when a point still waits for somebody's approval.
- risks: most important first. risk; impact (what it would cost or delay, as far as the transcript shows); action (how to handle it).
- next_steps: task; owner; due. Include tasks that nobody took on.
- listen_again: doubtful points worth hearing again: likely mishearings, figures that changed, statements that conflict. seg is the line number N of [#N]; text says what to check. Do not write line numbers in any text value.

RULES
- Use only what is in the transcript; write "unclear" (in the report language) for an owner or due date that is missing. The transcript comes from speech recognition and may contain wrong words: put doubtful points in listen_again.
- Keep apart what was decided, what is still being discussed and what you recommend. A joke or a polite "we will consider it" is not an agreement.
- Clear, short sentences, but do not leave out names, figures, reasons or conditions to save space. Write figures as digits, with their unit, exactly as said; do not calculate new ones. Give dates as dates when the meeting date makes them certain.
- Length: about three printed A4 pages for a meeting of an hour or more, and less for a short one. Do not repeat the same point in several fields to fill space. At most 15 figures, 6 topics, 5 decisions, 8 agreed points, 5 risks, 10 next steps and 5 points to hear again; when there are more, keep the ones that matter most to the outcome. Leave a list empty when there is nothing for it.''';
}

String _s(Object? v) => v == null ? '' : '$v'.trim();

/// The report as it is kept: the model's answer with the playing time of
/// each point to listen to again. Null when nothing usable came back.
Map<String, dynamic>? execFrom(Object? answer, List<Segment> segments) {
  if (answer is! Map || _s(answer['conclusion']).isEmpty) return null;
  final again = answer['listen_again'];
  final figures = answer['figures'];
  String timeOf(Object? seg) => switch (int.tryParse('$seg')) {
    final n? when n > 0 && n <= segments.length => fmtTime(
      segments[n - 1].start,
    ),
    _ => '',
  };
  return {
    ...Map<String, dynamic>.from(answer),
    'figures': [
      for (final e in figures is List ? figures : const [])
        if (e is Map && _s(e['figure']).isNotEmpty)
          {...Map<String, dynamic>.from(e), 'time': timeOf(e['seg'])},
    ],
    'listen_again': [
      for (final e in again is List ? again : const [])
        if (e is Map && _s(e['text']).isNotEmpty)
          {'seg': e['seg'], 'text': _s(e['text']), 'time': timeOf(e['seg'])},
    ],
  };
}

/// The report of [m], or null when it has none yet.
Map? execOf(Meeting m) =>
    m.analysis?['exec'] is Map ? m.analysis!['exec'] as Map : null;

/// Rows of one list of the report, as text cells.
List<List<String>> execRows(Map exec, String list, List<String> keys) => [
  for (final e in exec[list] is List ? exec[list] as List : const [])
    if (e is Map) [for (final k in keys) _s(e[k])],
];

/// Rows of the key figures: item, figure, and what it means with the time
/// it was said.
List<List<String>> execFigures(Map exec) => [
  for (final [item, figure, note, time] in execRows(exec, 'figures', [
    'item',
    'figure',
    'note',
    'time',
  ]))
    [item, figure, '$note${time.isEmpty ? '' : ' [$time]'}'.trim()],
];

List<String> execAgreed(Map exec) => [
  for (final x in exec['agreed'] is List ? exec['agreed'] as List : const [])
    if (_s(x).isNotEmpty) _s(x),
];

/// The report as Markdown, for the Word and PDF files: headings in the
/// report's language, tables with the widths their text needs.
String execMarkdown(Meeting m) => inDocLang(docLangOf(m), () {
  final x = execOf(m) ?? const {};
  final b = StringBuffer()
    ..writeln('# ${_s(x['title'])}')
    ..writeln(
      '**${t('exec_date')}:** '
      '${m.createdAt.toLocal().toString().substring(0, 16)} · '
      '**${t('exec_length')}:** ${fmtTime(m.durationSec)}',
    );
  void line(String label, Object? text) {
    if (_s(text).isNotEmpty) b.writeln('**${t(label)}:** ${_flat(text)}');
  }

  line('people', x['participants']);
  if (_s(x['written_for']).isNotEmpty) {
    b.writeln('_${_flat(x['written_for'])}_');
  }
  line('exec_conclusion', x['conclusion']);
  line('exec_background', x['background']);

  void table(String title, List<String> heads, String widths, List<List> rows) {
    if (rows.isEmpty) return;
    b
      ..writeln('## ${t(title)}')
      ..writeln('| ${heads.map(t).join(' | ')} |')
      ..writeln(widths);
    for (final r in rows) {
      b.writeln('| ${r.map(_cell).join(' | ')} |');
    }
  }

  void list(String title, Iterable<String> lines) {
    if (lines.isEmpty) return;
    b.writeln('## ${t(title)}');
    lines.forEach(b.writeln);
  }

  table(
    'exec_figures',
    ['exec_item', 'exec_figure', 'exec_meaning'],
    '|---|--|----|',
    execFigures(x),
  );
  list(
    'exec_topics',
    execRows(x, 'topics', ['topic', 'detail', 'result']).expand(
      (e) => [
        '**${_flat(e[0])}**',
        if (e[1].isNotEmpty) _flat(e[1]),
        if (e[2].isNotEmpty) '**${t('exec_result')}:** ${_flat(e[2])}',
      ],
    ),
  );
  table(
    'exec_decide',
    ['exec_issue', 'exec_status', 'exec_proposal'],
    '|---|----|----|',
    execRows(x, 'decisions_needed', ['issue', 'status', 'proposal']),
  );
  list('exec_agreed', execAgreed(x).map((e) => '- ${_flat(e)}'));
  list(
    'exec_risks',
    execRows(x, 'risks', ['risk', 'impact', 'action']).indexed.map(
      (e) =>
          '${e.$1 + 1}. **${_flat(e.$2[0])}** '
          '${[for (final p in e.$2.skip(1))
            if (p.isNotEmpty) _flat(p)].join(' – ')}',
    ),
  );
  table(
    'exec_next',
    ['exec_task', 'owner', 'due'],
    '|------|---|--|',
    execRows(x, 'next_steps', ['task', 'owner', 'due']),
  );
  list(
    'exec_again',
    execRows(x, 'listen_again', [
      'time',
      'text',
    ]).map((e) => '- ${e[0].isEmpty ? '' : '**${e[0]}** '}${_flat(e[1])}'),
  );
  b
    ..writeln('---')
    ..writeln('_${t('ai_notice')}_');
  exportMarkLines(credit: false).forEach(b.writeln);
  return b.toString();
});

String _flat(Object? s) => _s(s).replaceAll(RegExp(r'\s*\n\s*'), ' ');

/// A table cell never holds the column mark, and is never blank: Word
/// gives blank cells room for a signature.
String _cell(Object? s) {
  final x = _flat(s).replaceAll('|', '/');
  return x.isEmpty ? '—' : x;
}
