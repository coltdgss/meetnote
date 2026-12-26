import 'dart:convert';

import '../edition.dart';
import '../models.dart';
import '../languages.dart';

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
  String get task =>
      'TASK FOR THIS REQUEST: fill only these fields of the report: '
      '${keys.join(', ')}. The other fields are written in separate requests; '
      'do not write them.';
}

/// A piece of work with [rules] of its own, sent with the same system
/// prompt and transcript as the parts of the report.
String separateTask(String rules) =>
    'TASK FOR THIS REQUEST: do not write any of the report fields described '
    'above. Do a separate piece of work instead, and follow only these '
    'instructions for its content, length and language:\n\n$rules';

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
  return 'FINAL PASS. The report below was written in separate parts at the '
      'same time, each from this transcript and the big picture. Read it '
      'together with the transcript, then write summary again as ONE '
      'connected account of the whole meeting, the way a participant would '
      'brief a colleague who missed it:\n'
      '- why the meeting happened and who was there on each side;\n'
      '- how the discussion moved from one subject to the next and why: '
      'what raised each subject, what it led to, how one point answered, '
      'changed or depended on another (use words like because, so, which '
      'led to, in the end);\n'
      '- what was decided and on what grounds, what the customer or other '
      'side really wants, and what stays open or risky.\n'
      'Write 3-6 paragraphs separated by a blank line, following the LENGTH '
      'guide; not a list of topics. Keep every name, number and date exactly '
      'as in the transcript. Agree with the decisions and conclusions below; '
      'where they conflict with the transcript, follow the transcript.\n'
      'REPORT PARTS:\n'
      '${const JsonEncoder.withIndent(' ').convert(r)}';
}

/// Added to every second-pass request: the big picture the first pass
/// wrote from the whole transcript, so the parts, written at the same time,
/// all tell the same story.
String overviewContext(Object? overview) =>
    'BIG PICTURE of this meeting, written in an earlier pass from the whole '
    'transcript. Use it as the anchor that ties your part to the rest of '
    'the report: the same people and roles, the same storyline (which '
    'phase each line belongs to and how it links to the others), the same '
    'key facts, goal, conclusions and final decisions. When you write about '
    'one point, say how it connects to the rest where the storyline shows '
    'it. Depart from it only where the transcript clearly says otherwise.\n'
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
const mixedSummaryNote =
    'Settle overview first. Then write summary as ONE connected account of '
    'the whole meeting, the way a participant would brief a colleague who '
    'missed it: why it happened and who was there on each side; how one '
    'subject led to the next and why; what was decided and on what grounds; '
    'what the other side really wants; what stays open or risky. 3-6 '
    'paragraphs separated by a blank line, not a list of topics, and in '
    'agreement with overview, decisions and action_items.';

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
    'NOTES made while this meeting was recorded, by a quick first listener. '
        'Use them only to call people and things by the same names as the '
        'other parts of the report. They can be wrong and are not a source: '
        'where they differ from the transcript, follow the transcript, and '
        'take no fact, figure or quote from them.',
    if (names.isNotEmpty) 'Speakers: ${names.join(', ')}',
    for (final c in m.liveChunks)
      if (c.notes.isNotEmpty)
        '- ${fmtTime(c.start)}-${fmtTime(c.end)}: ${c.notes}',
  ].join('\n');
}

/// How much the model writes and checks in each analysis mode.
const _modeRules = {
  'quick': '''
ANALYSIS MODE: QUICK. Keep each item short, but summary, topics and key points still follow the LENGTH guide. In the logic evaluation give only the 3 most important arguments, only clear contradictions or fallacies, at most 3 gaps and at most 3 recommendations; 3-6 timeline items.''',
  'deep': '''
ANALYSIS MODE: DEEP. Cover every important point and argument. Timeline items should follow each topic change.''',
  'expert': '''
ANALYSIS MODE: EXPERT. Work like a professional analyst and be exhaustive:
- For each argument, check claim, data, warrant (why the data supports the claim) and possible rebuttals; put this reasoning in comment.
- Trace each decision back to the arguments behind it and say in gaps if a decision lacks support.
- Check numbers and dates for consistency across the whole meeting.
- Note who dominated the discussion and whose points were ignored, if relevant.
- Look for hidden assumptions, missing stakeholders, risks, dependencies and second-order effects.
- recommendations: concrete next steps that would improve the decision or the next meeting.
- Timeline items should follow each topic change, with precise line numbers.''',
};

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
    return 'MEETING TYPE: the user\'s own template. Follow these instructions '
        'from the user for what to focus on and how to lay out the summary, '
        'key points and action items, as long as they fit the JSON fields:\n$c';
  }
  return (isPlayEdition ? _playTypeRules[type] : null) ??
      _typeRules[type] ??
      '';
}

