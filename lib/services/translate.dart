/// Translating a report or meeting record that is already made into
/// another language, without analysing the meeting again.
///
/// Only the words people read are sent: every text value is pulled out
/// into a numbered list, translated in one request, and put back in the
/// same place. Keys, line numbers, times, scores and choices (status,
/// verdict, priority...) never pass through the model, and quotes stay
/// exactly as they were said, so citations still point at the right line
/// and still match the transcript.
library;

import 'dart:convert';

import '../languages.dart';
import '../models.dart';
import 'llm.dart';

/// Keys whose text is kept as it is: verbatim quotes, people's names,
/// fixed choices and bookkeeping.
const _keep = {
  'quote',
  'speaker',
  'owner',
  'asked_by',
  'name',
  'by',
  'status',
  'interest',
  'verdict',
  'kind',
  'priority',
  'lang',
  'report_lang',
  'made',
  'time',
  'date',
  'shortened',
  'unseen',
  'summary_unseen',
};

/// Parts of an analysis that are not translated with it.
const _notReport = {'memo', 'memo_by_lang', 'translations'};

/// The texts of [v] worth translating, in a fixed walk order.
void _collect(Object? v, List<String> out, {String? key}) {
  if (key != null && _keep.contains(key)) return;
  if (v is String) {
    if (_worth(v)) out.add(v);
  } else if (v is List) {
    for (final x in v) {
      _collect(x, out);
    }
  } else if (v is Map) {
    for (final e in v.entries) {
      _collect(e.value, out, key: '${e.key}');
    }
  }
}

/// Copy of [v] with each text replaced by the next one from [next], in
/// the same walk order as [_collect].
Object? _put(Object? v, String Function(String) next, {String? key}) {
  if (key != null && _keep.contains(key)) return v;
  if (v is String) return _worth(v) ? next(v) : v;
  if (v is List) return [for (final x in v) _put(x, next)];
  if (v is Map) {
    return <String, dynamic>{
      for (final e in v.entries)
        '${e.key}': _put(e.value, next, key: '${e.key}'),
    };
  }
  return v;
}

/// Blank text and text with no letters (numbers, dates, "-") stay.
bool _worth(String s) => RegExp(r'\p{L}', unicode: true).hasMatch(s);

/// Texts sent per request, so a long report is not cut off.
const translateBatch = 120;

const _schema = {
  'type': 'object',
  'properties': {
    'items': {
      'type': 'array',
      'items': {'type': 'string'},
    },
  },
  'required': ['items'],
  'additionalProperties': false,
};

String translateSystemPrompt(String lang) {
  final pair = writtenPair(lang);
  final target = pair != null
      ? '${pair.$1} followed by ${pair.$2} in the same item, as "${pair.$1} / ${pair.$2}"'
      : writtenName(lang);
  return '''
You translate the texts of a meeting report into $target for people who will read it as a business document.
You get a JSON array of texts. Return {"items": [...]} with exactly one translation per text, in the same order, the same count.
- Keep the meaning, names of people and companies, numbers, dates, amounts and units exactly. Do not add, drop or summarise anything.
- Keep Markdown marks, line breaks and "#N" line references as they are.
- A text already in the target language is returned unchanged.''';
}

/// Translates every readable text of [source] into [lang] and returns
/// the translated copy (same shape). Costs one AI request per
/// [translateBatch] texts.
Future<Map<String, dynamic>> translateTexts(
  Analyzer analyzer,
  Map<String, dynamic> source,
  String lang,
) async {
  final done = await translateList(analyzer, textsOf(source).toList(), lang);
  return replaceTexts(source, (s) => done[s] ?? s);
}

/// The different texts of [source] that people read.
Set<String> textsOf(Map<String, dynamic> source) {
  final texts = <String>[];
  _collect(source, texts);
  return texts.toSet();
}

/// Copy of [source] with every text of [textsOf] put through [next].
Map<String, dynamic> replaceTexts(
  Map<String, dynamic> source,
  String Function(String) next,
) => _put(source, next) as Map<String, dynamic>;

/// Each of [unique] in [lang].
Future<Map<String, String>> translateList(
  Analyzer analyzer,
  List<String> unique,
  String lang,
) async {
  final done = <String, String>{};
  for (var i = 0; i < unique.length; i += translateBatch) {
    final part = unique.sublist(
      i,
      (i + translateBatch).clamp(0, unique.length),
    );
    final r = await analyzer.requestJson(
      system: translateSystemPrompt(lang),
      user: const JsonEncoder.withIndent(' ').convert(part),
      schema: _schema,
      hint: 'Reply with one JSON object only: {"items":["..."]}',
      mode: 'quick',
      maxTokens: 16000,
    );
    final items = r['items'] is List ? r['items'] as List : const [];
    if (items.length != part.length) {
      throw const FormatException('translation_mismatch');
    }
    for (final (j, s) in part.indexed) {
      final t = '${items[j]}'.trim();
      done[s] = t.isEmpty ? s : t;
    }
  }
  return done;
}

/// The meeting's report translated into [lang], or the report itself when
/// it is already in [lang]. A translation is saved in the analysis
/// (under `translations`) and reused; it is dropped when the meeting is
/// analysed again, since the analysis is replaced.
Future<Map<String, dynamic>> reportIn(
  Analyzer analyzer,
  Meeting m,
  String lang, {
  required String from,
}) async {
  final a = m.analysis ?? <String, dynamic>{};
  if (lang == from) return a;
  final saved = savedTranslation(m, lang);
  if (saved != null) return saved;
  final src = _reportOnly(a);
  final out = await translateTexts(analyzer, src, lang);
  out['report_lang'] = lang;
  out['source_sig'] = _sig(src);
  final all = a['translations'] is Map
      ? Map<String, dynamic>.from(a['translations'] as Map)
      : <String, dynamic>{};
  all[lang] = out;
  m.analysis = {...a, 'translations': all};
  return out;
}

/// A translation of the report already made, if any.
Map<String, dynamic>? savedTranslation(Meeting m, String lang) {
  final all = m.analysis?['translations'];
  if (all is! Map) return null;
  final t = all[lang];
  if (t is! Map) return null;
  // A report edited after it was translated makes the translation old.
  if (t['source_sig'] != _sig(_reportOnly(m.analysis!))) return null;
  return Map<String, dynamic>.from(t);
}

Map<String, dynamic> _reportOnly(Map<String, dynamic> a) => {
  for (final e in a.entries)
    if (!_notReport.contains(e.key)) e.key: e.value,
};

/// Short fingerprint of a report, to tell whether it changed.
String _sig(Map<String, dynamic> a) {
  final text = jsonEncode(a);
  var h = 0;
  for (final c in text.codeUnits) {
    h = (h * 31 + c) & 0x3fffffff;
  }
  return '${text.length}-$h';
}

/// Translates a meeting record (memo) into [lang], keeping its tables,
/// line numbers and choices; its headings follow the new 'lang'.
Future<Map<String, dynamic>> translateMemo(
  Analyzer analyzer,
  Map<String, dynamic> memo,
  String lang,
) async {
  final out = await translateTexts(analyzer, memo, lang);
  return {...out, 'lang': lang, 'translatedFrom': memo['lang']};
}
