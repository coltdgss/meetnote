/// The report's look back at the previous meetings: which to-dos are done,
/// which are still open and which decisions changed. One request of its own,
/// made only when there is something to look back at.
library;

import '../languages.dart';
import '../models.dart';
import '../search.dart';
import 'project_memory.dart';
import 'verify.dart';

const followStatuses = [
  'done',
  'open',
  'changed',
  'confirmed',
  'not_mentioned',
];

const Map<String, dynamic> followUpSchema = {
  'type': 'object',
  'properties': {
    'follow_up': {
      'type': 'array',
      'items': {
        'type': 'object',
        'properties': {
          'item': {'type': 'integer'},
          'status': {'type': 'string', 'enum': followStatuses},
          'note': {'type': 'string'},
          'seg': {'type': 'integer'},
          'quote': {'type': 'string'},
        },
        'required': ['item', 'status', 'note', 'seg', 'quote'],
        'additionalProperties': false,
      },
    },
  },
  'required': ['follow_up'],
  'additionalProperties': false,
};

const followUpHint = '''
Reply with one JSON object only:
{"follow_up":[{"item":1,"status":"done|open|changed|confirmed|not_mentioned","note":"","seg":0,"quote":""}]}''';

String followUpSystem(String outputLang) {
  final pair = writtenPair(outputLang);
  final lang = pair != null
      ? 'Write note in ${pair.$1}, then a line break, then the same in ${pair.$2}.'
      : 'Write note in ${writtenName(outputLang)}.';
  return '''
You compare a meeting transcript with the to-dos and decisions of earlier meetings of the same series. Every transcript line starts with [#N time], where N is the line number. $lang
Give one entry for every numbered item, with its number in item.
- TO-DO: done only when someone clearly says it is finished; open when it is talked about but not finished; not_mentioned when it does not come up.
- DECISION: changed when this meeting replaces, reverses or drops it; confirmed when it is repeated or relied on; not_mentioned when it does not come up.
note: one short sentence with what was said about it ("" for not_mentioned). seg and quote: the line that shows it, with 5-25 consecutive words copied exactly from that line, in the original language (0 and "" for not_mentioned).
Never guess: when unsure, use open or not_mentioned.''';
}

String followUpTask(List<EarlierItem> items) => [
  'ITEMS OF EARLIER MEETINGS:',
  for (final (i, x) in items.indexed)
    '${i + 1}. [${x.kind == 'decision' ? 'DECISION' : 'TO-DO'}] ${x.line}',
].join('\n');

/// The answer as the report keeps it: one entry per item of [items], in
/// their order. "Done" and "changed" need a line of the transcript that shows
/// it; without one they count as still open or not mentioned. What the user
/// ticked in [before] stays.
List<Map<String, dynamic>> followUpEntries(
  Object? answer,
  List<EarlierItem> items,
  List<Segment> segments, {
  Object? before,
}) {
  final byItem = <int, Map>{
    for (final e in (answer is List ? answer : const []))
      if (e is Map && e['item'] is num) (e['item'] as num).toInt(): e,
  };
  final ticked = {
    for (final e in (before is List ? before : const []))
      if (e is Map && e['by'] == 'user') foldText('${e['text']}'): e,
  };
  return [
    for (final (i, x) in items.indexed)
      () {
        final kept = ticked[foldText(x.text)];
        if (kept != null) return Map<String, dynamic>.from(kept);
        final e = byItem[i + 1] ?? const {};
        var status = '${e['status']}';
        if (!followStatuses.contains(status)) status = 'not_mentioned';
        final quote = '${e['quote'] ?? ''}'.trim();
        final seen =
            quote.isNotEmpty && locateQuote(segments, e['seg'], quote).verified;
        final decision = x.kind == 'decision';
        if (decision
            ? !const ['changed', 'confirmed'].contains(status)
            : !const ['done', 'open'].contains(status)) {
          status = 'not_mentioned';
        }
        if (!seen && status == 'done') status = 'open';
        if (!seen && decision) status = 'not_mentioned';
        return <String, dynamic>{
          'kind': x.kind,
          'text': x.text,
          if (x.owner.isNotEmpty) 'owner': x.owner,
          if (x.due.isNotEmpty) 'due': x.due,
          'status': status,
          'note': status == 'not_mentioned' ? '' : '${e['note'] ?? ''}'.trim(),
          if (seen) 'seg': e['seg'],
          if (seen) 'quote': quote,
        };
      }(),
  ];
}

/// The entries worth showing: every to-do, and the decisions that came up.
/// A decision nobody mentioned simply still stands.
List<Map> followUpShown(Map analysis) => [
  for (final e
      in (analysis['follow_up'] is List
          ? analysis['follow_up'] as List
          : const []))
    if (e is Map && (e['kind'] != 'decision' || e['status'] != 'not_mentioned'))
      e,
];