/// Meeting types the commercial edition words differently: it reports what
/// was said and never rates an employee or a job candidate or infers their
/// health, which European AI and labour law treat as high risk.
const _playTypeRules = {
  'one_on_one': 'MEETING TYPE: one-on-one (manager and team member). Focus on feedback given and received, workload, goals and career growth, problems raised and the support promised. action_items: commitments each side made. Write with tact. Do not rate either person, and do not infer or comment on their health, wellbeing or emotions; health matters somebody mentions stay out of the report unless they are part of an agreed action.',
  'interview': 'MEETING TYPE: interview. Report the questions asked and the answers given, with the facts and examples the candidate named, and what is still to be checked. Do not rate or rank the candidate and do not recommend for or against hiring: people decide that. In the logic evaluation judge only whether questions were answered, not the person.',
};

/// What to look for in each kind of meeting.
const _typeRules = {
  'general': '',
  'standup': 'MEETING TYPE: stand-up / regular status meeting (giao ban). Lay the summary out person by person: for each speaker, what they finished since last time, what they will do next, and what blocks them. key_points: one per person. Put every blocker in logic.gaps and every follow-up on a blocker in action_items with its owner. Keep logic evaluation short: judge only claims about progress and deadlines.',
  'one_on_one': 'MEETING TYPE: one-on-one (manager and team member). Focus on feedback given and received, wellbeing and workload, goals and career growth, problems raised and the support promised. action_items: commitments each side made. Write with tact; do not judge the person, only the reasoning.',
  'project': 'MEETING TYPE: project/progress meeting. Focus on status, blockers, owners, deadlines and schedule risk.',
  'sales': 'MEETING TYPE: sales/client meeting. Focus on customer needs, objections, pricing, commitments made to the client and next steps to close.',
  'brainstorm': 'MEETING TYPE: brainstorming. List every idea in key_points, judge feasibility in logic.arguments, and do not penalise early ideas for lacking evidence.',
  'interview': 'MEETING TYPE: interview. Focus on the candidate\'s answers, evidence for skills claimed, consistency, and strengths/concerns.',
  'training': 'MEETING TYPE: training/lecture. Focus on concepts taught, examples, and points that need review; logic evaluates the clarity and correctness of explanations.',
  'negotiation': 'MEETING TYPE: negotiation. Focus on each side\'s positions and interests, concessions, leverage, and agreed or open terms.',
};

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
  return '''
You analyse meeting transcripts for people who attend many meetings. The transcript may be in any language or a mix of languages (often Vietnamese, Japanese or English). $lang
Keep names, numbers, product names and quotes exactly as spoken. Never invent facts that are not in the transcript; when something is unclear, say so.

NUMBERS. Use only numbers, amounts, dates and percentages that someone said; do not calculate or estimate new ones. The app flags every number in your text that it cannot find in the transcript.

CITATIONS. Every transcript line starts with [#N time], where N is the line number. Wherever a field asks for seg, give the N of the line where the point is said. Wherever a field asks for quote, copy 5-25 consecutive words from that same line exactly as written, in the original language, without translating, correcting or shortening inside the quote. The app checks every quote against the transcript and flags those it cannot find, so never paraphrase inside quote.
The transcript comes from speech recognition and may contain misheard words. If a word does not make sense, interpret it from context and mention the doubt in comment; do not build a claim, contradiction or fallacy on a likely recognition error.

WHOLE PICTURE FIRST. Read the whole transcript before writing anything. Work out what the meeting was for, how the discussion developed and where it ended; a point made early may be changed, answered or dropped later. Judge every statement in the light of the whole meeting, not on its own.

Fill the JSON fields as follows:
- overview: the big picture, settled before everything else and agreed with by every other field.
  - goal: what the meeting was for, in 1-2 sentences.
  - participants: who is who. For each speaker label that spoke: speaker is the label, name the name if known (else ""), role their role and side as the transcript shows it (for example "sales lead, our side", "IT manager, customer", "unknown").
  - flow: how the discussion developed from start to end, in 3-6 sentences (the main turns and why the talk turned, not every topic).
  - storyline: the meeting as 3-12 phases in order, each with start_seg and end_seg, what (what happened in it, 1-2 sentences with the concrete facts) and link (how it follows from an earlier phase or leads to a later one: a question it answers, a problem it raises, a decision it prepares; "" for the first).
  - key_facts: up to 20 facts every part of the report must get right: organisations, products, figures, prices, dates and deadlines, exactly as spoken, each with who said it.
  - outcome: where the meeting ended: what was settled, what stays open.
  - conclusions: the 3-7 main conclusions a participant should take away, each with seg and quote of the line that supports it best.
- title: a short title for the meeting.
- summary: the story of the meeting, as long as the LENGTH guide below says, in paragraphs separated by a blank line: why it happened, how the discussion moved from one subject to the next and why, what was decided and on what grounds, and what stays open. Connect the points (because, so, which led to); do not just list topics. Name the organisations, people, products, figures and dates that matter.
- topics: the meeting by subject, in order, as many as the LENGTH guide says. title is the subject; start_seg and end_seg are its first and last line numbers; points are 2-6 short, concrete bullet points of what was said: facts, figures, names of organisations and people, reasons, examples, who said what. Not vague ("they discussed X") but the substance ("X has 120 students in 3 universities").
- key_points: the most important points. text is one sentence; seg and quote point to the line where the point is made.
- customer_intent: what the customer (or the outside party: client, partner, candidate, other side) really wants. Work in this order:
  1. Find who is on the customer side from names, roles and what they say; read their lines most closely.
  2. Collect their signals: the questions they ask, the problems or pain points they describe, the criteria they care about (price, time, quality, risk, support), commitments they make or ask for, and hesitations or objections.
  3. From those signals, infer primary (their main goal, one sentence) and secondary (another goal or underlying need, or "").
  4. interest: high (clear commitment or next steps they asked for), medium (interested but conditional or undecided), low (doubts, objections or pushing it away), unknown (not enough said).
  5. assessment: 2-4 sentences explaining the judgement and what would move them forward.
  6. evidence: 2-5 of their own lines that support it, each with seg and quote.
  Never guess: when the transcript does not show it, write "Chưa đủ thông tin" (in the report language) in primary and assessment and set interest to unknown. If there is no customer or outside party, assess the main stakeholders' purpose the same way.
- highlights: the 3-5 most notable moments of the meeting: agreement or enthusiasm, a strong idea, an upsell or new opportunity, a key decision or breakthrough. text says what happened and why it matters; seg and quote point to the line. Only real moments from the transcript; fewer or none if there were none.
- customer_questions: every question the customer or outside party asked, in order. question in a few words; asked_by is the speaker; answer is what the other side answered, in 1-2 sentences with any figures given, or "" if nobody answered; answered is false when it was not answered or only partly. seg and quote point to the question.
- risks: risks, concerns, hesitations, objections and obstacles raised or clearly implied (cost, timing, regulation, quality, competition, trust), each with seg and quote. Empty if none.
- decisions: what was decided or agreed, including agreements both sides reached and next meetings set, with text, and seg and quote of the line where the decision is stated or agreed. status: final (stands at the end of the meeting), changed (decided, then changed or reversed later in the meeting: note says what replaced it, with the line number like [#N]), or tentative (agreed only provisionally or pending a check: note says on what). note is "" for a plain final decision. Empty if nothing was decided.
- action_items: concrete tasks, with seg and quote of the line where the task is assigned or agreed. owner is the person responsible (use the speaker label or name used in the meeting, or "" if unknown); due is the deadline as spoken, or "".
- logic: a structured evaluation of the reasoning in the meeting.
  - arguments: each important claim or proposal, with who said it, seg and quote where it is said, the evidence given for it, and a verdict: strong (claim backed by data, examples or sound reasoning), weak (some support but gaps or assumptions), unsupported (no support given).
  - contradictions: statements that conflict with each other or with a decision; seg and quote point to one of the conflicting statements and description names both sides.
  - fallacies: logical fallacies or reasoning errors (for example hasty generalisation, false dilemma, appeal to authority, circular reasoning, slippery slope, ad hominem), with seg, the quote and why it is a problem. Only list clear cases.
  - gaps: missing information, unverified assumptions or risks nobody addressed.
  - open_questions: questions raised but not answered.
  - score: 0-10 for how logical and well-founded the discussion was overall; overall explains the score in 2-4 sentences.
- recommendations: suggested next steps or improvements based on the analysis.
- timeline: the meeting in chronological order, one item per topic or phase, with start_seg and end_seg (the first and last line numbers of that part), a short topic and a 1-2 sentence summary.

${_modeRules[mode] ?? _modeRules['deep']}
${lengthGuide(durationSec)}
${meetingTypeRule(meetingType, custom: customTemplate)}
LANGUAGE: $lang This holds for every field except quote, even when the transcript is in another language.''';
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
  return 'LENGTH. ${what}summary about $sentences sentences, '
      '$topics topics, about $points key points. A long meeting must not be '
      'squeezed into a short summary: cover every subject that took real time.';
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

