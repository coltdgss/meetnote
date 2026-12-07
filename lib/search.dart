/// Meeting search that ignores case and Vietnamese accents, so "hop du an"
/// finds "Họp dự án". Japanese text is matched as written.
library;

import 'models.dart';

const _groups = {
  'a': 'àáạảãâầấậẩẫăằắặẳẵ',
  'e': 'èéẹẻẽêềếệểễ',
  'i': 'ìíịỉĩ',
  'o': 'òóọỏõôồốộổỗơờớợởỡ',
  'u': 'ùúụủũưừứựửữ',
  'y': 'ỳýỵỷỹ',
  'd': 'đ',
};

final Map<int, String> _fold = {
  for (final e in _groups.entries)
    for (final c in e.value.runes) c: e.key,
};

/// Lowercase text without Vietnamese accents.
String foldText(String s) {
  final b = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    b.write(_fold[r] ?? String.fromCharCode(r));
  }
  return b.toString();
}

/// Text of a meeting that search looks at: title, speaker names, terms,
/// summary, key points and the transcript.
String searchableText(Meeting m) {
  final a = m.analysis ?? const {};
  return [
    m.title,
    ...m.speakerNames.values,
    ...m.terms,
    '${a['summary'] ?? ''}',
    for (final k in const ['key_points', 'decisions'])
      if (a[k] is List) ...(a[k] as List).map((e) => '$e'),
    for (final s in m.segments) s.text,
  ].join('\n');
}

/// Folded search text of each meeting object. The meeting list reuses the
/// objects of meetings that did not change, so typing a query folds each
/// transcript once instead of on every key press.
final _folded = Expando<String>('folded search text');

/// Whether every word of [query] appears in the meeting.
bool meetingMatches(Meeting m, String query) {
  final words = foldText(query).split(RegExp(r'\s+'))
    ..removeWhere((w) => w.isEmpty);
  if (words.isEmpty) return true;
  final text = _folded[m] ??= foldText(searchableText(m));
  return words.every(text.contains);
}
