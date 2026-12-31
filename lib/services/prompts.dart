import 'dart:convert';

import '../edition.dart';
import '../models.dart';
import '../languages.dart';
import 'prompt_book.dart';

/// JSON schema of the meeting analysis. Every object lists all of its keys as
/// required and forbids extra keys, which Claude structured outputs needs.
Map<String, dynamic> _obj(Map<String, dynamic> props) => {
  'type': 'object',
  'properties': props,
  'required': props.keys.toList(),
  'additionalProperties': false,
};
const _str = {'type': 'string'};
const _int = {'type': 'integer'};
Map<String, dynamic> _arr(Map<String, dynamic> items) => {
  'type': 'array',
  'items': items,
};

/// A report point with the transcript line it comes from.
final Map<String, dynamic> _point = _obj({
  'text': _str,
  'seg': _int,
  'quote': _str,
});

/// A decision, and whether it still stands at the end of the meeting.
final Map<String, dynamic> _decision = _obj({
  'text': _str,
  'seg': _int,
  'quote': _str,
  'status': {
    'type': 'string',
    'enum': ['final', 'changed', 'tentative'],
  },
  'note': _str,
});

/// The big picture of the whole meeting, written first: every other part
/// of the report is written to agree with it.
final Map<String, dynamic> overviewSchema = _obj({
  'goal': _str,
  'participants': _arr(_obj({'speaker': _str, 'name': _str, 'role': _str})),
  'flow': _str,
  'storyline': _arr(
    _obj({'start_seg': _int, 'end_seg': _int, 'what': _str, 'link': _str}),
  ),
  'key_facts': _arr(_str),
  'outcome': _str,
  'conclusions': _arr(_point),
});

final Map<String, dynamic> analysisSchema = _obj({
  // First, so a model writing the report in one answer settles the big
  // picture before the details.
  'overview': overviewSchema,
  'title': _str,
  'summary': _str,
  'topics': _arr(
    _obj({
      'title': _str,
      'start_seg': _int,
      'end_seg': _int,
      'points': _arr(_str),
    }),
  ),
  'key_points': _arr(_point),
  'customer_intent': _obj({
    'primary': _str,
    'secondary': _str,
    'interest': {
      'type': 'string',
      'enum': ['high', 'medium', 'low', 'unknown'],
    },
    'assessment': _str,
    'evidence': _arr(_point),
  }),
  'highlights': _arr(_point),
  'customer_questions': _arr(
    _obj({
      'question': _str,
      'asked_by': _str,
      'answer': _str,
      'answered': {'type': 'boolean'},
      'seg': _int,
      'quote': _str,
    }),
  ),
  'risks': _arr(_point),
  'decisions': _arr(_decision),
  'action_items': _arr(
    _obj({
      'task': _str,
      'owner': _str,
      'due': _str,
      'seg': _int,
      'quote': _str,
    }),
  ),
  'logic': _obj({
    'score': {'type': 'integer'},
    'overall': _str,
    'arguments': _arr(
      _obj({
        'seg': _int,
        'speaker': _str,
        'claim': _str,
        'quote': _str,
        'evidence': _str,
        'verdict': {
          'type': 'string',
          'enum': ['strong', 'weak', 'unsupported'],
        },
        'comment': _str,
      }),
    ),
    'contradictions': _arr(
      _obj({'seg': _int, 'quote': _str, 'description': _str}),
    ),
    'fallacies': _arr(
      _obj({
        'seg': _int,
        'speaker': _str,
        'type': _str,
        'quote': _str,
        'explanation': _str,
      }),
    ),
    'gaps': _arr(_str),
    'open_questions': _arr(_str),
  }),
  'recommendations': _arr(_str),
  'timeline': _arr(
    _obj({'start_seg': _int, 'end_seg': _int, 'topic': _str, 'summary': _str}),
  ),
});

/// One part of a fast report: the analysis split into requests that run at
/// the same time, so the summary can show while the logic is still written.
class ReportPart {
  const ReportPart(this.id, this.keys, this.hintShape, {required this.fast});

