import 'export_mark.dart';
import '../l10n.dart';
import '../models.dart';
import 'export.dart' show docLangOf, participantsLine;

String _s(Object? v) => v == null ? '' : '$v'.trim();
List _list(Object? v) => v is List ? v : const [];

/// A 1-based line number from the analysis as a 0-based segment index, or
/// null when it is missing.
int? _line(Object? v) {
  final n = v is num ? v.toInt() : int.tryParse(_s(v));
  return n == null ? null : n - 1;
}

/// One part of the meeting's story: the lines it covers and the fixed
/// explanation that goes with them.
class StoryPart {
  StoryPart({
    required this.title,
    required this.first,
    required this.last,
    this.explain = '',
    this.link = '',
    this.points = const [],
    this.decisions = const [],
    this.tasks = const [],
    this.questions = const [],
  });

  final String title;

  /// First and last transcript line (0-based, inclusive).
  final int first;
  final int last;

  /// What happens in this part and why it matters.
  final String explain;

  /// How it follows from an earlier part or leads to a later one.
  final String link;

  /// Concrete points said in it.
  final List<String> points;
  final List<String> decisions;
  final List<String> tasks;
  final List<String> questions;
}

/// A part found in the analysis, before its lines are settled.
typedef _Raw = ({
  int start,
  int end,
  String title,
  String explain,
  String link,
  List<String> points,
});

/// The parts of the analysis that have start_seg, in order.
List<_Raw> _raws(
  Object? list,
  String titleKey,
  String explainKey, {
  String linkKey = '',
  String pointsKey = '',
}) {
  final out = <_Raw>[];
  for (final e in _list(list)) {
    if (e is! Map) continue;
    final a = _line(e['start_seg']);
    if (a == null) continue;
    final b = _line(e['end_seg']) ?? a;
    out.add((
      start: a,
      end: b < a ? a : b,
      title: _s(e[titleKey]),
      explain: _s(e[explainKey]),
      link: linkKey.isEmpty ? '' : _s(e[linkKey]),
      points: [
        if (pointsKey.isNotEmpty)
          for (final p in _list(e[pointsKey]))
            if (_s(p).isNotEmpty) _s(p),
      ],
    ));
  }
  out.sort((x, y) => x.start.compareTo(y.start));
  return out;
}

int _overlap(int a1, int b1, int a2, int b2) {
  final lo = a1 > a2 ? a1 : a2;
  final hi = b1 < b2 ? b1 : b2;
  return hi < lo ? 0 : hi - lo + 1;
}

/// The meeting split into the parts of its story, each with a fixed
/// explanation taken from the analysis already made (the storyline of the
/// overview, else the timeline, else the topics), so it costs no AI call
/// and reads the same every time it is sent.
///
/// Every transcript line belongs to exactly one part: a part runs from its
/// own first line to the line before the next part, the first part starts
/// at the top and the last runs to the end. Without an analysis the whole
/// transcript is one part with no explanation.
List<StoryPart> storyParts(Meeting m) {
  final n = m.segments.length;
  final a = m.analysis ?? const {};
  final o = a['overview'] is Map ? a['overview'] as Map : const {};
  final storyline = _raws(o['storyline'], '', 'what', linkKey: 'link');
  final timeline = _raws(a['timeline'], 'topic', 'summary');
  final topics = _raws(a['topics'], 'title', '', pointsKey: 'points');
  final base = storyline.isNotEmpty
      ? storyline
      : timeline.isNotEmpty
      ? timeline
      : topics;
  // Parts that start past the end of the transcript (an edited, shorter
  // transcript) are dropped; two parts on the same line become one.
  final raws = <_Raw>[];
  for (final r in base) {
    if (n > 0 && r.start >= n) continue;
    if (raws.isNotEmpty && raws.last.start == r.start) continue;
    raws.add(r);
  }
  if (raws.isEmpty) {
    return n == 0 ? const [] : [StoryPart(title: '', first: 0, last: n - 1)];
  }

  // Items said at a line, for the part that holds that line.
  List<({int seg, String text})> cited(
    Object? list,
    String Function(Map) text,
  ) => [
    for (final e in _list(list))
      if (e is Map &&
          e['verified'] != false &&
          _line(e['seg']) != null &&
          text(e).isNotEmpty)
        (seg: _line(e['seg'])!, text: text(e)),
  ];
  final decisions = cited([
    for (final d in _list(a['decisions']))
      if (d is Map && _s(d['status']) != 'changed') d,
  ], (e) => _s(e['text']));
  final tasks = cited(
    a['action_items'],
    (e) => [
      _s(e['task']),
      if (_s(e['owner']).isNotEmpty) _s(e['owner']),
      if (_s(e['due']).isNotEmpty) _s(e['due']),
    ].join(' · '),
  );
  final questions = cited(a['customer_questions'], (e) {
    final q = _s(e['question']);
    if (q.isEmpty) return '';
    final answered = e['answered'] != false && _s(e['answer']).isNotEmpty;
    return '$q → ${answered ? _s(e['answer']) : t('not_answered')}';
  });

  final parts = <StoryPart>[];
  for (final (i, r) in raws.indexed) {
    final first = i == 0 ? 0 : r.start;
    final last = i == raws.length - 1
        ? (n == 0 ? r.end : n - 1)
        : raws[i + 1].start - 1;
    // A storyline phase has no title of its own: take the topic or
    // timeline item that shares most of its lines.
    var title = r.title;
    var points = r.points;
    if (identical(base, storyline) || identical(base, timeline)) {
      _Raw? best;
      var most = 0;
      for (final x in [...topics, ...timeline]) {
        final ov = _overlap(r.start, r.end, x.start, x.end);
        if (ov > most) {
          most = ov;
          best = x;
        }
      }
      if (title.isEmpty && best != null) title = best.title;
      if (points.isEmpty) {
        points = [
          for (final x in topics)
            if (_overlap(r.start, r.end, x.start, x.end) > 0) ...x.points,
        ].take(6).toList();
      }
    }
    List<String> inPart(List<({int seg, String text})> items) => [
      for (final e in items)
        if (e.seg >= first && e.seg <= last) e.text,
    ];
    parts.add(
      StoryPart(
        title: title,
        first: first,
        last: last,
        explain: r.explain,
        link: r.link,
        points: points,
        decisions: inPart(decisions),
        tasks: inPart(tasks),
        questions: inPart(questions),
      ),
    );
  }
  return parts;
}

