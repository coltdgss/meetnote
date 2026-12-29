import '../l10n.dart';
import '../languages.dart';
import '../models.dart';
import 'export.dart';
import 'export_mark.dart';

/// The analysis report, conclusion first and then what to decide, written inside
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
    'decisions_needed': _arr(
      _obj({'issue': _str, 'status': _str, 'proposal': _str}),
    ),
    'agreed': _arr(_str),
    'risks': _arr(_obj({'risk': _str, 'action': _str})),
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
{"exec":{"title":"","participants":"","written_for":"","conclusion":"",
 "decisions_needed":[{"issue":"","status":"","proposal":""}],"agreed":[""],
 "risks":[{"risk":"","action":""}],"next_steps":[{"task":"","owner":"","due":""}],
 "listen_again":[{"seg":0,"text":""}]}}''';

String execSystemPrompt(String outputLang) {
  final pair = writtenPair(outputLang);
  final lang = pair != null
      ? '${pair.$1}, with each text followed by a line break and the same text in ${pair.$2}'
      : writtenName(outputLang);
  return '''
You are a meeting analyst. From the meeting transcript, write an analysis report that starts with the conclusion and then says what must be decided, so that somebody who was not there can act on it. Do not address the report to a job title such as director or manager, and do not name its reader. Report language: $lang. Write every text value in that language, also when the transcript is in another one: translate ordinary words, and keep names, figures and product names exact.

FIELDS
- title: what the meeting was about, in one line.
- participants: who took part, by side, with roles as far as the transcript shows them.
- written_for: when the meeting had two or more sides, one short sentence saying from which side's view this report is written (the side, not a person or a job title), and that it is an assumption if the transcript does not say. Take that side in the whole report. "" when everybody is from one side.
- conclusion: the main conclusion in 2-3 sentences.
- decisions_needed: what must be decided, and by whom when the transcript says so. issue; status (what was said so far, and what is unknown); proposal (your recommendation).
- agreed: what was agreed, one point each. Say so when a point still waits for somebody's approval.
- risks: most important first. risk; action (how to handle it).
- next_steps: task; owner; due. Include tasks that nobody took on.
- listen_again: doubtful points worth hearing again: likely mishearings, figures that changed, statements that conflict. seg is the line number N of [#N]; text says what to check. Do not write line numbers in any text value.

RULES
- Use only what is in the transcript; write "unclear" (in the report language) for an owner or due date that is missing. The transcript comes from speech recognition and may contain wrong words: put doubtful points in listen_again.
- Keep apart what was decided, what is still being discussed and what you recommend. A joke or a polite "we will consider it" is not an agreement.
- Short sentences. Write figures as digits. Give dates as dates when the meeting date makes them certain.
- The printed report is one or two A4 pages: at most 6 decisions, 8 agreed points, 6 risks, 10 next steps and 5 points to hear again. Leave a list empty when there is nothing for it.''';
}

String _s(Object? v) => v == null ? '' : '$v'.trim();

/// The report as it is kept: the model's answer with the playing time of
/// each point to listen to again. Null when nothing usable came back.
Map<String, dynamic>? execFrom(Object? answer, List<Segment> segments) {
  if (answer is! Map || _s(answer['conclusion']).isEmpty) return null;
  final again = answer['listen_again'];
  return {
    ...Map<String, dynamic>.from(answer),
    'listen_again': [
      for (final e in again is List ? again : const [])
        if (e is Map && _s(e['text']).isNotEmpty)
          {
            'seg': e['seg'],
            'text': _s(e['text']),
            'time': switch (int.tryParse('${e['seg']}')) {
              final n? when n > 0 && n <= segments.length => fmtTime(
                segments[n - 1].start,
              ),
              _ => '',
            },
          },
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
    'exec_decide',
    ['exec_issue', 'exec_status', 'exec_proposal'],
    '|---|----|----|',
    execRows(x, 'decisions_needed', ['issue', 'status', 'proposal']),
  );
  list('exec_agreed', execAgreed(x).map((e) => '- ${_flat(e)}'));
  list(
    'exec_risks',
    execRows(x, 'risks', ['risk', 'action']).indexed.map(
      (e) =>
          '${e.$1 + 1}. **${_flat(e.$2[0])}** '
          '${_flat(e.$2[1])}',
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
