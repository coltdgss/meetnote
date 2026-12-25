import 'follow_up.dart';

import 'dart:convert';

import '../brand.dart';
import '../l10n.dart';
import '../languages.dart';
import '../models.dart';
import '../settings.dart';
import 'verify.dart';

List _list(Object? v) => v is List ? v : const [];
String _s(Object? v) => v == null ? '' : '$v'.trim();

/// The customer intent as labelled lines: primary and secondary goal,
/// interest level and the assessment.
List<String> intentLines(Map ci) => [
  if (_s(ci['primary']).isNotEmpty)
    '**${t('intent_primary')}:** ${_s(ci['primary'])}',
  if (_s(ci['secondary']).isNotEmpty)
    '**${t('intent_secondary')}:** ${_s(ci['secondary'])}',
  if (const {'high', 'medium', 'low', 'unknown'}.contains(_s(ci['interest'])))
    '**${t('intent_interest')}:** ${t('interest_${_s(ci['interest'])}')}',
  if (_s(ci['assessment']).isNotEmpty) _s(ci['assessment']),
];

/// "Lan (sales lead, our side); B (IT manager, customer)": who is who, from
/// the overview the analysis wrote.
String participantsLine(Map o) => [
  for (final p in _list(o['participants']))
    if (p is Map && (_s(p['name']).isNotEmpty || _s(p['speaker']).isNotEmpty))
      [
        _s(p['name']).isNotEmpty ? _s(p['name']) : _s(p['speaker']),
        if (_s(p['role']).isNotEmpty) '(${_s(p['role'])})',
      ].join(' '),
].join('; ');

/// The Markdown report as plain text, for a .txt file: no # or ** marks,
/// headings underlined instead.
String markdownToText(String markdown) {
  final b = StringBuffer();
  for (final raw in const LineSplitter().convert(markdown)) {
    var line = raw.trimRight().replaceAll('**', '');
    if (line.length > 2 && line.startsWith('_') && line.endsWith('_')) {
      line = line.substring(1, line.length - 1).trimRight();
    }
    if (line.startsWith('# ')) {
      final h = line.substring(2);
      b
        ..writeln(h)
        ..writeln('=' * h.length.clamp(3, 60));
    } else if (line.startsWith('## ')) {
      final h = line.substring(3);
      b
        ..writeln()
        ..writeln(h)
        ..writeln('-' * h.length.clamp(3, 60));
    } else if (line == '---') {
      b.writeln('-' * 40);
    } else {
      b.writeln(line);
    }
  }
  return b.toString();
}

/// Language the meeting's report was written in: the one saved with the
/// analysis, else the meeting's report language (then the app default).
/// Headings of everything sent out use it (see [inDocLang]).
String docLangOf(Meeting m) {
  final saved = m.analysis?['report_lang'];
  if (saved is String && saved.isNotEmpty) return saved;
  final s = Settings.instance;
  return reportLangFor(m.outputLang ?? s.outputLang, m.meetingLang);
}

/// Builds a Markdown report of the analysis and transcript, with headings
/// in the report's language.
String meetingMarkdown(Meeting m) =>
    inDocLang(docLangOf(m), () => _meetingMarkdown(m));

