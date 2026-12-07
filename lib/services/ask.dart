import '../models.dart';
import 'llm.dart';
import 'retrieve.dart';

/// Questions across many meetings ("What did project X decide about Y?").
/// The model gets each meeting's report (summary, decisions, action items,
/// key points), not the transcripts, so a question over dozens of meetings
/// stays fast and cheap. Every source it names is checked against the
/// meetings that were sent.

/// At most this many meetings, newest first, go into one question.
const askMaxMeetings = 40;

/// The answer's shape (all keys required, as Claude structured outputs needs).
final Map<String, dynamic> askSchema = {
  'type': 'object',
  'properties': {
    'answer': {'type': 'string'},
    'sources': {
      'type': 'array',
      'items': {
        'type': 'object',
        'properties': {
          'meeting': {'type': 'integer'},
          'point': {'type': 'string'},
        },
        'required': ['meeting', 'point'],
        'additionalProperties': false,
      },
    },
    'open_items': {
      'type': 'array',
      'items': {
        'type': 'object',
        'properties': {
          'meeting': {'type': 'integer'},
          'task': {'type': 'string'},
          'owner': {'type': 'string'},
          'due': {'type': 'string'},
        },
        'required': ['meeting', 'task', 'owner', 'due'],
        'additionalProperties': false,
      },
    },
  },
  'required': ['answer', 'sources', 'open_items'],
  'additionalProperties': false,
};

const askSchemaHint = '''
Reply with one JSON object only:
{"answer":"","sources":[{"meeting":1,"point":""}],"open_items":[{"meeting":1,"task":"","owner":"","due":""}]}''';

String askSystemPrompt(String outputLang) {
  final lang = switch (outputLang) {
    'ja' => 'Answer in Japanese.',
    'en' => 'Answer in English.',
    'both' => 'Answer in Vietnamese, then the same answer in Japanese.',
    _ => 'Answer in Vietnamese.',
  };
  return '''
You answer questions about a series of meetings from their reports. Each report starts with [M<number>], its title and date. After the reports may come transcript excerpts picked for the question, each headed [M<number> lines a-b]: they are what was actually said, so use them for details the reports leave out, and prefer them when they disagree with a report. $lang
Use only what the reports and excerpts say. When they do not answer the question, say so plainly; never guess.
- answer: a direct answer in a few sentences or a short list. When decisions changed over time, give the latest one and say what it replaced, with dates.
- sources: for each fact in the answer, the meeting number it comes from and the point, copied closely from that report.
- open_items: action items from these reports that relate to the question and that no later report shows as done. Empty when none relate.''';
}

/// The reports of [meetings] (newest first) as numbered text for the model.
/// Meetings without a report are left out.
({String text, List<Meeting> used}) askContext(
  List<Meeting> meetings, {
  String question = '',
}) {
  final used = [
    for (final m in meetings)
      if (m.analysis != null) m,
  ].take(askMaxMeetings).toList();
  // Oldest first, so the model reads the series in order.
  final ordered = used.reversed.toList();
  final b = StringBuffer();
  for (final (i, m) in ordered.indexed) {
    final a = m.analysis!;
    String items(String key, String Function(Map) f) => [
      for (final e in (a[key] is List ? a[key] as List : const []))
        if (e is Map) '- ${f(e)}' else if ('$e'.trim().isNotEmpty) '- $e',
    ].join('\n');
    final title = m.title.startsWith('#')
        ? m.title.substring(1).trim()
        : m.title;
    b
      ..writeln(
        '[M${i + 1}] $title — ${m.createdAt.toIso8601String().substring(0, 10)}',
      )
      ..writeln('Summary: ${a['summary'] ?? ''}');
    final decisions = items('decisions', (e) => '${e['text'] ?? ''}');
    if (decisions.isNotEmpty) b.writeln('Decisions:\n$decisions');
    final actions = items(
      'action_items',
      (e) =>
          '${e['task'] ?? ''}'
          '${'${e['owner'] ?? ''}'.isEmpty ? '' : ' (owner: ${e['owner']})'}'
          '${'${e['due'] ?? ''}'.isEmpty ? '' : ' (due: ${e['due']})'}',
    );
    if (actions.isNotEmpty) b.writeln('Action items:\n$actions');
    final points = items('key_points', (e) => '${e['text'] ?? ''}');
    if (points.isNotEmpty) b.writeln('Key points:\n$points');
    b.writeln();
  }
  // The transcript passages that best match the question (found on the
  // phone, no AI call), so the answer can rest on what was said.
  final passages = question.trim().isEmpty
      ? const <Passage>[]
      : retrieve(question, ordered);
  if (passages.isNotEmpty) {
    b.writeln('Transcript excerpts:');
    for (final p in passages) {
      b
        ..writeln(
          '[M${ordered.indexOf(p.meeting) + 1} lines ${p.first}-${p.last}]',
        )
        ..writeln(p.text);
    }
  }
  return (text: b.toString(), used: ordered);
}

/// One source or open item of an answer, tied to a real meeting.
class AskRef {
  AskRef(this.meeting, this.text);
  final Meeting meeting;
  final String text;
}

class AskAnswer {
  AskAnswer(this.answer, this.sources, this.openItems);
  final String answer;
  final List<AskRef> sources;
  final List<AskRef> openItems;
}

/// Reads the model's reply. A source naming a meeting that was not sent is
/// dropped, so every link in the answer opens a real meeting.
AskAnswer parseAsk(Map<String, dynamic> r, List<Meeting> used) {
  Meeting? at(Object? n) {
    final i = n is num ? n.toInt() : int.tryParse('$n'.replaceAll('M', ''));
    return i == null || i < 1 || i > used.length ? null : used[i - 1];
  }

  List<AskRef> refs(String key, String Function(Map) text) => [
    for (final e in (r[key] is List ? r[key] as List : const []))
      if (e is Map && at(e['meeting']) != null && text(e).trim().isNotEmpty)
        AskRef(at(e['meeting'])!, text(e).trim()),
  ];

  return AskAnswer(
    '${r['answer'] ?? ''}'.trim(),
    refs('sources', (e) => '${e['point'] ?? ''}'),
    refs('open_items', (e) {
      final owner = '${e['owner'] ?? ''}'.trim();
      final due = '${e['due'] ?? ''}'.trim();
      return [
        '${e['task'] ?? ''}'.trim(),
        if (owner.isNotEmpty) owner,
        if (due.isNotEmpty) due,
      ].join(' · ');
    }),
  );
}

/// Asks [question] about [meetings] (newest first).
Future<AskAnswer> askMeetings(
  Analyzer analyzer,
  String question,
  List<Meeting> meetings, {
  String outputLang = 'vi',
}) async {
  final ctx = askContext(meetings, question: question);
  if (ctx.used.isEmpty) throw StateError('no_reports');
  final r = await analyzer.requestJson(
    system: askSystemPrompt(outputLang),
    user: ctx.text,
    task: 'Question: $question',
    schema: askSchema,
    hint: askSchemaHint,
    mode: 'quick',
  );
  return parseAsk(r, ctx.used);
}
