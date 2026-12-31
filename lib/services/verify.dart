/// Checks the model's output against the transcript in code, so the app does
/// not have to trust the model about what was said or when.
library;

import 'package:flutter/foundation.dart' show setEquals;

import '../models.dart';
import 'spoken_numbers.dart';

/// Lower case, without spaces, punctuation or symbols. Works for Japanese,
/// which has no spaces, as well as for Vietnamese.
String normalizeForMatch(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[\s\p{P}\p{S}]', unicode: true), '');

Set<String> _bigrams(String s) => {
  for (var i = 0; i + 1 < s.length; i++) s.substring(i, i + 2),
};

/// Share of the quote's character pairs that appear in [text].
double _coverage(String quote, String text) {
  final q = _bigrams(quote);
  if (q.isEmpty) return 0;
  final t = _bigrams(text);
  return q.where(t.contains).length / q.length;
}

/// Where a quote is in the transcript. [index] is a 0-based segment index.
typedef Located = ({int? index, bool verified});

/// Finds [quote] near the cited 1-based segment [seg]: in that segment, in a
/// neighbour (the model is often off by one, and a sentence can span two
/// segments), or anywhere else in the meeting. A quote that matches almost
/// exactly (small recognition or punctuation differences) counts as found.
Located locateQuote(List<Segment> segments, Object? seg, String quote) {
  final n = segments.length;
  final cited = seg is num ? seg.toInt() - 1 : int.tryParse('$seg') ?? 0;
  final idx = cited >= 0 && cited < n ? cited : null;
  final q = normalizeForMatch(quote);
  if (q.isEmpty || n == 0) return (index: idx, verified: false);

  String norm(int i) => normalizeForMatch(segments[i].text);
  String pair(int i) => i + 1 < n ? norm(i) + norm(i + 1) : norm(i);

  final near = idx == null
      ? <int>[]
      : [idx, idx - 1, idx + 1, idx - 2, idx + 2].where((i) => i >= 0 && i < n);
  for (final i in near) {
    if (norm(i).contains(q)) return (index: i, verified: true);
  }
  for (final i in near) {
    if (pair(i).contains(q)) return (index: i, verified: true);
  }
  for (var i = 0; i < n; i++) {
    if (pair(i).contains(q)) return (index: i, verified: true);
  }
  for (final i in near) {
    if (_coverage(q, pair(i)) >= 0.85) return (index: i, verified: true);
  }
  return (index: idx, verified: false);
}

/// The text of a report point. Points are objects with text, seg and quote;
/// reports saved before citations were added hold plain strings.
String pointText(Object? x) =>
    x is Map ? '${x['text'] ?? x['task'] ?? ''}'.trim() : '${x ?? ''}'.trim();

/// Full-width digits and the like, as ASCII digits.
String _asciiDigits(String s) => s.replaceAllMapped(
  RegExp('[０-９]'),
  (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xFF10 + 0x30),
);

/// Numbers in [s], without thousands or decimal separators: "1.500.000"
/// and "1,5" become "1500000" and "15".
Iterable<String> _numbers(String s) =>
    RegExp(r'\d+(?:[.,]\d+)*')
        .allMatches(_asciiDigits(s))
        .map((m) => m[0]!.replaceAll(RegExp('[.,]'), ''));

/// Whether two texts hold the same figures, as a translation should. Single
/// digits do not count: one language writes them as words, another does not.
bool sameNumbers(String a, String b) {
  Set<String> figures(String s) => {
    for (final n in _numbers(s))
      if (n.length >= 2) n,
  };
  return setEquals(figures(a), figures(b));
}

/// All numbers said in the meeting, for [unseenNumbers].
Set<String> transcriptNumbers(List<Segment> segments) => {
  for (final s in segments) ..._numbers(s.text),
  // Numbers the speech engine wrote as words: "one thousand and twenty".
  for (final s in segments) ...spokenNumbers(s.text),
  // Each digit group alone too, so "1.500" also matches a report's "500".
  for (final s in segments)
    for (final m in RegExp(r'\d+').allMatches(_asciiDigits(s.text))) m[0]!,
};

/// Numbers of two or more digits in the model's own words that nobody said
/// in the meeting: the usual sign of an invented figure. Single digits are
/// skipped because people often say them as words ("ba", "三").
List<String> unseenNumbers(String text, Set<String> said) => [
  // "[#18]" points to a transcript line; it is not a figure.
  for (final n in {..._numbers(text.replaceAll(RegExp(r'#\d+'), ' '))})
    if (n.length >= 2 && !said.any((x) => x.contains(n))) n,
];

/// Dates and clock times in a text. A date worked out from "next Friday" is
/// right without anybody having said it, and a time tells where a line is.
final _datesAndTimes = RegExp(
  r'\d{1,2}:\d{2}(?::\d{2})?'
  r'|\d{1,4}\s*[年月日년월일]'
  r'|\d{4}-\d{2}-\d{2}|\d{4}/\d{1,2}/\d{1,2}'
  r'|(?<![\d.,/])(?:0?[1-9]|[12]\d|3[01])/(?:0?[1-9]|1[0-2]|[12]\d|3[01])(?:/\d{2,4})?(?![\d%/])'
  r'|(?<![\d.,])\d{1,2}\.\d{1,2}\.(?:\d{2,4})?(?!\d)'
  r'|(?:ngày|tháng|năm)\s+\d{1,4}'
  '|$_monthName\\.?\\s+\\d{1,2}(?:st|nd|rd|th)?\\b(?:,?\\s+\\d{4}\\b)?'
  '|\\b\\d{1,2}(?:st|nd|rd|th|\\.)?\\s+(?:de\\s+|of\\s+)?$_monthName'
  '(?:\\s+(?:de\\s+)?\\d{4}\\b)?',
  caseSensitive: false,
  unicode: true,
);
const _monthName =
    r'(?:jan(?:uary|uar)?|feb(?:ruary|ruar)?|mar(?:ch)?|märz|apr(?:il)?|may|mai'
    r'|june?|juni|july?|juli|aug(?:ust)?|sept?(?:ember)?|o[ck]t(?:ober)?'
    r'|nov(?:ember)?|de[cz](?:ember)?|enero|febrero|marzo|abril|mayo|junio'
    r'|julio|agosto|septiembre|octubre|noviembre|diciembre|janeiro|fevereiro'
    r'|março|maio|junho|julho|setembro|outubro|novembro|dezembro)(?!\p{L})';

/// Numbers in the director's report that nobody said. Its due dates are
/// often worked out from the meeting date, so dates do not count, and
/// neither do the points to listen to again, which name doubtful figures.
List<String> execUnseen(Map exec, Set<String> said) => {
  for (final text in [
    for (final k in const ['title', 'conclusion', 'background']) exec[k],
    ...exec['agreed'] is List ? exec['agreed'] as List : const [],
    for (final (list, keys) in const [
      ('decisions_needed', ['issue', 'status', 'proposal']),
      ('figures', ['item', 'figure', 'note']),
      ('topics', ['topic', 'detail', 'result']),
      ('risks', ['risk', 'impact', 'action']),
      ('next_steps', ['task']),
    ])
      for (final e in exec[list] is List ? exec[list] as List : const [])
        if (e is Map)
          for (final k in keys) e[k],
  ])
    ...unseenNumbers('${text ?? ''}'.replaceAll(_datesAndTimes, ' '), said),
}.toList();

/// What is wrong with one [part] of a report, as far as code can tell: how
/// many of its quotes are not in the transcript, and which numbers anywhere
/// in its own words nobody said. Whether it understood the meeting, code
/// cannot tell.
({int quotes, List<String> numbers}) partFaults(
  Map<String, dynamic> part,
  List<Segment> segments,
) {
  final said = transcriptNumbers(segments);
  final v = verifyAnalysis(part, segments)['verification'] as Map;
  final numbers = <String>{};
  void walk(Object? x) {
    switch (x) {
      case Map():
        for (final e in x.entries) {
          if (e.key != 'quote') walk(e.value);
        }
      case List():
        x.forEach(walk);
      case String():
        numbers.addAll(
          unseenNumbers(
            x
                .replaceAll(_datesAndTimes, ' ')
                // The score of the discussion: "7 out of 10", "7/10".
                .replaceAll(RegExp(r'(?:/|out of|trên)\s*10\b'), ' '),
            said,
          ),
        );
    }
  }

  walk(part);
  return (
    quotes: (v['checked'] as int) - (v['verified'] as int),
    numbers: numbers.toList(),
  );
}

/// Returns a copy of [analysis] in which every cited item carries
/// `time` (from the real segment start), the corrected 1-based `seg`, and
/// `verified` (whether its quote is really in the transcript). Items whose
/// text holds a number that was never said get `unseen` with those numbers.
/// Timeline items get `start` and `end` from their segment numbers.
/// `verification` counts the checked and found quotes and the flagged items.
///
/// Safe to run again on its own output, for example after the user edited
/// the transcript.
Map<String, dynamic> verifyAnalysis(
  Map<String, dynamic> analysis,
  List<Segment> segments,
) {
  final out = Map<String, dynamic>.from(analysis);
  final said = transcriptNumbers(segments);
  var checked = 0, found = 0, flagged = 0;
  // Providers without schema enforcement may put a plain string where an
  // object belongs; the screens expect objects, so keep only those.
  List<dynamic> objects(Object? list) => [
    for (final x in (list is List ? list : const []))
      if (x is Map) x,
  ];

  /// The model's own words in an item, where an invented number would be.
  String ownWords(Map e) => [
    for (final k in const [
      'text',
      'task',
      'due',
      'claim',
      'evidence',
      'description',
      'answer',
    ])
      if (e[k] != null) '${e[k]}',
  ].join(' ');

  Map<String, dynamic> check(Map raw) {
    final e = Map<String, dynamic>.from(raw);
    final unseen = unseenNumbers(ownWords(e), said);
    if (unseen.isEmpty) {
      e.remove('unseen');
    } else {
      e['unseen'] = unseen;
      flagged++;
    }
    if (!e.containsKey('seg')) return e;
    final r = locateQuote(segments, e['seg'], '${e['quote'] ?? ''}');
    checked++;
    if (r.verified) found++;
    e['verified'] = r.verified;
    if (r.index != null) {
      e['seg'] = r.index! + 1;
      e['time'] = fmtTime(segments[r.index!].start);
    } else {
      e['time'] = '';
    }
    return e;
  }

  List<dynamic> checkList(Object? list) => [
    for (final raw in objects(list)) check(raw as Map),
  ];

  // Points of the summary tab: objects are checked, old plain strings kept.
  List<dynamic> checkPoints(Object? list) => [
    for (final x in (list is List ? list : const []))
      if (x is Map) check(x) else if ('$x'.trim().isNotEmpty) '$x',
  ];

  // Only the parts the report has: a fast report arrives part by part, and a
  // part not written yet must stay missing rather than become empty.
  bool has(String k) => analysis.containsKey(k);

  if (has('key_points')) {
    out['key_points'] = checkPoints(analysis['key_points']);
  }
  if (has('decisions')) out['decisions'] = checkPoints(analysis['decisions']);
  if (has('customer_intent') && analysis['customer_intent'] is Map) {
    final c = Map<String, dynamic>.from(analysis['customer_intent'] as Map);
    c['evidence'] = checkPoints(c['evidence']);
    out['customer_intent'] = c;
  }
  if (has('risks')) out['risks'] = checkPoints(analysis['risks']);
  if (has('customer_questions')) {
    out['customer_questions'] = checkList(analysis['customer_questions']);
  }
  if (has('highlights')) {
    out['highlights'] = checkPoints(analysis['highlights']);
  }
  if (has('overview') && analysis['overview'] is Map) {
    final o = Map<String, dynamic>.from(analysis['overview'] as Map);
    o['conclusions'] = checkPoints(o['conclusions']);
    out['overview'] = o;
  }
  if (has('action_items')) {
    out['action_items'] = checkList(analysis['action_items']);
  }

  // Its texts come from earlier meetings, so only the quotes are checked.
  if (has('follow_up')) {
    out['follow_up'] = [
      for (final raw in objects(analysis['follow_up']))
        () {
          final e = Map<String, dynamic>.from(raw as Map);
          if (e['seg'] == null) return e;
          final r = locateQuote(segments, e['seg'], '${e['quote'] ?? ''}');
          e['verified'] = r.verified;
          if (r.index case final i?) {
            e['seg'] = i + 1;
            e['time'] = fmtTime(segments[i].start);
          }
          return e;
        }(),
    ];
  }

  if (analysis['exec'] case final Map x) {
    final unseen = execUnseen(x, said);
    out['exec'] = {
      for (final e in x.entries)
        if (e.key != 'unseen') e.key: e.value,
      if (unseen.isNotEmpty) 'unseen': unseen,
    };
    if (unseen.isNotEmpty) flagged++;
  }

  final summaryUnseen = unseenNumbers('${analysis['summary'] ?? ''}', said);
  if (summaryUnseen.isEmpty) {
    out.remove('summary_unseen');
  } else {
    out['summary_unseen'] = summaryUnseen;
    flagged++;
  }

  final logic = analysis['logic'] is Map ? analysis['logic'] : {};
  if (has('logic') && logic is Map) {
    final l = Map<String, dynamic>.from(logic);
    for (final k in const ['arguments', 'contradictions', 'fallacies']) {
      l[k] = checkList(l[k]);
    }
    out['logic'] = l;
  }

  int? segIndex(Object? v) {
    final i = (v is num ? v.toInt() : int.tryParse('$v') ?? 0) - 1;
    if (segments.isEmpty) return null;
    return i.clamp(0, segments.length - 1);
  }

  if (has('topics')) {
    out['topics'] = [
      for (final raw in objects(analysis['topics']))
        () {
          final e = Map<String, dynamic>.from(raw as Map);
          final a = segIndex(e['start_seg']);
          final b = segIndex(e['end_seg']) ?? a;
          if (a != null && b != null) {
            e['start'] = fmtTime(segments[a].start);
            e['end'] = fmtTime(segments[b < a ? a : b].end);
            e['start_seg'] = a + 1;
          }
          return e;
        }(),
    ];
  }
  if (has('timeline')) {
    out['timeline'] = [
      for (final raw in objects(analysis['timeline']))
        if (raw is Map && raw.containsKey('start_seg'))
          () {
            final e = Map<String, dynamic>.from(raw);
            final a = segIndex(e['start_seg']);
            final b = segIndex(e['end_seg']) ?? a;
            if (a != null && b != null) {
              e['start'] = fmtTime(segments[a].start);
              e['end'] = fmtTime(segments[b < a ? a : b].end);
            }
            return e;
          }()
        else
          raw,
    ];
  }

  out['verification'] = {
    'checked': checked,
    'verified': found,
    if (flagged > 0) 'unseen': flagged,
  };
  return out;
}

/// Applies the term pass's corrections, but only where the wrong text really
/// occurs in the cited segment (or a direct neighbour). Returns the new
/// segments and how many corrections were applied.
({List<Segment> segments, int applied}) applyCorrections(
  List<Segment> segments,
  Object? corrections,
) {
  final out = [...segments];
  var applied = 0;
  for (final c in (corrections as List?) ?? const []) {
    if (c is! Map) continue;
    final wrong = '${c['wrong'] ?? ''}';
    final right = '${c['right'] ?? ''}';
    if (wrong.trim().isEmpty || right.trim().isEmpty || wrong == right) {
      continue;
    }
    // Do not let a "correction" rewrite whole sentences.
    if (wrong.length > 40 || right.length > 60) continue;
    final seg = c['seg'];
    final cited = (seg is num ? seg.toInt() : int.tryParse('$seg') ?? 0) - 1;
    for (final i in [cited, cited - 1, cited + 1]) {
      if (i < 0 || i >= out.length) continue;
      if (!out[i].text.contains(wrong)) continue;
      out[i] = out[i].withText(out[i].text.replaceAll(wrong, right));
      applied++;
      break;
    }
  }
  return (segments: out, applied: applied);
}
