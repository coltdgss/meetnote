/// The user reads sentences made of their own words (companies, products,
/// people), the installed language pack writes down what it heard, and the
/// words it got wrong become corrections in the user's own dictionary
/// ([Settings.learnedFixes]). Those are applied to every transcript,
/// whichever service or plan made it.
///
/// The recordings stay on this device: they are kept apart from the
/// meetings, so neither the Drive sync nor the app's own backup takes them,
/// and Android's backup leaves the folder out (res/xml/backup_rules.xml).
/// They are kept so a new language pack can be checked against them.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../settings.dart';
import 'learning.dart';
import 'local_speech.dart';
import 'prompts.dart' show sttKeyterms;
import 'safe_file.dart';
import 'stt.dart';

/// Terms read in one sentence.
const termsPerSentence = 3;

/// (before, between, after) the terms of a sentence. The words next to a
/// term tell where it begins and ends in what was heard.
const _frames = {
  'vi': (
    'Hôm nay chúng ta trao đổi về ',
    ', tiếp theo là ',
    ' và các việc cần làm.',
  ),
  'ja': ('今日の議題は', '、それから', 'について話し合います。'),
  'en': ('Today we will talk about ', ', then ', ' and the next steps.'),
  'ko': ('오늘 회의 주제는 ', ', 그다음 ', ' 그리고 앞으로의 계획입니다.'),
  'zh': ('今天我們先看一下', '、然後是', '以及接下來的工作。'),
  'de': ('Heute sprechen wir über ', ', dann ', ' und die nächsten Schritte.'),
  'es': ('Hoy vamos a hablar de ', ', luego ', ' y los próximos pasos.'),
  'pt': ('Hoje vamos falar sobre ', ', depois ', ' e os próximos passos.'),
};

/// Languages with a sentence to read.
bool canReadAloud(String lang) => _frames.containsKey(lang);

String readingSentence(String lang, List<String> terms) {
  final (before, between, after) = _frames[lang]!;
  return '$before${terms.join(between)}$after';
}

/// The user's own words to practise: what they entered or the app learned.
List<String> readingTerms(Settings s) =>
    sttKeyterms(s.hearingText, [...s.knownPeople, ...s.learnedTerms]);

/// How one term came out.
class HeardTerm {
  const HeardTerm(this.term, this.heard);
  final String term;

  /// What was written for it; null when it cannot be told apart.
  final String? heard;

  bool get right => heard != null && _bare(heard!) == _bare(term);

  /// Whether [heard] can become a correction: it is replaced everywhere, so
  /// it must be a plain word or phrase.
  bool get fixable {
    final h = heard;
    if (h == null || right || h.length < 2 || h.length > 40) return false;
    return RegExp(r'\p{L}', unicode: true).hasMatch(h) &&
        h.split(RegExp(r'\s+')).length <= 6;
  }

  /// A single short word may well be right elsewhere: the user has to tick
  /// it.
  bool get common =>
      _tokens(heard ?? '').length < 2 ||
      (_cjk.hasMatch(heard!) && heard!.length < 3);
}

final _cjk = RegExp(
  r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}ー々]',
  unicode: true,
);
final _token = RegExp(
  '${_cjk.pattern}|(?:(?!${_cjk.pattern})[\\p{L}\\p{M}\\p{N}])+',
  unicode: true,
);

List<RegExpMatch> _tokens(String s) => _token.allMatches(s).toList();

String _bare(String s) =>
    _tokens(s).map((m) => m.group(0)!.toLowerCase()).join();

/// What was heard for each of [terms] when the sentence made of them was
/// read and [heard] was written down.
List<HeardTerm> compareReading(String lang, List<String> terms, String heard) {
  final (before, between, after) = _frames[lang]!;
  final want = <String>[];
  void add(String s) =>
      want.addAll(_tokens(s).map((m) => m.group(0)!.toLowerCase()));
  final spans = <(int, int)>[];
  add(before);
  for (final (i, term) in terms.indexed) {
    if (i > 0) add(between);
    final start = want.length;
    add(term);
    spans.add((start, want.length));
  }
  add(after);
  final got = _tokens(heard);
  final gotText = [for (final m in got) m.group(0)!.toLowerCase()];

  // Fewest changes from what was to be read to what was heard.
  final n = want.length, k = got.length;
  final cost = [
    for (var i = 0; i <= n; i++)
      [for (var j = 0; j <= k; j++) i == 0 ? j : (j == 0 ? i : 0)],
  ];
  for (var i = 1; i <= n; i++) {
    for (var j = 1; j <= k; j++) {
      cost[i][j] = min(
        cost[i - 1][j - 1] + (want[i - 1] == gotText[j - 1] ? 0 : 1),
        1 + min(cost[i - 1][j], cost[i][j - 1]),
      );
    }
  }
  // Where each wanted word was heard exactly, or -1.
  final at = List.filled(n, -1);
  for (var i = n, j = k; i > 0 && j > 0;) {
    final same = want[i - 1] == gotText[j - 1];
    if (cost[i][j] == cost[i - 1][j - 1] + (same ? 0 : 1)) {
      if (same) at[i - 1] = j - 1;
      i--;
      j--;
    } else if (cost[i][j] == cost[i - 1][j] + 1) {
      i--;
    } else {
      j--;
    }
  }
  return [
    for (final (t, (start, end)) in spans.indexed)
      () {
        // Only sure when the words around the term were heard right.
        final from = at[start - 1], to = at[end];
        if (from < 0 || to < 0 || to - from < 2) {
          return HeardTerm(terms[t], null);
        }
        return HeardTerm(
          terms[t],
          heard.substring(got[from + 1].start, got[to - 1].end),
        );
      }(),
  ];
}