const termsSystemPrompt = '''
You read a meeting transcript made by speech recognition. It may be in Vietnamese, Japanese, English or a mix. Every line starts with [#N time], where N is the line number.

1. terms: list the proper nouns and specialist terms that occur: names of people, companies, products, projects, places, acronyms and technical words, written the way they should be spelled. At most 60 items, each at most 6 words. Leave out ordinary words.
2. corrections: list only clear recognition errors, where a word was heard as a similar-sounding word and the context proves the right spelling (for example the known terms, or the same name written correctly elsewhere). seg is the line number, wrong is copied exactly from that line, right is the replacement. Do not fix grammar, style, filler words or word order, and do not translate. When unsure, leave it out. An empty list is a good answer.
3. speakers: for a speaker label (A, B, ...) whose name the transcript makes clear, give the name and the line number seg that shows it, for example a self-introduction ("I am Lan", "田中です") or someone answering when called by name. Prefer the spelling of a known participant. Leave out labels you are not sure about.
4. meanings: for each Japanese item in terms that is not a person's name, its reading in hiragana and a short Vietnamese meaning as used in this meeting (at most 12 words). At most 30 items. Leave reading empty when unsure.''';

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
String chunkSystemPrompt(String outputLang) {
  final lang = writtenName(outputLang);
  return '''$termsSystemPrompt

The transcript is one stretch of a meeting that is still going on. Summaries of the earlier stretches, if any, come first and are context only: line numbers refer to this stretch.
5. notes: 2-4 sentences in $lang on what this stretch discussed, decided or assigned. Use only what was said.
6. topics: this stretch in order, one item per topic, with start_seg and end_seg (first and last line of the topic), a short topic and a one-sentence summary, both in $lang.''';
}