  /// summary, logic or timeline; also the progress step and timing key.
  final String id;

  /// Top-level keys of [analysisSchema] this part fills.
  final List<String> keys;

  /// The shape of this part in words, for providers without schemas.
  final String hintShape;

  /// Whether the faster model writes this part.
  final bool fast;

  Map<String, dynamic> get schema =>
      _obj({for (final k in keys) k: (analysisSchema['properties'] as Map)[k]});

  String get hint =>
      'Reply with one JSON object only, with exactly these keys:\n$hintShape';

  /// Follows the transcript in the request, so all parts share the same
  /// system prompt and transcript (one cacheable prefix).
  String get task => prompt('part_task', [keys.join(', ')]);
}

/// A piece of work with [rules] of its own, sent with the same system
/// prompt and transcript as the parts of the report.
String separateTask(String rules) => '${prompt('separate_task')}\n\n$rules';

/// The big picture, written in a first pass over the whole transcript
/// before the other parts (see [overviewContext]).
const overviewPart = ReportPart(
  'overview',
  ['overview'],
  '''{"overview":{"goal":"","participants":[{"speaker":"","name":"","role":""}],"flow":"",
   "storyline":[{"start_seg":0,"end_seg":0,"what":"","link":""}],"key_facts":[""],"outcome":"",
   "conclusions":[{"text":"","seg":0,"quote":""}]}}''',
  fast: false,
);

/// The last pass: reads the transcript and every part written at the same
/// time, and rewrites the summary as one connected account of the meeting
/// (see [synthesisContext]).
const synthesisPart = ReportPart(
  'synthesis',
  ['summary'],
  '''{"summary":""}''',
  fast: false,
);

/// Added to the [synthesisPart] request: the report the parts wrote.
String synthesisContext(Map<String, dynamic> report) {
  final r = Map<String, dynamic>.of(report)
    ..remove('summary')
    ..remove('logic')
    ..remove('timeline');
  return '${prompt('synthesis')}\n'
      '${const JsonEncoder.withIndent(' ').convert(r)}';
}

/// Added to every second-pass request: the big picture the first pass
/// wrote from the whole transcript, so the parts, written at the same time,
/// all tell the same story.
String overviewContext(Object? overview) =>
    '${prompt('big_picture')}\n'
    '${const JsonEncoder.withIndent(' ').convert(overview)}';

/// The parts of a fast report. The summary, the customer details and the
/// logic evaluation keep the main model; only the timeline uses the fast
/// one.
const reportParts = [
  ReportPart(
    'summary',
    ['title', 'summary', 'topics', 'key_points', 'decisions', 'action_items'],
    '''{"title":"","summary":"",
 "topics":[{"title":"","start_seg":0,"end_seg":0,"points":[""]}],
 "key_points":[{"text":"","seg":0,"quote":""}],
 "decisions":[{"text":"","seg":0,"quote":"","status":"final|changed|tentative","note":""}],
 "action_items":[{"task":"","owner":"","due":"","seg":0,"quote":""}]}''',
    // What people read first: the main model, not the cheaper one.
    fast: false,
  ),
  ReportPart(
    'details',
    ['customer_intent', 'highlights', 'customer_questions', 'risks'],
    '''{"customer_intent":{"primary":"","secondary":"","interest":"high|medium|low|unknown","assessment":"","evidence":[{"text":"","seg":0,"quote":""}]},
 "highlights":[{"text":"","seg":0,"quote":""}],
 "customer_questions":[{"question":"","asked_by":"","answer":"","answered":true,"seg":0,"quote":""}],
 "risks":[{"text":"","seg":0,"quote":""}]}''',
    fast: false,
  ),
  ReportPart(
    'logic',
    ['logic', 'recommendations'],
    '''{"logic":{"score":0,"overall":"",
   "arguments":[{"seg":0,"speaker":"","claim":"","quote":"","evidence":"","verdict":"strong|weak|unsupported","comment":""}],
   "contradictions":[{"seg":0,"quote":"","description":""}],
   "fallacies":[{"seg":0,"speaker":"","type":"","quote":"","explanation":""}],
   "gaps":[""],"open_questions":[""]},
 "recommendations":[""]}''',
    fast: false,
  ),
  ReportPart(
    'timeline',
    ['timeline'],
    '''{"timeline":[{"start_seg":0,"end_seg":0,"topic":"","summary":""}]}''',
    fast: true,
  ),
];

