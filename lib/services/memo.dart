/// The "agreement memo": a business document made from a meeting, laid out
/// the way partners write up what a meeting changed (for example a
/// "…（MTG反映版）" Word file): a one-line conclusion, then tables for what
/// changed against the previous version, who the parties are and their
/// roles, what each party can and cannot do, the operating rules agreed,
/// and a checklist of what is still open (priority, owner, deadline).
///
/// It is made on request with one AI call and kept in the meeting's
/// analysis under 'memo', so it is not paid for again and it syncs with the
/// meeting. Running the analysis again drops it (it would no longer match).
library;

import 'dart:convert';

import 'package:archive/archive.dart';

import '../models.dart';
import '../projects.dart';
import '../languages.dart';
import 'condense.dart' show contextLimit;
import 'export.dart' show meetingMarkdown;
import 'llm.dart';
import 'prompts.dart' show transcriptForPrompt;

String _s(Object? v) => v == null ? '' : '$v'.trim();
List _list(Object? v) => v is List ? v : const [];

Map<String, dynamic> _str() => {'type': 'string'};
Map<String, dynamic> _obj(Map<String, dynamic> p) => {
  'type': 'object',
  'properties': p,
  'required': p.keys.toList(),
  'additionalProperties': false,
};
Map<String, dynamic> _arr(Map<String, dynamic> item) => {
  'type': 'array',
  'items': item,
};

/// The memo's shape (all keys required, as Claude structured outputs needs).
final Map<String, dynamic> memoSchema = _obj({
  'title': _str(),
  'conclusion': _str(),
  'changes': _arr(_obj({'item': _str(), 'before': _str(), 'after': _str()})),
  'parties': _arr(_obj({'group': _str(), 'name': _str(), 'role': _str()})),
  'abilities': _arr(_obj({'party': _str(), 'can': _str(), 'cannot': _str()})),
  'rules': _arr(_obj({'topic': _str(), 'text': _str()})),
  'todo': _arr(
    _obj({
      'priority': {
        'type': 'string',
        'enum': ['high', 'medium', 'low'],
      },
      'task': _str(),
      'owner': _str(),
      'due': _str(),
    }),
  ),
});

const memoSchemaHint = '''
Reply with one JSON object only:
{"title":"","conclusion":"","changes":[{"item":"","before":"","after":""}],"parties":[{"group":"","name":"","role":""}],"abilities":[{"party":"","can":"","cannot":""}],"rules":[{"topic":"","text":""}],"todo":[{"priority":"high","task":"","owner":"","due":""}]}''';

String memoSystemPrompt(String outputLang, {required bool hasPrevious}) {
  final lang = outputLang == 'both'
      ? 'Write every text value in Vietnamese, then " / ", then the same text in Japanese.'
      : 'Write every text value in ${writtenName(outputLang)}.';
  final before = hasPrevious
      ? 'The user gave the PREVIOUS VERSION of this document. "before" is what it said about the item (or "—" when it said nothing); "after" is how this meeting changed, settled or added to it. List every item the meeting changed or added; leave out items it did not touch.'
      : 'There is no previous version. "before" is how things stood before this meeting as people in it describe it ("—" when nobody said); "after" is what this meeting changed, settled or added.';
  return '''
You turn a business meeting into an agreement memo, the kind partners send each other after a meeting: short, factual, every line something a reader can act on. The transcript may be in Vietnamese, Japanese, English or a mix. $lang
Keep names of people and companies, licence numbers, amounts, percentages and dates exactly as spoken. Use only what the meeting (and the previous version, when given) says; never invent a party, number, owner or deadline. When something was said to be unconfirmed, add "(to be confirmed)" in the document's language.
- title: "<parties or subject> <kind of document> (<meeting date> meeting update)", for example "A × B × C partnership scheme (2026-12-18 meeting update)".
- conclusion: 1-3 sentences with the bottom line: what was agreed, what starts first, what was split off or postponed.
- changes: $before item is a short label (scope, flow of money, target, contact, ...).
- parties: the parties involved and how they relate (who sends what to whom, who pays whom). group is the side or category (for example "Japan side / employer side"); name is the organisation or person, with licence or registration numbers when said; role is what it does and how it connects to the others. Add rows for the flow of money and the flow of people or goods when the meeting describes them (group "Flow of money", name "A → B → C").
- abilities: for each party (and "All" for shared points), what it can do and what it cannot do or must watch out for, under the agreed scheme and any rules or licences mentioned.
- rules: the operating rules agreed (scope, criteria, process, timelines, targets, contact channels, ...), one topic each.
- todo: everything still open: tasks, contracts to sign, filings, questions to settle. priority high when it blocks the start or has a near deadline; owner is the party or person; due is the deadline as said ("ASAP", a date, "before X starts"), or "" when none was said.
Leave a list empty when the meeting has nothing for it.''';
}

