/// Translates the lines of a running recording as they come in, one after
/// another, without holding up the transcript.
library;

import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../languages.dart';
import '../models.dart';
import 'ai_translator.dart';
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

/// What became of the translation of a line that has none.
enum LineWait {
  /// On its way.
  pending,

  /// It was tried and did not work.
  failed,

  /// Nothing to translate in it, e.g. only numbers.
  nothing,

  /// It is in none of the languages of the meeting, as far as can be told.
  unknown,

  /// Not tried: a pack is missing.
  pack,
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
    _open++;
    current = this;
    live.addListener(_onLines);
    _packs.addListener(_onPacks);
    if (!_packs.known) unawaited(_packs.refresh());
    _warmUp();
    _onLines();
  }

  /// Has the engine ready before the first line is said.
  void _warmUp() {
    if (_closed || !_packs.known || missing.isNotEmpty) return;
    unawaited(
      TranslateEngine.instance.prepare().catchError(
        (Object e) => debugPrint('translation not ready: $e'),
      ),
    );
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

  /// Recordings being translated now: they need the engine.
  static int _open = 0;

  /// Whether a recording is being translated.
  static bool get running => _open > 0;

  final _queue = ListQueue<Segment>();
  final _seen = HashSet<Segment>.identity();
  bool _busy = false;
  bool _closed = false;

  /// The line being translated now.
  Segment? _now;

  /// Lines in a row that failed.
  int _fails = 0;

  /// Longest wait for one line: a call that never answers must not hold up
  /// all the lines after it.
  static const lineLimit = Duration(seconds: 20);

  /// The translator of the recording going on, if it translates.
  static LiveTranslator? current;

  /// Whether the last lines did not come back translated although the packs
  /// are there.
  bool get failing => _fails >= 2 && missing.isEmpty;

  final _failed = HashSet<Segment>.identity();
  final _nothing = HashSet<Segment>.identity();
  final _unknown = HashSet<Segment>.identity();
  static final _letter = RegExp(r'\p{L}', unicode: true);

  /// Why [line] has no translation.
  LineWait waitOf(Segment line) =>
      identical(line, _now) ||
          _late.containsKey(line) ||
          _queue.any((l) => identical(l, line))
      ? LineWait.pending
      : _failed.contains(line)
      ? LineWait.failed
      : _nothing.contains(line)
      ? LineWait.nothing
      : _unknown.contains(line)
      ? LineWait.unknown
      : LineWait.pack;

  /// Tries again after [failing] or an unknown set of packs, with the engine
  /// started anew.
  Future<void> retry() async {
    if (_closed) return;
    _fails = 0;
    notifyListeners();
    await TranslateEngine.instance.close();
    await _packs.refresh();
    again();
  }

  /// Translates one line again.
  void retryLine(Segment line) {
    if (_closed || waitOf(line) == LineWait.pending) return;
    _queue.add(line);
    if (!_busy) _work = _run();
    notifyListeners();
  }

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
    if (fewer) {
      _warmUp();
      again();
    }
    notifyListeners();
  }

  void _onLines() {
    if (_closed) return;
    var added = false;
    for (var i = live.lines.length - 1; i >= 0; i--) {
      final l = live.lines[i];
      // Lines are only added at the end: the rest is known.
      if (!_seen.add(l)) break;
      if (l.translation != null) continue;
      if (live.translates) {
        // A service that translates as it hears brings it along, or a
        // moment later. When it never does, the line is not left alone.
        _late[l] = Timer(lateAfter, () => _missed(l));
      } else {
        _queue.add(l);
        added = true;
      }
    }
    if (_held.isNotEmpty && !live.onDevice) {
      // The network is back: the AI can translate them.
      _queue.addAll(_held);
      _held.clear();
      added = true;
    }
    for (final l in live.takeUntranslated()) {
      _late.remove(l)?.cancel();
      _seen.add(l);
      _queue.add(l);
      added = true;
    }
    if (added && !_busy) _work = _run();
  }

  /// How long the service that hears may take to bring a translation.
  static const lateAfter = Duration(seconds: 4);

  /// Lines waiting for the translation of the service that hears.
  final _late = HashMap<Segment, Timer>.identity();

  /// Lines heard on the device without a pack there to translate them.
  final _held = <Segment>[];

  /// Whether the device's own engine translated in place of an online one.
  bool usedDevice = false;

  /// Whether the device can translate between [from] and [to] by itself.
  Future<bool> _deviceCan(String from, String to) async {
    final e = TranslateEngine.device;
    if (!e.available) return false;
    try {
      final have = await e.models();
      return [from, to].every((l) => l == 'en' || have.contains(l));
    } catch (e) {
      debugPrint('translation packs unknown: $e');
      return false;
    }
  }

  void _missed(Segment line) {
    _late.remove(line)?.cancel();
    if (_closed || !live.lines.any((l) => identical(l, line))) return;
    _queue.add(line);
    if (!_busy) _work = _run();
  }

  Future<void> _run() async {
    _busy = true;
    try {
      while (_queue.isNotEmpty && !_closed) {
        // The newest first: that is what is being read. Older ones follow.
        final line = _now = _queue.removeLast();
        final before = failing;
        _failed.remove(line);
        _nothing.remove(line);
        _unknown.remove(line);
        try {
          await _translate(line).timeout(lineLimit);
        } catch (e) {
          _fails++;
          _failed.add(line);
          debugPrint('live translation failed: $e');
        }
        _now = null;
        if (!_closed && failing != before) notifyListeners();
      }
    } finally {
      _now = null;
      _busy = false;
      // The last line may have got no translation: it waits no more.
      if (!_closed) notifyListeners();
    }
  }

  Future<void> _translate(Segment line) async {
    final langs = spoken();
    var engine = TranslateEngine.instance;
    final from = await lineLang(line.text, langs, engine);
    final to = from == null
        ? null
        : targetLang(from, langs, reader(), other: other());
    if (from == null || to == null || to == from) {
      (from == null && _letter.hasMatch(line.text) ? _unknown : _nothing).add(
        line,
      );
      return;
    }
    // Without a pack the line waits for [_onPacks].
    if (!_packs.has(from) || !_packs.has(to)) return;
    // Heard on the device as there is no network: translated there too.
    if (engine.byAi && (live.heardOnDevice(line) || engine.onlyStreams)) {
      if (await _deviceCan(from, to)) {
        engine = TranslateEngine.device;
      } else if (live.onDevice) {
        _held.add(line);
        return;
      } else if (engine.onlyStreams) {
        return;
      }
    }
    final r = await translateKeeping(
      engine,
      line.text,
      from,
      to,
      terms: terms(),
      names: names,
      before: linesBefore(
        live.lines,
        live.lines.lastIndexWhere((l) => identical(l, line)),
      ),
    );
    _fails = 0;
    if (_closed) return;
    if (r.text.isEmpty) {
      _failed.add(line);
      return;
    }
    if (engine.byAi != TranslateEngine.instance.byAi) usedDevice = true;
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
    _late.keys.toList().forEach(_missed);
    return _work.timeout(limit, onTimeout: () {}).catchError((Object _) {});
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _open--;
    if (identical(current, this)) current = null;

    for (final t in _late.values) {
      t.cancel();
    }
    _late.clear();
    live.removeListener(_onLines);
    _packs.removeListener(_onPacks);
    TranslateEngine.instance.close();
    if (usedDevice) TranslateEngine.device.close();
    dispose();
    // A choice made meanwhile.
    applyWaitingEngine();
  }
}