/// The parts of a report two models share (commercial edition, when the
/// server has `report_mix` on). The main model writes this one, in one
/// request, next to the director's report; there is no pass that writes the
/// summary a second time.
final mixedSummary = ReportPart(
  'summary',
  [...overviewPart.keys, ...reportParts.first.keys],
  '${overviewPart.hintShape}\ntogether with\n${reportParts.first.hintShape}\n'
      'as one object',
  fast: false,
);

/// Follows the [mixedSummary] request.
String get mixedSummaryNote => prompt('mixed_summary');

/// The lighter parts: the fast model writes them, all at the same time.
final mixedParts = [
  for (final p in reportParts.skip(1))
    ReportPart(p.id, p.keys, p.hintShape, fast: true),
];

/// Added to the parts two models write at the same time: names, topics and
/// notes from while the meeting was recorded, so they start from the same
/// picture. Null when nothing was noted.
String? notesContext(Meeting m) {
  if (m.liveChunks.isEmpty) return null;
  final names = m.speakerGuesses.entries.map((e) => '${e.key} = ${e.value}');
  return [
    prompt('live_notes'),
    if (names.isNotEmpty) 'Speakers: ${names.join(', ')}',
    for (final c in m.liveChunks)
      if (c.notes.isNotEmpty)
        '- ${fmtTime(c.start)}-${fmtTime(c.end)}: ${c.notes}',
  ].join('\n');
}

/// Ways to analyse: how much the model writes and checks.
const _modes = {'quick', 'deep', 'expert'};

/// Kinds of meeting, in the order the app offers them. Each is a summary
/// template: it tunes what the analysis looks for and how it lays out the
/// summary. 'custom' follows instructions the user wrote in Settings.
const meetingTypes = [
  'general',
  'standup',
  'project',
  'one_on_one',
  'sales',
  'interview',
  'brainstorm',
  'training',
  'negotiation',
  'custom',
];

/// The template instructions for [type]; [custom] is the user's own
/// template, used for 'custom' (nothing when it is empty).
String meetingTypeRule(String type, {String custom = ''}) {
  if (type == 'custom') {
    final c = custom.trim();
    if (c.isEmpty) return '';
    return prompt('type_custom', [c]);
  }
  if (type == 'general' || !meetingTypes.contains(type)) return '';
  return prompt(
    isPlayEdition && _wordedForPlay.contains(type)
        ? 'type_play_$type'
        : 'type_$type',
  );
}

/// Meeting types the commercial edition words differently: it reports what
/// was said and never rates an employee or a job candidate or infers their
/// health, which European AI and labour law treat as high risk.
const _wordedForPlay = {'one_on_one', 'interview'};

String analysisSystemPrompt(
  String outputLang, {
  String mode = 'deep',
  String meetingType = 'general',
  String customTemplate = '',
  int durationSec = 0,
}) {
  final pair = writtenPair(outputLang);
  final lang = pair != null
      ? 'Write every text value in ${pair.$1}, then a line break, then the same text in ${pair.$2}.'
      : 'Write every text value in ${writtenName(outputLang)}.';
  return [
    prompt('analysis', [lang]),
    '',
    prompt('mode_${_modes.contains(mode) ? mode : 'deep'}'),
    lengthGuide(durationSec),
    meetingTypeRule(meetingType, custom: customTemplate),
    prompt('analysis_language', [lang]),
  ].join('\n');
}