/// Plain text of a previous version the user picked: a Word file (.docx),
/// or any text file. Table cells are joined with " | ".
String previousVersionText(List<int> bytes, String name) {
  if (name.toLowerCase().endsWith('.docx')) {
    try {
      final zip = ZipDecoder().decodeBytes(bytes);
      final doc = zip.findFile('word/document.xml');
      if (doc == null) return '';
      final xml = utf8.decode(doc.content as List<int>, allowMalformed: true);
      final text = xml
          // A cell's last paragraph ends the cell, not the line.
          .replaceAll(RegExp(r'</w:p>\s*</w:tc>'), '</w:tc>')
          .replaceAll(RegExp(r'</w:tc>'), ' | ')
          .replaceAll(RegExp(r'</w:p>|</w:tr>|<w:br/>'), '\n')
          .replaceAll(RegExp(r'<[^>]+>'), '')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&quot;', '"')
          .replaceAll('&apos;', "'")
          .replaceAll('&amp;', '&')
          .replaceAll(RegExp(r'\n\s*\n+'), '\n');
      return [
        for (final l in text.split('\n'))
          l.replaceAll(RegExp(r'\s*\|\s*$'), '').trim(),
      ].where((l) => l.isNotEmpty).join('\n');
    } catch (_) {
      return '';
    }
  }
  return utf8.decode(bytes, allowMalformed: true).trim();
}

/// The memo saved for [m], or null.
Map<String, dynamic>? memoOf(Meeting m) {
  final v = m.analysis?['memo'];
  return v is Map ? Map<String, dynamic>.from(v) : null;
}

