/// Translates the lines of a running recording as they come in, one after
/// another, without holding up the transcript.
library;

import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../languages.dart';
import '../models.dart';
import 'keep_meaning.dart';
import 'live_stt.dart';
import 'term_pairs.dart';
import 'translate_packs.dart';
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
    _packs.addListener(_onPacks);
    if (!_packs.known) unawaited(_packs.refresh());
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

  static final _packs = TranslatePacks.instance;

  final _queue = ListQueue<Segment>();
  final _seen = HashSet<Segment>.identity();
  bool _busy = false;
  bool _closed = false;

  /// Packs that were there at the last look.
  int _had = -1;
  Future<void> _work = Future.value();

  /// Packs this meeting needs and the phone does not have.
  List<String> get missing =>
      _packs.missing(neededPacks(spoken(), reader(), other()));

  /// A pack has come: what was said before it is translated now.
  void _onPacks() {
    if (_closed) return;
    final had = missing.length;
    final fewer = had < _had || _had < 0;
    _had = had;
    if (fewer) again();
    notifyListeners();
  }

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
    // Without a pack the line waits for [_onPacks].
    if (!_packs.has(from) || !_packs.has(to)) return;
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
    _packs.removeListener(_onPacks);
    TranslateEngine.instance.close();
    dispose();
  }
}

/// Packs to have on the device for a meeting in [spoken].
List<String> neededPacks(List<String> spoken, String reader, String? other) {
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
