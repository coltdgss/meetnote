import '../models.dart';

/// JSON schema of the meeting analysis. Every object lists all of its keys as
/// required and forbids extra keys, which Claude structured outputs needs.
Map<String, dynamic> _obj(Map<String, dynamic> props) => {
      'type': 'object',
      'properties': props,
      'required': props.keys.toList(),
      'additionalProperties': false,
    };
const _str = {'type': 'string'};
Map<String, dynamic> _arr(Map<String, dynamic> items) =>
    {'type': 'array', 'items': items};

final Map<String, dynamic> analysisSchema = _obj({
  'title': _str,
  'summary': _str,
  'key_points': _arr(_str),
  'decisions': _arr(_str),
  'action_items': _arr(_obj({'task': _str, 'owner': _str, 'due': _str})),
  'logic': _obj({
    'score': {'type': 'integer'},
    'overall': _str,
    'arguments': _arr(_obj({
      'time': _str,
      'speaker': _str,
      'claim': _str,
      'evidence': _str,
      'verdict': {
        'type': 'string',
        'enum': ['strong', 'weak', 'unsupported']
      },
      'comment': _str,
    })),
    'contradictions': _arr(_obj({'time': _str, 'description': _str})),
    'fallacies': _arr(_obj({
      'time': _str,
      'speaker': _str,
      'type': _str,
      'quote': _str,
      'explanation': _str,
    })),
    'gaps': _arr(_str),
    'open_questions': _arr(_str),
  }),
  'timeline': _arr(_obj({
    'start': _str,
    'end': _str,
    'topic': _str,
    'summary': _str,
  })),
});

String analysisSystemPrompt(String outputLang) {
  final lang = switch (outputLang) {
    'ja' => 'Write every text value in Japanese.',
    'both' =>
      'Write every text value in Vietnamese, then a line break, then the same text in Japanese.',
    _ => 'Write every text value in Vietnamese.',
  };
  return '''
You analyse meeting transcripts for people who attend many meetings. The transcript may be in Vietnamese, Japanese or a mix. $lang
Keep names, numbers, product names and quotes exactly as spoken. Never invent facts that are not in the transcript; when something is unclear, say so.

Fill the JSON fields as follows:
- title: a short title for the meeting.
- summary: 5-10 sentences covering purpose, main discussion and outcome.
- key_points: the most important points, one sentence each.
- decisions: what was decided. Empty if nothing was decided.
- action_items: concrete tasks. owner is the person responsible (use the speaker label or name used in the meeting, or "" if unknown); due is the deadline as spoken, or "".
- logic: a structured evaluation of the reasoning in the meeting.
  - arguments: each important claim or proposal, with who said it, the time it starts (MM:SS or H:MM:SS), the evidence given for it, and a verdict: strong (claim backed by data, examples or sound reasoning), weak (some support but gaps or assumptions), unsupported (no support given).
  - contradictions: statements that conflict with each other or with a decision, with the time.
  - fallacies: logical fallacies or reasoning errors (for example hasty generalisation, false dilemma, appeal to authority, circular reasoning, slippery slope, ad hominem), with a short quote and why it is a problem. Only list clear cases.
  - gaps: missing information, unverified assumptions or risks nobody addressed.
  - open_questions: questions raised but not answered.
  - score: 0-10 for how logical and well-founded the discussion was overall; overall explains the score in 2-4 sentences.
- timeline: the meeting in chronological order, one item per topic or phase, with start and end times (MM:SS or H:MM:SS) taken from the transcript, a short topic and a 1-2 sentence summary.''';
}

String transcriptForPrompt(Meeting m, {String glossary = ''}) {
  final b = StringBuffer();
  if (glossary.trim().isNotEmpty) {
    b.writeln('Context and glossary provided by the user:\n${glossary.trim()}\n');
  }
  b.writeln('Meeting recorded ${m.createdAt.toIso8601String()}, '
      'duration ${fmtTime(m.durationSec)}.');
  final names = m.speakerNames.entries
      .where((e) => e.value.trim().isNotEmpty)
      .map((e) => '${e.key} = ${e.value}')
      .join(', ');
  if (names.isNotEmpty) b.writeln('Speakers: $names');
  b.writeln('\nTranscript:');
  for (final s in m.segments) {
    b.writeln('[${fmtTime(s.start)}] ${m.speakerName(s.speaker)}: ${s.text}');
  }
  return b.toString();
}
