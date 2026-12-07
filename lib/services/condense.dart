/// A transcript too long for the analysis model to read in one request is
/// turned into notes, part by part, before the final report. Each part is
/// read with the notes on everything before it, so the notes follow the
/// whole meeting rather than isolated pieces, and every note keeps its line
/// number and an exact quote, so the final report still cites real lines.
library;

import '../models.dart';
import 'llm.dart';

/// Input the analysis model can take, in characters, kept well under each
/// provider's context window (Japanese can be about one character a token).
int contextChars(String provider) => switch (provider) {
  'gemini' => 1200000,
  _ => 260000,
};

/// The most characters of transcript sent to the analysis model at once
/// by the providers in [chain] (the smallest of them, since any one may end
/// up writing the report).
int contextLimit(List<String> chain) => chain.isEmpty
    ? contextChars('claude')
    : chain.map(contextChars).reduce((a, b) => a < b ? a : b);

final Map<String, dynamic> partNotesSchema = {
  'type': 'object',
  'properties': {
    'summary': {'type': 'string'},
    'points': {
      'type': 'array',
      'items': {
        'type': 'object',
        'properties': {
          'text': {'type': 'string'},
          'seg': {'type': 'integer'},
          'quote': {'type': 'string'},
        },
        'required': ['text', 'seg', 'quote'],
        'additionalProperties': false,
      },
    },
    'open_questions': {
      'type': 'array',
      'items': {'type': 'string'},
    },
  },
  'required': ['summary', 'points', 'open_questions'],
  'additionalProperties': false,
};

const partNotesHint = '''
Reply with one JSON object only:
{"summary":"","points":[{"text":"","seg":0,"quote":""}],"open_questions":[""]}''';

const partNotesSystem = '''
You take notes on one part of a long meeting transcript, so that a later analysis can work from the notes instead of the full transcript. The transcript may be in Vietnamese, Japanese, English or a mix; write notes in the transcript's main language.
You are given the notes on the earlier parts first: read this part in their light (a point here may answer, change or reverse something said earlier; say so).
- summary: 4-8 sentences on what happens in this part and how it connects to the earlier parts.
- points: every claim, argument, number, decision (and any change to an earlier decision), task, objection and conclusion in this part, one per item. seg is the line number N from [#N ...]; quote copies 5-25 consecutive words from that line exactly, in the original language.
- open_questions: questions raised in this part and not answered in it.
Never invent anything that is not in the transcript.''';

/// Transcript lines [from]..[to] (0-based, end excluded), numbered as in
/// the whole transcript.
String transcriptLines(Meeting m, int from, int to) {
  final b = StringBuffer();
  for (var i = from; i < to; i++) {
    final s = m.segments[i];
    b.writeln(
      '[#${i + 1} ${fmtTime(s.start)}] ${m.speakerName(s.speaker)}: ${s.text}',
    );
  }
  return b.toString();
}

/// Splits [m]'s lines into parts of at most [maxChars] characters.
List<(int, int)> transcriptParts(Meeting m, int maxChars) {
  final out = <(int, int)>[];
  var from = 0, chars = 0;
  for (var i = 0; i < m.segments.length; i++) {
    final n = m.segments[i].text.length + 30;
    if (chars + n > maxChars && i > from) {
      out.add((from, i));
      from = i;
      chars = 0;
    }
    chars += n;
  }
  if (from < m.segments.length) out.add((from, m.segments.length));
  return out;
}

/// Notes on [m]'s whole transcript, part by part, to send in its place.
/// [header] (glossary, terms, speakers) goes first, as with the transcript.
Future<String> condenseTranscript(
  Meeting m,
  Analyzer analyzer, {
  required int limit,
  String header = '',
  void Function(int done, int total)? onPart,
}) async {
  // Parts small enough that a part, the notes so far and the answer fit.
  final parts = transcriptParts(m, limit ~/ 3);
  final notes = StringBuffer();
  for (final (i, (a, b)) in parts.indexed) {
    onPart?.call(i, parts.length);
    final r = await analyzer.requestJson(
      system: partNotesSystem,
      user:
          '${notes.isEmpty ? '' : 'NOTES ON THE EARLIER PARTS:\n$notes\n'}'
          'PART ${i + 1} OF ${parts.length} (lines ${a + 1}-$b):\n'
          '${transcriptLines(m, a, b)}',
      schema: partNotesSchema,
      hint: partNotesHint,
      mode: 'quick',
    );
    notes
      ..writeln(
        '## Part ${i + 1} (lines ${a + 1}-$b, '
        '${fmtTime(m.segments[a].start)}-${fmtTime(m.segments[b - 1].end)})',
      )
      ..writeln('${r['summary'] ?? ''}');
    for (final p in (r['points'] as List?) ?? const []) {
      if (p is! Map) continue;
      notes.writeln('- [#${p['seg']}] ${p['text']} — "${p['quote']}"');
    }
    final open = [
      for (final q in (r['open_questions'] as List?) ?? const [])
        if ('$q'.trim().isNotEmpty) '$q',
    ];
    if (open.isNotEmpty) notes.writeln('Open: ${open.join('; ')}');
    notes.writeln();
  }
  return '$header'
      'Meeting recorded ${m.createdAt.toIso8601String()}, duration '
      '${fmtTime(m.durationSec)}, ${m.segments.length} transcript lines.\n'
      'The transcript is too long to send whole. Below are notes taken part '
      'by part from the WHOLE transcript, in order, each part read with the '
      'notes before it. Every point keeps its line number [#N] and an exact '
      'quote from that line: use them for seg and quote as you would the '
      'transcript lines.\n\n$notes';
}