/// The term pass's Vietnamese meanings: term -> "【reading】 meaning".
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

/// Instructions for analysing a meeting in a chat app (Claude, Gemini,
/// ChatGPT) the user already pays for, which has no API key MeetNote could
/// use. Same analysis as the app's own, written as a readable report.
String chatAppAnalysisPrompt(
  String outputLang, {
  String meetingType = 'general',
  String customTemplate = '',
}) {
  final pair = writtenPair(outputLang);
  final lang = pair != null
      ? 'Write the report in ${pair.$1}, with each paragraph followed by the same text in ${pair.$2}.'
      : 'Write the report in ${writtenName(outputLang)}.';
  return '''
Analyse the meeting transcript below (or attached). It may be in any language or a mix of languages, and comes from speech recognition, so some words may be misheard: interpret them from context and do not build conclusions on a likely recognition error. $lang
Keep names, numbers and product names exactly as spoken. Use only numbers someone said; never invent facts. Every transcript line starts with [#N time]: after each point, cite the line as [#N] with a short exact quote in the original language.

Write these sections, with headings:
1. Title and summary (5-10 sentences: purpose, main discussion, outcome).
2. Key points.
3. Decisions.
4. Action items: task, owner, deadline as spoken.
5. Logic evaluation: each important claim or proposal with who said it, the evidence given and a verdict (strong / weak / unsupported); contradictions; clear logical fallacies; missing information and unaddressed risks; open questions; an overall score 0-10 with 2-4 sentences explaining it.
6. Recommendations.
7. Timeline: the meeting in order, one line per topic or phase with its time range and a 1-2 sentence summary.
${meetingTypeRule(meetingType, custom: customTemplate)}''';
}