/// How long the summary should be for a meeting of [durationSec]: longer
/// meetings get more sentences, topics and key points.
String lengthGuide(int durationSec) {
  final min = (durationSec / 60).round();
  int between(num v, int lo, int hi) => v.round().clamp(lo, hi);
  final sentences = between(min / 5, 5, 15);
  final topics = between(min / 8, 3, 10);
  final points = between(min / 6, 5, 15);
  final what = min > 0 ? 'This meeting lasted about $min minutes, so: ' : '';
  return prompt('length', [what, '$sentences', '$topics', '$points']);
}

/// Claude effort level and output budget for each mode.
({String effort, int maxTokens}) modeBudget(String mode) => switch (mode) {
  'quick' => (effort: 'low', maxTokens: 8000),
  'expert' => (effort: 'high', maxTokens: 32000),
  _ => (effort: 'medium', maxTokens: 16000),
};

/// Which speakers were at the microphone and which in the call, when both
/// were recorded apart ('' when not known).
String sideNote(Meeting m) {
  String of(String side) => [
    for (final e in m.speakerSide.entries)
      if (e.value == side) m.speakerName(e.key),
  ].join(', ');
  final me = of('me');
  final room = of('room');
  final remote = of('remote');
  if (me.isEmpty && room.isEmpty && remote.isEmpty) return '';
  return [
    'Sound channels (measured, reliable):',
    if (me.isNotEmpty) '$me = the user who recorded, at the microphone;',
    if (room.isNotEmpty) '$room = in the room with the user (microphone);',
    if (remote.isNotEmpty) '$remote = remote participants (call audio).',
  ].join(' ');
}

String transcriptForPrompt(
  Meeting m, {
  String glossary = '',
  String dictNotes = '',

  /// Background of the series, see ProjectMemory.promptNote.
  String earlier = '',

  /// Roles of the people, see peopleNote.
  String people = '',
}) {
  final b = StringBuffer();
  if (glossary.trim().isNotEmpty) {
    b.writeln(
      'Context and glossary provided by the user:\n${glossary.trim()}\n',
    );
  }
  if (dictNotes.trim().isNotEmpty) b.writeln(dictNotes);
  if (m.terms.isNotEmpty) {
    b.writeln('Names and terms found in this meeting: ${m.terms.join(', ')}\n');
  }
  if (earlier.isNotEmpty) b.writeln(earlier);
  if (people.isNotEmpty) b.writeln(people);
  final prep = m.prep?.promptNote() ?? '';
  if (prep.isNotEmpty) b.writeln(prep);
  b.writeln(
    'Meeting recorded ${m.createdAt.toIso8601String()}, '
    'duration ${fmtTime(m.durationSec)}.',
  );
  // Languages chosen for the meeting, so the analysis reads a mix right
  // (a term heard in one language explained in another is not a mistake).
  final spoken = {
    ...spokenParts(m.meetingLang),
    for (final x in m.langSwitches) ...spokenParts(x.lang),
  };
  if (spoken.length > 1) {
    b.writeln(
      'Spoken languages: ${spokenList(mixParts(mixCode(spoken)))}, '
      'mixed, sometimes inside one sentence.',
    );
  }
  final names = m.speakerNames.entries
      .where((e) => e.value.trim().isNotEmpty)
      .map((e) => '${e.key} = ${e.value}')
      .join(', ');
  if (names.isNotEmpty) b.writeln('Speakers: $names');
  final sides = sideNote(m);
  if (sides.isNotEmpty) b.writeln(sides);
  if (m.attendees.isNotEmpty && (m.prep?.peopleCount ?? 0) == 0) {
    b.writeln(
      '${m.calendarEvent?.isNotEmpty == true ? 'Invited (from the calendar event "${m.calendarEvent}")' : 'Expected'}: '
      '${m.attendees.map((a) => a.label).join(', ')}. '
      'Not everyone invited may have spoken.',
    );
  }
  b.writeln('\nTranscript:');
  for (var i = 0; i < m.segments.length; i++) {
    final s = m.segments[i];
    b.writeln(
      '[#${i + 1} ${fmtTime(s.start)}] ${m.speakerName(s.speaker)}: ${s.text}',
    );
  }
  return b.toString();
}