/// The meeting as a story to send: opening, then each part with its fixed
/// explanation followed by what was said in it, then the conclusion. Built
/// from the analysis already made, as Markdown for the Word, PDF and text
/// makers.
String storyMarkdown(Meeting m) =>
    inDocLang(docLangOf(m), () => _storyMarkdown(m));

String _storyMarkdown(Meeting m) {
  final a = m.analysis ?? const {};
  final o = a['overview'] is Map ? a['overview'] as Map : const {};
  final title = m.title.startsWith('#') ? m.title.substring(1).trim() : m.title;
  final b = StringBuffer()
    ..writeln('# $title')
    ..writeln()
    ..writeln(
      '${m.createdAt.toLocal().toString().substring(0, 16)} · ${fmtTime(m.durationSec)}',
    )
    ..writeln();
  final who = participantsLine(o);
  if (who.isNotEmpty) {
    b
      ..writeln('**${t('overview_participants')}:** $who')
      ..writeln();
  } else if (m.attendees.isNotEmpty) {
    b
      ..writeln(
        '**${t('attendees')}:** ${m.attendees.map((x) => x.label).join(', ')}',
      )
      ..writeln();
  }
  final opening = _s(o['goal']).isNotEmpty ? _s(o['goal']) : _s(a['summary']);
  if (opening.isNotEmpty) {
    b
      ..writeln('## ${t('brief_opening')}')
      ..writeln(opening)
      ..writeln();
  }

  final parts = storyParts(m);
  final segs = m.segments;
  for (final (i, p) in parts.indexed) {
    final from = p.first < segs.length ? fmtTime(segs[p.first].start) : '';
    final to = p.last < segs.length && p.last >= 0
        ? fmtTime(segs[p.last].end)
        : '';
    final when = from.isEmpty ? '' : ' · $from–$to';
    b.writeln(
      '## ${t('story_part')} ${i + 1}$when${p.title.isEmpty ? '' : ' · ${p.title}'}',
    );
    final link = i > 0 ? p.link : '';
    if (p.explain.isNotEmpty) {
      b.writeln('**${t('story_explain')}:** ${p.explain}');
    }
    if (link.isNotEmpty) b.writeln('**${t('story_link')}:** $link');
    if (p.explain.isNotEmpty || link.isNotEmpty) b.writeln();
    for (final x in p.points) {
      b.writeln('- $x');
    }
    if (p.points.isNotEmpty) b.writeln();
    for (final (label, items) in [
      (t('decisions'), p.decisions),
      (t('action_items'), p.tasks),
      (t('customer_questions'), p.questions),
    ]) {
      if (items.isEmpty) continue;
      b.writeln('**$label:**');
      for (final x in items) {
        b.writeln('- $x');
      }
      b.writeln();
    }
    if (p.first < segs.length) {
      b
        ..writeln('**${t('story_words')}:**')
        ..writeln();
      for (var k = p.first; k <= p.last && k < segs.length; k++) {
        final s = segs[k];
        b
          ..writeln(
            '[${fmtTime(s.start)}] **${m.speakerName(s.speaker)}**: ${s.text}',
          )
          ..writeln();
      }
    }
  }

  // Conclusion: the outcome, what still stands, who does what.
  final outcome = _s(o['outcome']);
  final open = [
    for (final e in _list(a['customer_questions']))
      if (e is Map &&
          _s(e['question']).isNotEmpty &&
          (e['answered'] == false || _s(e['answer']).isEmpty))
        _s(e['question']),
  ];
  final tasks = [
    for (final e in _list(a['action_items']))
      if (e is Map && _s(e['task']).isNotEmpty)
        [
          _s(e['task']),
          if (_s(e['owner']).isNotEmpty) _s(e['owner']),
          if (_s(e['due']).isNotEmpty) _s(e['due']),
        ].join(' · '),
  ];
  if (outcome.isNotEmpty || tasks.isNotEmpty || open.isNotEmpty) {
    b.writeln('## ${t('brief_conclusion')}');
    if (outcome.isNotEmpty) {
      b
        ..writeln(outcome)
        ..writeln();
    }
    if (tasks.isNotEmpty) {
      b.writeln('**${t('brief_next')}:**');
      for (final x in tasks) {
        b.writeln('- $x');
      }
      b.writeln();
    }
    if (open.isNotEmpty) {
      b.writeln('**${t('brief_open')}:**');
      for (final x in open) {
        b.writeln('- $x');
      }
      b.writeln();
    }
  }
  final mark = exportMarkLines();
  if (mark.isNotEmpty) {
    b.writeln('---');
    mark.forEach(b.writeln);
  }
  return b.toString();
}
