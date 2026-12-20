import '../l10n.dart';
import '../models.dart';
import 'export.dart' show docLangOf;

String _s(Object? v) => v == null ? '' : '$v'.trim();
List _list(Object? v) => v is List ? v : const [];

/// The most points the body of the short summary lists.
const briefMaxPoints = 7;

/// Texts of a list of report points (maps with 'text', or plain strings),
/// in the order they came up in the meeting. Points whose quote could not
/// be found in the transcript (verified: false) are left out: a summary
/// sent to others carries only what was really said.
List<String> _texts(Object? v, [String key = 'text']) {
  final items = [
    for (final (i, x) in _list(v).indexed)
      if (x is Map && _s(x[key]).isNotEmpty && x['verified'] != false)
        (
          seg: x['seg'] is num ? (x['seg'] as num).toInt() : null,
          i: i,
          t: _s(x[key]),
        )
      else if (x is String && x.trim().isNotEmpty)
        (seg: null, i: i, t: x.trim()),
  ];
  if (items.every((e) => e.seg != null)) {
    items.sort(
      (a, b) => a.seg != b.seg ? a.seg!.compareTo(b.seg!) : a.i.compareTo(b.i),
    );
  }
  return [for (final e in items) e.t];
}

/// Removes repeats (same text, case and spacing ignored), keeping order.
List<String> _unique(Iterable<String> lines) {
  final seen = <String>{};
  return [
    for (final l in lines)
      if (seen.add(l.toLowerCase().replaceAll(RegExp(r'\s+'), ' '))) l,
  ];
}

/// A short plain-text summary to send to people who were not there:
/// an opening (why the meeting was held), a body of key points as a list,
/// and a conclusion (outcome, decisions, who does what). Built from the
/// analysis already made, so it costs no extra AI call.
///
/// Returns '' when the meeting has no analysis yet.
String meetingBrief(Meeting m) =>
    inDocLang(docLangOf(m), () => _meetingBrief(m));

String _meetingBrief(Meeting m) {
  final a = m.analysis;
  if (a == null || a.isEmpty) return '';
  final o = a['overview'] is Map ? a['overview'] as Map : const {};
  final b = StringBuffer();
  final title = m.title.startsWith('#') ? m.title.substring(1).trim() : m.title;
  final when = m.createdAt.toLocal().toString().substring(0, 16);
  b
    ..writeln(title)
    ..writeln('$when · ${fmtTime(m.durationSec)}')
    ..writeln();

  // Opening: the goal, or failing that the general summary.
  final opening = _s(o['goal']).isNotEmpty ? _s(o['goal']) : _s(a['summary']);
  if (opening.isNotEmpty) {
    b
      ..writeln('${t('brief_opening')}:')
      ..writeln(opening)
      ..writeln();
  }

  // Body: the key points, else the key facts, highlights or topics.
  var points = _texts(a['key_points']);
  if (points.isEmpty) points = _texts(o['key_facts']);
  if (points.isEmpty) points = _texts(a['highlights']);
  if (points.isEmpty) points = _texts(a['topics'], 'title');
  points = _unique(points).take(briefMaxPoints).toList();
  if (points.isNotEmpty) {
    b.writeln('${t('brief_body')}:');
    for (final p in points) {
      b.writeln('- $p');
    }
    b.writeln();
  }

  // Conclusion: the outcome, then what was decided and who does what.
  final outcome = _s(o['outcome']);
  var decided = _texts([
    for (final d in _list(a['decisions']))
      if (d is Map && _s(d['status']) != 'changed') d,
  ]);
  if (decided.isEmpty) decided = _texts(o['conclusions']);
  decided = _unique(decided).where((d) => d != outcome).toList();
  final tasks = [
    for (final e in _list(a['action_items']))
      if (e is Map && _s(e['task']).isNotEmpty)
        [
          _s(e['task']),
          if (_s(e['owner']).isNotEmpty) _s(e['owner']),
          if (_s(e['due']).isNotEmpty) _s(e['due']),
        ].join(' · '),
  ];
  final open = [
    for (final e in _list(a['customer_questions']))
      if (e is Map &&
          _s(e['question']).isNotEmpty &&
          (e['answered'] == false || _s(e['answer']).isEmpty))
        _s(e['question']),
  ];
  if (outcome.isNotEmpty ||
      decided.isNotEmpty ||
      tasks.isNotEmpty ||
      open.isNotEmpty) {
    b.writeln('${t('brief_conclusion')}:');
    if (outcome.isNotEmpty) b.writeln(outcome);
    for (final d in decided) {
      b.writeln('- $d');
    }
    if (tasks.isNotEmpty) {
      b.writeln('${t('brief_next')}:');
      for (final x in tasks) {
        b.writeln('- $x');
      }
    }
    if (open.isNotEmpty) {
      b.writeln('${t('brief_open')}:');
      for (final q in open) {
        b.writeln('- $q');
      }
    }
    b.writeln();
  }
  return b.toString().trimRight();
}
