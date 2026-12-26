/// Translates the lines of a running recording as they come in, one after
/// another, without holding up the transcript.
library;

import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../languages.dart';
import '../models.dart';
import 'keep_meaning.dart';
import 'live_stt.dart';
import 'term_pairs.dart';
import 'translator.dart';

/// Which language a line in [from] is translated into, when [spoken] are the
/// meeting's languages and [reader] is the one the user reads: into
/// [reader], and what is already in it into the meeting's other language, so
/// both sides can follow. [other] is used when the meeting has no other.
String? targetLang(
  String from,
  List<String> spoken,
  String reader, {
  String? other,
}) {
  if (from != reader) return reader;
  for (final l in spoken) {
    if (l != from) return l;
  }
  return other == from ? null : other;
}

enum TranslateState {
  /// Off, or nothing to say.
  idle,

  /// A language model is being downloaded.
  downloading,

  /// A model could not be downloaded, e.g. no network.
  noModel,

  /// This device or language cannot be translated.
  unsupported,
}

class LiveTranslator extends ChangeNotifier {
  LiveTranslator(
    this.live, {
    required this.spoken,
    required this.reader,
    required this.other,
    required this.terms,
    this.names = const [],
  }) {
    live.addListener(_onLines);
    _onLines();
  }

  final LiveTranscriber live;

  /// The meeting's languages now, the language the user reads and the one to
  /// use when the meeting is held in that language alone. Read for each line,
  /// so a change while recording takes effect.
  final List<String> Function() spoken;
  final String Function() reader;
  final String? Function() other;
  final List<TermPair> Function() terms;

  /// People and companies whose names must come through as they are.
  final List<String> names;

  TranslateState state = TranslateState.idle;

  /// Language of the model being downloaded or missing.
  String? stateLang;

  final _queue = ListQueue<Segment>();
  final _seen = HashSet<Segment>.identity();
  bool _busy = false;
  bool _closed = false;
  Set<String>? _models;
  final _failed = <String, DateTime>{};
  Future<void> _work = Future.value();

  /// Longest wait before a model that failed to download is tried again.
  static const retryAfter = Duration(seconds: 30);

  void _onLines() {
    if (_closed) return;
    var added = false;
    for (var i = live.lines.length - 1; i >= 0; i--) {
      final l = live.lines[i];
      // Lines are only added at the end: the rest is known.
      if (!_seen.add(l)) break;
      if (l.translation == null) {
        _queue.add(l);
        added = true;
      }
    }
    if (added && !_busy) _work = _run();
  }

  Future<void> _run() async {
    _busy = true;
    try {
      while (_queue.isNotEmpty && !_closed) {
        // The newest first: that is what is being read. Older ones follow.
        final line = _queue.removeLast();
        try {
          await _translate(line);
        } catch (e) {
          debugPrint('live translation failed: $e');
        }
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _translate(Segment line) async {
    final langs = spoken();
    final engine = TranslateEngine.instance;
    final from = await lineLang(line.text, langs, engine);
    if (from == null) return;
    final to = targetLang(from, langs, reader(), other: other());
    if (to == null || to == from) return;
    if (!await _ready(from) || !await _ready(to)) return;
    final r = await translateKeeping(
      engine,
      line.text,
      from,
      to,
      terms: terms(),
      names: names,
    );
    if (_closed || r.text.isEmpty) return;
    _replace(line, line.withTranslation(r.text, lang: from, doubt: r.doubt));
  }

  /// Language [line] was translated into, for finding its key words.
  String? targetOf(Segment line) => line.lang == null
      ? null
      : targetLang(line.lang!, spoken(), reader(), other: other());

  void _replace(Segment old, Segment now) {
    final i = live.lines.lastIndexWhere((l) => identical(l, old));
    if (i < 0) return;
    _seen.add(now);
    live.lines[i] = now;
    notifyListeners();
  }

  /// Makes sure the model of [lang] is on the device.
  Future<bool> _ready(String lang) async {
    final engine = TranslateEngine.instance;
    final have = _models ??= await engine.models();
    if (have.contains(lang)) return true;
    final failed = _failed[lang];
    if (failed != null && DateTime.now().difference(failed) < retryAfter) {
      return false;
    }
    _say(TranslateState.downloading, lang);
    try {
      await engine.download(lang);
      have.add(lang);
      _say(TranslateState.idle, null);
      // What was said while it could not be had.
      if (_failed.containsKey(lang)) again();
      return true;
    } catch (e) {
      debugPrint('translation model $lang not downloaded: $e');
      _failed[lang] = DateTime.now();
      _say(TranslateState.noModel, lang);
      return false;
    }
  }

  void _say(TranslateState s, String? lang) {
    if (_closed) return;
    state = s;
    stateLang = lang;
    notifyListeners();
  }

  /// Downloads what the languages chosen now need, before anyone speaks.
  Future<void> prepare() async {
    for (final l in neededModels(spoken(), reader(), other())) {
      if (_closed || !await _ready(l)) return;
    }
  }

  /// Translates again, e.g. after a term was added: the lines that hold
  /// [word], or every line without a translation when it is null.
  void again({String? word}) {
    if (_closed) return;
    final w = word?.toLowerCase();
    for (final l in List.of(live.lines)) {
      final hit = w == null
          ? l.translation == null
          : l.text.toLowerCase().contains(w);
      if (hit && !_queue.contains(l)) _queue.addFirst(l);
    }
    _failed.clear();
    if (_queue.isNotEmpty && !_busy) _work = _run();
  }

  /// Waits for the lines still being translated, at most [limit].
  Future<void> settle([Duration limit = const Duration(seconds: 5)]) {
    _onLines();
    return _work.timeout(limit, onTimeout: () {}).catchError((Object _) {});
  }

  void close() {
    if (_closed) return;
    _closed = true;
    live.removeListener(_onLines);
    TranslateEngine.instance.close();
    dispose();
  }
}

/// Models to have on the device for a meeting in [spoken].
List<String> neededModels(List<String> spoken, String reader, String? other) {
  final out = <String>{...spoken};
  for (final l in spoken) {
    final to = targetLang(l, spoken, reader, other: other);
    if (to != null) out.add(to);
  }
  return [
    for (final c in meetingCodes)
      if (out.contains(c) && c != 'en') c,
  ];
}
