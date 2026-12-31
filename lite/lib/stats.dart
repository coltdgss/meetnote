import 'dart:convert';

import 'langs.dart';
import 'models.dart';
import 'settings.dart';

/// What the quality statistics count. Only these names ever appear in the
/// report, so nothing the user said or typed can get into it.
enum StatKey {
  /// Meetings transcribed, per language and engine.
  meetings,

  /// Seconds of audio transcribed, per language and engine.
  seconds,

  /// Lines transcribed again by hand (other language or engine).
  redone,

  /// Lines the user's fix table or word list changed.
  autoFixes,

  /// Lines the user edited by hand.
  manualEdits,

  /// Language changes during recording.
  langSwitches,

  /// "Very quiet" and "distorting" warnings while recording.
  quietWarnings,
  clipWarnings,

  /// Errors, by kind only (see [errorKind]).
  errors,

  /// Times recording was held up or the microphone had to be reopened, by
  /// kind (stall, restart), microphone mode and phone strength (low, mid,
  /// high).
  recordGaps,

  /// Meeting parts transcribed without noise removal because the phone
  /// was too slow for it, by microphone mode and phone strength.
  denoiseSkipped,

  /// Times words-while-recording stopped by itself, by kind (live.slow:
  /// the phone fell behind; live.gap: the recording had a gap).
  liveStopped,

  /// Hand edits the user kept in the dictionary.
  fixesSaved,
}

/// Counts kept on this phone only, when the user turns them on. They never
/// leave the phone unless the user shares the report themselves.
///
/// Stored as a map of "key|language|engine|kind" to a number, plus the day
/// counting started. No text, names, audio, words, device id or times finer
/// than the day.
class Stats {
  static const engines = {'os', 'vi', 'dolphin', 'qwen', ''};

  static Map<String, int> _counts = {};
  static String _since = '';

  static bool get enabled => Settings.statsEnabled;

  static void load() {
    final s = decode(Settings.statsJson);
    _counts = s.$1;
    _since = s.$2;
  }

  static Map<String, int> get counts => Map.unmodifiable(_counts);
  static String get since => _since;

  static Future<void> setEnabled(bool on) async {
    await Settings.setStatsEnabled(on);
    // Turning off also wipes, so nothing stays behind.
    if (!on) await clear();
  }

  static Future<void> clear() async {
    _counts = {};
    _since = '';
    await Settings.setStatsJson('');
  }

  /// Adds [by] to [key]. Does nothing unless the user turned statistics on.
  /// [lang] must be a language code the app knows and [engine] an engine
  /// name; anything else is dropped, never stored.
  static Future<void> add(
    StatKey key, {
    String lang = '',
    String engine = '',
    String kind = '',
    int by = 1,
  }) async {
    if (!enabled || by <= 0) return;
    final k = keyFor(key, lang: lang, engine: engine, kind: kind);
    _counts[k] = (_counts[k] ?? 0) + by;
    if (_since.isEmpty) _since = today();
    await Settings.setStatsJson(encode(_counts, _since));
  }

  static Future<void> error(String where, Object e) =>
      add(StatKey.errors, kind: '$where.${errorKind(e)}');

  /// The counter name, with anything not on the allowed lists blanked out.
  static String keyFor(
    StatKey key, {
    String lang = '',
    String engine = '',
    String kind = '',
  }) {
    final l = langs.any((x) => x.code == lang) ? lang : '';
    final e = engines.contains(engine) ? engine : '';
    final k = RegExp(r'^[a-z]{1,12}\.[A-Za-z0-9_]{1,40}$').hasMatch(kind)
        ? kind
        : '';
    return '${key.name}|$l|$e|$k';
  }

  static String today() {
    final d = DateTime.now();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  static String encode(Map<String, int> counts, String since) =>
      jsonEncode({'since': since, 'counts': counts});

  static (Map<String, int>, String) decode(String json) {
    if (json.trim().isEmpty) return ({}, '');
    try {
      final j = jsonDecode(json) as Map<String, dynamic>;
      final c = (j['counts'] as Map<String, dynamic>? ?? const {});
      return (
        {for (final e in c.entries) e.key: (e.value as num).toInt()},
        j['since'] as String? ?? '',
      );
    } catch (_) {
      return ({}, '');
    }
  }

  /// The report the user can look at and share. Rebuilt from the counter
  /// names, so it holds only what [keyFor] lets through.
  static String report({
    required String appVersion,
    Map<String, int>? counts,
    String? since,
  }) {
    final rows = <Map<String, Object>>[];
    final c = counts ?? _counts;
    final keys = c.keys.toList()..sort();
    for (final k in keys) {
      final p = k.split('|');
      if (p.length != 4) continue;
      final key = StatKey.values.asNameMap()[p[0]];
      if (key == null) continue;
      final clean = keyFor(key, lang: p[1], engine: p[2], kind: p[3]);
      if (clean != k) continue;
      rows.add({
        'what': p[0],
        if (p[1].isNotEmpty) 'lang': p[1],
        if (p[2].isNotEmpty) 'engine': p[2],
        if (p[3].isNotEmpty) 'kind': p[3],
        'n': c[k]!,
      });
    }
    return const JsonEncoder.withIndent('  ').convert({
      'app': 'MeetNote Lite $appVersion',
      'since': since ?? _since,
      'until': today(),
      'counts': rows,
    });
  }
}

/// The kind of an error: its type name only, never its message, which can
/// hold file names or meeting names.
String errorKind(Object e) {
  final name = e.runtimeType.toString().replaceAll(RegExp(r'[^A-Za-z0-9_]'), '');
  if (name.isEmpty) return 'Error';
  return name.length > 40 ? name.substring(0, 40) : name;
}

/// Seconds spoken in each language of [m], from its language changes.
Map<String, double> secondsPerLanguage(Meeting m) {
  final out = <String, double>{};
  var lang = m.language;
  var from = 0.0;
  for (final s in m.langSwitches) {
    final at = s.at.clamp(from, m.durationSec).toDouble();
    out[lang] = (out[lang] ?? 0) + at - from;
    lang = s.lang;
    from = at;
  }
  if (m.durationSec > from) {
    out[lang] = (out[lang] ?? 0) + m.durationSec - from;
  }
  out.removeWhere((_, v) => v <= 0);
  return out;
}