/// Schema of the term pass: names and terms in the meeting, and words the
/// speech recognition most likely misheard.
final Map<String, dynamic> termsSchema = _obj({
  'terms': _arr(_str),
  'corrections': _arr(_obj({'seg': _int, 'wrong': _str, 'right': _str})),
  'speakers': _arr(_obj({'label': _str, 'name': _str, 'seg': _int})),
  'meanings': _arr(_obj({'term': _str, 'reading': _str, 'vi': _str})),
});

const termsSchemaHint = '''
Reply with one JSON object only:
{"terms":[""],"corrections":[{"seg":0,"wrong":"","right":""}],"speakers":[{"label":"","name":"","seg":0}],"meanings":[{"term":"","reading":"","vi":""}]}''';

/// [meaningLang]: the language the app is shown in, for the meanings. Their
/// JSON key stays `vi`, from when they were always Vietnamese.
String termsSystemPrompt(String meaningLang) =>
    prompt('terms', [writtenName(meaningLang)]);

/// Schema of the notes made while a meeting is recorded: the term pass for
/// one stretch, plus short notes and topics for the draft summary.
final Map<String, dynamic> chunkSchema = _obj({
  ...(termsSchema['properties'] as Map<String, dynamic>),
  'notes': _str,
  'topics': _arr(
    _obj({'start_seg': _int, 'end_seg': _int, 'topic': _str, 'summary': _str}),
  ),
});

const chunkSchemaHint = '''
Reply with one JSON object only:
{"terms":[""],"corrections":[{"seg":0,"wrong":"","right":""}],"speakers":[{"label":"","name":"","seg":0}],"meanings":[{"term":"","reading":"","vi":""}],"notes":"","topics":[{"start_seg":0,"end_seg":0,"topic":"","summary":""}]}''';

/// The term pass instructions, plus notes and topics, for one stretch of a
/// meeting that is still being recorded.
String chunkSystemPrompt(String outputLang, {String meaningLang = 'vi'}) {
  final lang = writtenName(outputLang);
  return '${termsSystemPrompt(meaningLang)}\n\n${prompt('chunk_notes', [lang])}';
}

/// The term pass's meanings: term -> "【reading】 meaning".
Map<String, String> parseMeanings(Object? raw) => {
  for (final m in (raw is List ? raw : const []))
    if (m is Map &&
        '${m['term'] ?? ''}'.trim().isNotEmpty &&
        '${m['vi'] ?? ''}'.trim().isNotEmpty)
      '${m['term']}'.trim(): [
        if ('${m['reading'] ?? ''}'.trim().isNotEmpty)
          '【${'${m['reading']}'.trim()}】',
        '${m['vi']}'.trim(),
      ].join(' '),
};

/// Words to boost in speech recognition: the user's glossary plus terms the
/// app learned from earlier meetings. Long explanations are skipped.
List<String> sttKeyterms(
  String glossary,
  List<String> learned, {
  int max = 100,
}) {
  final out = <String>[];
  final seen = <String>{};
  void add(String raw) {
    final v = raw.trim();
    if (v.length < 2 || v.length > 50) return;
    if (v.split(RegExp(r'\s+')).length > 6) return;
    if (seen.add(v.toLowerCase())) out.add(v);
  }

  for (final line in glossary.split(RegExp(r'[\n,;、，；]'))) {
    // "PLX = sản phẩm mới" or "PLX: ..." -> the term is on the left.
    add(line.split(RegExp(r'[=:：]')).first);
  }
  learned.forEach(add);
  return out.take(max).toList();
}

/// Chat apps that run on the user's own subscription, with the page where
/// a new chat starts (used on computers; phones share to the apps).
const chatWebApps = [
  ('ChatGPT', 'https://chatgpt.com/'),
  ('Claude', 'https://claude.ai/new'),
  ('Gemini', 'https://gemini.google.com/app'),
];