/// The newest memo made for an earlier meeting in the same project as [m],
/// as Markdown, to use as the previous version; null when there is none.
({Meeting meeting, String text})? previousMemo(
  Meeting m,
  List<Meeting> all,
  ProjectTree tree,
) {
  final project = tree.projectOf(m.id);
  if (project == null) return null;
  final earlier = [
    for (final o in all)
      if (o.id != m.id &&
          o.createdAt.isBefore(m.createdAt) &&
          tree.projectOf(o.id) == project &&
          memoOf(o) != null)
        o,
  ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  if (earlier.isEmpty) return null;
  return (
    meeting: earlier.first,
    text: memoMarkdown(memoOf(earlier.first)!, outputLang: 'en'),
  );
}

/// Makes the memo for [m]. [previous] is the text of the previous version
/// ('' for none). Long meetings send the report instead of the transcript.
Future<Map<String, dynamic>> makeMemo(
  Analyzer analyzer,
  Meeting m, {
  required String outputLang,
  required List<String> chain,
  String previous = '',
  String glossary = '',
}) async {
  var source = transcriptForPrompt(m, glossary: glossary);
  if (source.length > contextLimit(chain) * 0.8 && m.analysis != null) {
    source =
        'MEETING REPORT (the transcript is too long to send):\n'
        '${meetingMarkdown(m)}';
  }
  final prev = previous.trim();
  final r = await analyzer.requestJson(
    system: memoSystemPrompt(outputLang, hasPrevious: prev.isNotEmpty),
    user: source,
    task: prev.isEmpty
        ? 'Write the agreement memo for this meeting.'
        : 'PREVIOUS VERSION OF THE DOCUMENT:\n$prev\n\n'
              'Write the updated agreement memo for this meeting.',
    schema: memoSchema,
    hint: memoSchemaHint,
    mode: 'deep',
  );
  return {
    ...r,
    'lang': outputLang,
    'made': DateTime.now().toIso8601String(),
    if (prev.isNotEmpty) 'fromPrevious': true,
  };
}

/// Section headings in the memo's own language (not the app's).
const _heads = {
  'vi': [
    'Kết luận',
    '0. Những gì thay đổi sau cuộc họp',
    'Hạng mục|Trước đây|Sau cuộc họp',
    '1. Sơ đồ quan hệ (các bên và vai trò)',
    'Phân loại|Chủ thể|Vai trò / dòng chảy',
    '2. Việc làm được / không làm được (theo từng bên)',
    'Chủ thể|Làm được|Không làm được / lưu ý',
    '3. Quy tắc vận hành đã thống nhất',
    '4. Việc chưa xong — checklist',
    '☐|Ưu tiên|Việc chưa xong|Phụ trách|Hạn',
    'Cao|Trung bình|Thấp',
  ],
  'ja': [
    '結論',
    '0. MTGで変わったこと（修正・追加）',
    '項目|旧版の記載|MTG後の整理',
    '1. 相関図（MTG後の座組）',
    '区分|主体|役割・流れ',
    '2. できること／できないこと（主体別）',
    '主体|できること|できないこと・注意',
    '3. MTGで合意した運用ルール',
    '4. まだできていないこと — チェックリスト',
    '☐|優先度|未完了事項|担当|期限',
    '高|中|低',
  ],
  'en': [
    'Conclusion',
    '0. What the meeting changed',
    'Item|Before|After the meeting',
    '1. Parties and how they relate',
    'Side|Party|Role / flow',
    '2. What each party can and cannot do',
    'Party|Can do|Cannot do / watch out',
    '3. Operating rules agreed',
    '4. Still open — checklist',
    '☐|Priority|Open item|Owner|Due',
    'High|Medium|Low',
  ],
};

List<String> _headsFor(String lang) {
  if (lang == 'both') {
    return [
      for (final (i, v) in _heads['vi']!.indexed)
        v.contains('|')
            ? [
                for (final (j, c) in v.split('|').indexed)
                  c == '☐' ? c : '$c / ${_heads['ja']![i].split('|')[j]}',
              ].join('|')
            : '$v / ${_heads['ja']![i]}',
    ];
  }
  return _heads[lang] ?? _heads['en']!;
}

/// One table cell: no pipes or line breaks, '—' when empty.
String _cell(Object? v) {
  final s = _s(v).replaceAll('|', '／').replaceAll(RegExp(r'\s*\n\s*'), ' ');
  return s.isEmpty ? '—' : s;
}

String _row(Iterable<Object?> cells) => '| ${cells.map(_cell).join(' | ')} |';

String _table(String head, List<List<Object?>> rows) {
  final h = head.split('|');
  return [
    _row(h),
    '|${List.filled(h.length, '---').join('|')}|',
    for (final r in rows) _row(r),
  ].join('\n');
}

/// The memo as Markdown with pipe tables (also what the Word file is made
/// from). [outputLang] picks the headings; the memo's own 'lang' wins.
String memoMarkdown(Map<String, dynamic> memo, {String outputLang = 'vi'}) {
  final h = _headsFor(_s(memo['lang']).isEmpty ? outputLang : _s(memo['lang']));
  final prio = h[10].split('|');
  final b = StringBuffer();
  b.writeln('# ${_s(memo['title'])}');
  if (_s(memo['conclusion']).isNotEmpty) {
    b
      ..writeln()
      ..writeln('**${h[0]}: ${_s(memo['conclusion'])}**');
  }
  void section(String title, String body) {
    if (body.isEmpty) return;
    b
      ..writeln()
      ..writeln('## $title')
      ..writeln()
      ..writeln(body);
  }

  List<Map> maps(String k) => [
    for (final x in _list(memo[k]))
      if (x is Map) x,
  ];
  final changes = maps('changes');
  section(
    h[1],
    changes.isEmpty
        ? ''
        : _table(h[2], [
            for (final c in changes) [c['item'], c['before'], c['after']],
          ]),
  );
  final parties = maps('parties');
  section(
    h[3],
    parties.isEmpty
        ? ''
        : _table(h[4], [
            for (final p in parties) [p['group'], p['name'], p['role']],
          ]),
  );
  final abilities = maps('abilities');
  section(
    h[5],
    abilities.isEmpty
        ? ''
        : _table(h[6], [
            for (final a in abilities) [a['party'], a['can'], a['cannot']],
          ]),
  );
  final rules = maps('rules');
  section(
    h[7],
    [
      for (final r in rules)
        _s(r['topic']).isEmpty
            ? '- ${_s(r['text'])}'
            : '- **${_s(r['topic'])}**: ${_s(r['text'])}',
    ].join('\n'),
  );
  final todo = maps('todo');
  section(
    h[8],
    todo.isEmpty
        ? ''
        : _table(h[9], [
            for (final x in todo)
              [
                x['done'] == true ? '☑' : '☐',
                switch (_s(x['priority'])) {
                  'high' => prio[0],
                  'low' => prio[2],
                  _ => prio[1],
                },
                x['task'],
                x['owner'],
                x['due'],
              ],
          ]),
  );
  return b.toString();
}