String _meetingMarkdown(Meeting m) {
  final a = m.analysis ?? const {};
  final logic = (a['logic'] as Map?) ?? const {};
  final b = StringBuffer()
    ..writeln(
      '# ${m.title.startsWith('#') ? m.title.substring(1).trim() : m.title}',
    )
    ..writeln()
    ..writeln(
      '${m.createdAt.toLocal().toString().substring(0, 16)} · ${fmtTime(m.durationSec)}',
    )
    ..writeln();
  if (m.attendees.isNotEmpty) {
    b
      ..writeln(
        '**${t('attendees')}:** ${m.attendees.map((a) => a.label).join(', ')}',
      )
      ..writeln();
  }
  final o = a['overview'] is Map ? a['overview'] as Map : const {};
  final who = participantsLine(o);
  if (who.isNotEmpty) {
    b
      ..writeln('**${t('overview_participants')}:** $who')
      ..writeln();
  }
  if (m.meetingType != null && m.meetingType!.isNotEmpty) {
    b
      ..writeln('**${t('meeting_type')}:** ${t('type_${m.meetingType}')}')
      ..writeln();
  }

  void section(String title, Iterable<String> lines) {
    final l = lines.where((x) => x.trim().isNotEmpty).toList();
    if (l.isEmpty) return;
    b.writeln('## $title');
    for (final x in l) {
      b.writeln('- $x');
    }
    b.writeln();
  }

  if (o.isNotEmpty) {
    b.writeln('## ${t('overview')}');
    for (final k in const ['goal', 'flow', 'outcome']) {
      if (_s(o[k]).isNotEmpty) {
        b.writeln('**${t('overview_$k')}:** ${_s(o[k])}  ');
      }
    }
    b.writeln();
  }
  if (_s(a['summary']).isNotEmpty) {
    b
      ..writeln('## ${t('summary')}')
      ..writeln(_s(a['summary']))
      ..writeln();
    if (_list(a['summary_unseen']).isNotEmpty) {
      b
        ..writeln(
          '⚠ ${t('unseen_numbers')}: ${_list(a['summary_unseen']).join(', ')}',
        )
        ..writeln();
    }
  }
  // A point with the time it was said, and a warning when its quote or a
  // number in it could not be found in the transcript.
  String flags(Object? x) => x is! Map
      ? ''
      : [
          if (x['verified'] == false) ' ⚠ ${t('unverified')}',
          if (_list(x['unseen']).isNotEmpty)
            ' ⚠ ${t('unseen_numbers')}: ${_list(x['unseen']).join(', ')}',
        ].join();
  String point(Object? x) {
    final time = x is Map ? _s(x['time']) : '';
    return '${time.isEmpty ? '' : '[$time] '}${pointText(x)}${flags(x)}';
  }

  section(t('overview_conclusions'), _list(o['conclusions']).map(point));
  section(t('key_facts'), _list(o['key_facts']).map(_s));
  for (final e in _list(a['topics'])) {
    if (e is! Map) continue;
    final at = _s(e['start']);
    b.writeln('## ${at.isEmpty ? '' : '[$at] '}${_s(e['title'])}');
    for (final x in _list(e['points'])) {
      if (_s(x).isNotEmpty) b.writeln('- ${_s(x)}');
    }
    b.writeln();
  }
  section(t('key_points'), _list(a['key_points']).map(point));
  final ci = a['customer_intent'];
  if (ci is Map && _s(ci['primary']).isNotEmpty) {
    b.writeln('## ${t('customer_intent')}');
    for (final line in intentLines(ci)) {
      b.writeln('$line  ');
    }
    b.writeln();
    section(t('intent_evidence'), _list(ci['evidence']).map(point));
  } else if (ci is String && ci.trim().isNotEmpty) {
    b
      ..writeln('## ${t('customer_intent')}')
      ..writeln(ci.trim())
      ..writeln();
  }
  section(
    t('customer_questions'),
    _list(a['customer_questions']).map((e) {
      if (e is! Map) return _s(e);
      final time = _s(e['time']);
      final who = _s(e['asked_by']);
      final answered = e['answered'] != false && _s(e['answer']).isNotEmpty;
      return '${time.isEmpty ? '' : '[$time] '}'
          '${who.isEmpty ? '' : '$who: '}**${_s(e['question'])}** → '
          '${answered ? _s(e['answer']) : t('not_answered')}';
    }),
  );
  section(t('highlights'), _list(a['highlights']).map(point));
  section(t('risks'), _list(a['risks']).map(point));
  section(
    t('decisions'),
    _list(a['decisions']).map((x) {
      final st = x is Map ? '${x['status'] ?? ''}' : '';
      if (st != 'changed' && st != 'tentative') return point(x);
      final note = _s((x as Map)['note']);
      return '${point(x)} — ${t('decision_$st')}${note.isEmpty ? '' : ': $note'}';
    }),
  );
  section(
    t('follow_up'),
    followUpShown(a).map(
      (e) =>
          '**${t('follow_${_s(e['status'])}')}** · ${_s(e['text'])}'
          '${_s(e['note']).isEmpty ? '' : ' — ${_s(e['note'])}'}',
    ),
  );
  section(
    t('action_items'),
    _list(a['action_items']).map((e) {
      final x = e as Map;
      final owner = _s(x['owner']), due = _s(x['due']);
      final time = _s(x['time']);
      return '${time.isEmpty ? '' : '[$time] '}${_s(x['task'])}'
          '${owner.isNotEmpty ? ' — ${t('owner')}: $owner' : ''}'
          '${due.isNotEmpty ? ' — ${t('due')}: $due' : ''}${flags(x)}';
    }),
  );

  if (logic.isNotEmpty) {
    b
      ..writeln('## ${t('logic_score')}: ${_s(logic['score'])}/10')
      ..writeln(_s(logic['overall']))
      ..writeln();
    // Quote and a warning when the app could not find it in the transcript.
    String cite(Map x) =>
        [if (_s(x['quote']).isNotEmpty) ' “${_s(x['quote'])}”'].join() +
        flags(x);
    section(
      t('arguments'),
      _list(logic['arguments']).map((e) {
        final x = e as Map;
        return '[${_s(x['time'])}] ${_s(x['speaker'])}: ${_s(x['claim'])} '
            '(${t('verdict_${_s(x['verdict'])}')})${cite(x)} — ${t('evidence')}: ${_s(x['evidence'])}. ${_s(x['comment'])}';
      }),
    );
    section(
      t('contradictions'),
      _list(logic['contradictions']).map(
        (e) => '[${_s((e as Map)['time'])}] ${_s(e['description'])}${cite(e)}',
      ),
    );
    section(
      t('fallacies'),
      _list(logic['fallacies']).map((e) {
        final x = e as Map;
        return '[${_s(x['time'])}] ${_s(x['type'])} — ${_s(x['speaker'])}:${cite(x)} — ${_s(x['explanation'])}';
      }),
    );
    section(t('gaps'), _list(logic['gaps']).map(_s));
    section(t('open_questions'), _list(logic['open_questions']).map(_s));
  }

  section(t('recommendations'), _list(a['recommendations']).map(_s));
  section(
    t('tab_timeline'),
    _list(a['timeline']).map((e) {
      final x = e as Map;
      return '${_s(x['start'])}–${_s(x['end'])} **${_s(x['topic'])}**: ${_s(x['summary'])}';
    }),
  );

  if (m.segments.isNotEmpty) {
    b.writeln('## ${t('tab_transcript')}');
    for (final s in m.segments) {
      b.writeln(
        '[${fmtTime(s.start)}] **${m.speakerName(s.speaker)}**: ${s.text}',
      );
      if (s.translation case final tr?) {
        b.writeln('_${tr.replaceAll('\n', ' ')}_');
      }
      b.writeln();
    }
  }
  b
    ..writeln('---')
    ..writeln('_${t('ai_notice')}_')
    ..writeln()
    ..writeln('_${Brand.name} · ${Brand.watermark}_  ')
    ..writeln('_${Brand.credit}_');
  return b.toString();
}