/// What was said just before line [at] of [lines], oldest first: enough to
/// tell who or what a short answer is about, and no more, as the model reads
/// it all again for each line.
List<String> linesBefore(List<Segment> lines, int at) {
  final out = <String>[];
  var letters = 0;
  for (var i = at - 1; i >= 0 && out.length < 3; i--) {
    final l = lines[i];
    // A long pause: probably something else.
    if (lines[at].start - l.end > 60) break;
    letters += l.text.length;
    if (letters > 300) break;
    out.insert(0, l.text);
  }
  return out;
}

/// Whether the packs for a meeting in [spoken] are all on the device.
Future<bool> canTranslate(
  List<String> spoken,
  String reader,
  String? other,
) async {
  if (!TranslateEngine.instance.available) return false;
  final packs = TranslatePacks.instance;
  await packs.refresh();
  return packs.known &&
      packs.missing(neededPacks(spoken, reader, other)).isEmpty;
}

/// How much of [lines] has a translation, 0 to 1, by the letters spoken.
double translatedShare(List<Segment> lines) {
  var all = 0, done = 0;
  for (final l in lines) {
    all += l.text.length;
    if (l.translation != null) done += l.text.length;
  }
  return all == 0 ? 0 : done / all;
}

/// Translates the [lines] of a finished meeting the way [LiveTranslator]
/// does. A line that fails twice is left without a translation; when all of
/// it takes longer than [limit], a [TimeoutException] is thrown.
Future<List<Segment>> translateLines(
  List<Segment> lines, {
  required List<String> spoken,
  required String reader,
  required String? other,
  required Duration limit,
  List<TermPair> terms = const [],
  List<String> names = const [],
}) async {
  final engine = TranslateEngine.instance;
  final clock = Stopwatch()..start();
  Future<Segment> one(int i, Segment line) async {
    final from = await lineLang(line.text, spoken, engine);
    if (from == null) return line;
    final to = targetLang(from, spoken, reader, other: other);
    if (to == null || to == from) return line;
    final r = await translateKeeping(
      engine,
      line.text,
      from,
      to,
      terms: terms,
      names: names,
      before: linesBefore(lines, i),
    );
    if (r.text.isEmpty) return line;
    return line.withTranslation(r.text, lang: from, doubt: r.doubt);
  }

  try {
    final out = <Segment>[];
    for (final (at, line) in lines.indexed) {
      var now = line;
      // Twice: a recording that ends meanwhile closes the engine.
      for (var i = 0; i < 2; i++) {
        final left = limit - clock.elapsed;
        if (left <= Duration.zero) throw TimeoutException('translation', limit);
        try {
          now = await one(at, line).timeout(left);
          break;
        } on TimeoutException {
          rethrow;
        } catch (e) {
          debugPrint('line not translated: $e');
        }
      }
      out.add(now);
    }
    return out;
  } finally {
    if (LiveTranslator._open == 0) unawaited(engine.close());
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