/// One sentence the user read.
class Reading {
  Reading({
    required this.lang,
    required this.terms,
    required this.at,
    required this.file,
  });

  final String lang;
  final List<String> terms;
  final DateTime at;

  /// File name in the folder of the recordings.
  final String file;

  Map<String, dynamic> toJson() => {
    'lang': lang,
    'terms': terms,
    'at': at.toIso8601String(),
    'file': file,
  };

  static Reading fromJson(Map j) => Reading(
    lang: '${j['lang']}',
    terms: [for (final x in j['terms'] as List) '$x'],
    at: DateTime.parse('${j['at']}'),
    file: '${j['file']}',
  );
}

class ReadAloud extends ChangeNotifier {
  ReadAloud._();
  static final ReadAloud instance = ReadAloud._();

  List<Reading> readings = [];
  Directory? _dir;

  Future<Directory> _folder() async => _dir ??= await Directory(
    '${(await getApplicationSupportDirectory()).path}/read_aloud',
  ).create(recursive: true);

  Future<File> _index() async => File('${(await _folder()).path}/index.json');

  Future<void> load() async {
    final f = await _index();
    if (!await f.exists()) return;
    try {
      readings = [
        for (final j in jsonDecode(await readFileSafely(f)) as List)
          Reading.fromJson(j as Map),
      ];
    } catch (e) {
      debugPrint('readings unreadable: $e');
    }
    notifyListeners();
  }

  Future<void> _save() async {
    await writeFileSafely(
      await _index(),
      jsonEncode([for (final r in readings) r.toJson()]),
    );
    notifyListeners();
  }

  Future<String> newPath() async =>
      '${(await _folder()).path}/${DateTime.now().millisecondsSinceEpoch}.wav';

  Future<Reading> add(String lang, List<String> terms, String path) async {
    final r = Reading(
      lang: lang,
      terms: terms,
      at: DateTime.now(),
      file: path.split(RegExp(r'[/\\]')).last,
    );
    readings = [...readings, r];
    await _save();
    return r;
  }

  Future<void> remove(Reading r) async {
    final f = File('${(await _folder()).path}/${r.file}');
    if (await f.exists()) await f.delete();
    readings = [
      for (final x in readings)
        if (x != r) x,
    ];
    await _save();
  }

  /// Deletes every recording. The dictionary made from them stays.
  Future<void> clear() async {
    for (final r in [...readings]) {
      await remove(r);
    }
  }

  @visibleForTesting
  static Future<SpeechToText?> Function(String lang) recognizer = (lang) async {
    final model = await LocalPacks.instance.modelFor(lang);
    return model == null ? null : LocalStt(model);
  };

  /// Whether a language pack that can check [lang] is installed.
  Future<bool> ready(String lang) async =>
      await LocalPacks.instance.modelFor(lang) != null;

  /// Has the language pack write down [r], helped by the user's words as in
  /// a meeting, with the corrections made so far. Always on this device.
  Future<List<HeardTerm>> check(Reading r) async {
    final s = Settings.instance;
    final stt = await recognizer(r.lang);
    if (stt == null) throw StateError('no_local_pack');
    final lines = await stt.transcribe(
      File('${(await _folder()).path}/${r.file}'),
      language: r.lang,
      keyterms: readingTerms(s),
    );
    final fixed = applyLearnedFixes(lines, s.learnedFixes).segments;
    return compareReading(
      r.lang,
      r.terms,
      [for (final l in fixed) l.text].join(' '),
    );
  }

  @visibleForTesting
  void reset() {
    readings = [];
    _dir = null;
  }
}