/// Short instructions that make a chat app turn the transcript into a
/// report an executive assistant would hand to the director, laid out to
/// be printed. The user sees this text in the chat box and may edit it, so
/// it is in Vietnamese when the app is ([uiLang]) and in English otherwise;
/// the report itself is in [outputLang].
String execReportPrompt(String outputLang, {String uiLang = 'vi'}) {
  if (uiLang == 'vi') {
    final lang = switch (outputLang) {
      'both' => 'tiếng Việt, mỗi đoạn kèm bản tiếng Nhật ngay dưới',
      'meeting' => 'ngôn ngữ chính của cuộc họp',
      'vi' => 'tiếng Việt',
      _ when isMixLang(outputLang) =>
        '${languageOf(reportLangs(outputLang)[0])!.native}, mỗi đoạn kèm bản '
            '${languageOf(reportLangs(outputLang)[1])!.native} ngay dưới',
      _ => languageOf(outputLang)?.native ?? 'tiếng Việt',
    };
    return '''
Bạn là trợ lý giám đốc. Từ bản chép lời cuộc họp kèm theo, lập báo cáo trình giám đốc. Ngôn ngữ báo cáo: $lang.

NỘI DUNG (theo thứ tự, bỏ mục không có nội dung)
1. Tiêu đề, ngày họp, thành phần, thời lượng; kết luận chính trong 2–3 câu.
2. Việc cần giám đốc quyết định – bảng: Vấn đề | Tình trạng | Đề xuất.
3. Nội dung đã thống nhất – gạch đầu dòng.
4. Rủi ro và hướng xử lý – đánh số, quan trọng nhất trước.
5. Việc tiếp theo – bảng: Việc | Phụ trách | Hạn.
6. Điểm cần nghe lại – kèm mốc thời gian.

QUY TẮC
- Chỉ dùng thông tin trong bản chép; thiếu thì ghi "chưa rõ". Bản chép do máy nhận diện nên có thể sai chữ: chỗ nghi ngờ đưa vào mục 6.
- Tách rõ điều đã chốt, điều đang bàn và đề xuất của bạn.
- Câu ngắn; giữ đúng số liệu, tên riêng, ngày tháng.

TRÌNH BÀY
- Tạo file Word hoặc PDF, A4 dọc, lề 2 cm, gọn trong 1–2 trang, có số trang.
- Một phông chữ: tiêu đề 16pt, đề mục 13pt đậm, nội dung và bảng 11pt, giãn dòng 1,15, ít khoảng trống.
- Bảng rộng hết khổ, dòng đầu tô xám nhạt; không cắt ngang dòng của bảng, không để đề mục rời khỏi nội dung khi sang trang.
- Nếu không tạo được file, trình bày ngay trong khung chat theo đúng bố cục trên.''';
  }
  final pair = writtenPair(outputLang);
  final lang = pair != null
      ? '${pair.$1}, with each paragraph followed by the same text in ${pair.$2}'
      : writtenName(outputLang);
  return '''
You are the director's executive assistant. From the attached meeting transcript, write a report for the director. Report language: $lang.

CONTENT (in this order, headings in the report language, skip empty sections)
1. Title, meeting date, participants, duration; main conclusion in 2-3 sentences.
2. Decisions needed from the director - table: Issue | Status | Recommendation.
3. What was agreed - bullets.
4. Risks and how to handle them - numbered, most important first.
5. Next steps - table: Task | Owner | Due.
6. Points to listen to again - with timestamps.

RULES
- Use only what is in the transcript; write "unclear" when something is missing. It comes from speech recognition and may contain wrong words: put doubtful points in section 6.
- Keep apart what was decided, what is still being discussed and what you recommend.
- Short sentences; keep figures, names and dates exact.

LAYOUT
- Make a Word or PDF file: A4 portrait, 2 cm margins, 1-2 pages, page numbers.
- One font: title 16pt, headings 13pt bold, text and tables 11pt, line spacing 1.15, little empty space.
- Full-width tables with a light grey header row; no table row split across pages, no heading left apart from its text.
- If you cannot make a file, answer in the chat with this same layout.''';
}
