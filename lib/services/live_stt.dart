import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../models.dart';
import 'live_gain.dart';
import 'speech_gate.dart';
import 'wav_writer.dart';
import '../languages.dart';
import '../l10n.dart';
import 'local_speech.dart';

/// Live transcription providers the user can pick in Settings.
const liveProviders = ['gemini', 'assemblyai', 'soniox', 'local'];

/// Whether the provider labels who is speaking while it transcribes.
/// On-device recognition does not: voices are told apart after the meeting.
bool liveHasSpeakers(String provider) =>
    provider != 'gemini' && provider != 'local';

/// List price of one hour of live transcription, USD (checked 06/12/2026).
/// Gemini is billed by tokens; this is a rough figure for one hour of audio.
double livePerHour(String provider) => switch (provider) {
  'assemblyai' => 0.30,
  'soniox' => 0.12,
  'local' => 0,
  _ => 0.70,
};

/// The service that translates while it transcribes, whatever the live
/// service chosen in Settings: the only one here that does both at once.
const translateProvider = 'soniox';

/// List price of one hour of live transcription with translation, USD
/// (soniox.com/pricing, checked 25/12/2026).
const translatePerHour = 0.18;

/// What an hour of the live transcript of [m] costs.
double livePerHourOf(Meeting m) => m.translatePair != null
    ? translatePerHour
    : livePerHour(m.liveStt ?? 'local');

String liveLabel(String provider) => switch (provider) {
  'assemblyai' => 'AssemblyAI',
  'soniox' => 'Soniox',
  'local' => t('on_device'),
  _ => 'Gemini',
};

/// Why a recording has no live transcript.
enum LiveOff {
  /// Turned off in Settings.
  off,

  /// No key for any online live service.
  noKey,

  /// On device chosen, but the meeting language has no pack on the phone
  /// and no online service has a key either.
  noPack,

  /// The budget or credit the user set is used up, and there is no pack
  /// to go on with on the device.
  limit,
}

/// The live service a recording uses, or why there is none. [chosen] is the
/// Settings choice, [packReady] whether the meeting language's on-device
/// pack is installed, [cloud] the online service that has a key, if any.
/// On device without the pack falls back to [cloud], so the words still
/// show while the meeting goes on. When a spending limit is reached
/// ([overLimit]) no online service is started; the device takes over if it
/// has the pack.
({String? provider, LiveOff? off}) chooseLive({
  required String chosen,
  required bool packReady,
  required String? cloud,
  bool overLimit = false,
}) {
  if (chosen == 'off') return (provider: null, off: LiveOff.off);
  if (chosen == 'local' && packReady) return (provider: 'local', off: null);
  if (cloud != null && overLimit) {
    return packReady
        ? (provider: 'local', off: null)
        : (provider: null, off: LiveOff.limit);
  }
  if (cloud != null) return (provider: cloud, off: null);
  return (
    provider: null,
    off: chosen == 'local' ? LiveOff.noPack : LiveOff.noKey,
  );
}

/// A new connection to [provider] with the user's key. With [translate]
/// ([translateProvider] only) the two languages of [language] are translated
/// into each other.
LiveConnection liveConnectionFor(
  String provider,
  String key, {
  String language = 'auto',
  List<String> terms = const [],
  bool translate = false,
}) => switch (provider) {
  'assemblyai' => AssemblyAiLive(key, language: language, terms: terms),
  'soniox' => SonioxLive(
    key,
    language: language,
    terms: terms,
    translate: translate,
  ),
  'local' => LocalLive(language, terms: terms),
  _ => GeminiLive(key, language: language, terms: terms),
};

/// One connection to a live transcription service. Opened, fed audio,
/// then ended; [LiveTranscriber] handles reconnecting and the audio clock.
abstract class LiveConnection {
  /// Called with final lines (times relative to this connection's first
  /// audio) and the text still being heard.
  void Function(List<Segment> lines)? onFinal;
  void Function(String interim)? onInterim;

  /// Translation of a line already given to [onFinal] (the same object):
  /// all of it so far, each time it grows.
  void Function(Segment line, String translation)? onTranslation;

  /// Translation of the text still being heard. Called before [onInterim].
  void Function(String translation)? onInterimTranslation;

  /// Opens the socket and finishes the provider's handshake.
  Future<void> open();

  /// Sends 100 ms of 16 kHz 16-bit mono audio.
  void send(Uint8List pcm);

  /// Asks for the last words, waits briefly for them, then closes.
  Future<void> end();

  /// Closes at once.
  void close();

  /// Completes when the server closes the connection or it fails.
  Future<void> get done;

  /// Closed before it gave back every word it was sent: it did not answer
  /// the end of the audio in time, or failed while ending.
  bool cut = false;

  /// Seconds after which the provider ends a session by itself; the
  /// transcriber opens a new connection just before.
  double get maxSessionSec => 0;

  /// Called when the provider says it will close this connection soon, so a
  /// new one can be opened before it does.
  void Function()? onGoAway;

  /// Whether a connection that stays silent while people speak may be
  /// stuck. Not for on-device recognition: there is no network to lose,
  /// and starting it again only reloads the model.
  bool get canStall => true;
}

/// What the transcriber knows about one connection. Times are seconds of
/// the recording.
class _ConnInfo {
  double? start; // first audio sent
  double sentTo = 0; // end of the last audio sent
  double finalTo = -1; // audio sent when the last final line arrived
  double heardTo = -1; // end of the last final line
  double speechAfterHeard = -1; // first loud audio since the last result
  double lastSpeech = -1; // last loud audio sent
  double interimAt = -1; // audio sent when the current interim began
  String interim = '';
  String interimTranslation = '';

  /// Lines as the connection gave them, and where they were put in
  /// [LiveTranscriber.lines]: their translation comes later.
  final Map<Segment, Segment> placed = {};
  bool heardAny = false;
  bool ending = false; // asked to end (rotation or finish)
  bool abandoned = false; // stuck: its audio is listed as a gap instead
  final Stopwatch age = Stopwatch()..start();
}

/// Turns microphone audio into transcript lines while the meeting goes on.
/// Lost connections are opened again; audio that could not be sent within
/// 30 seconds is listed in [gaps] so it can be transcribed after the meeting.
///
/// Long meetings: a connection that stays open but stops answering while
/// people speak is replaced, and audio that a dropped or stuck connection
/// never transcribed is listed in [gaps] too, so nothing is silently lost.
class LiveTranscriber extends ChangeNotifier {
  LiveTranscriber(this.provider, this._connect);

  final String provider;
  final LiveConnection Function() _connect;

  /// Final lines so far, times in seconds from the start of the recording.
  final List<Segment> lines = [];

  /// Words heard but not final yet.
  String interim = '';

  /// Translation of [interim] so far, when the meeting is translated.
  String interimTranslation = '';

  /// Parts of the recording that were not transcribed live.
  final List<MicGap> gaps = [];

  bool connected = false;
  String? error;

  /// True after several failed attempts in a row: the key or the network is
  /// wrong, so the rest is transcribed after the meeting.
  bool get failing => _failures >= 3;

  /// Times a connection was opened again because it dropped or got stuck.
  int reconnects = 0;

  /// Whether a connection is being opened again after one was lost: shown
  /// as "reconnecting" rather than as working or offline.
  bool get reconnecting => !connected && !failing && reconnects > 0;

  /// Lifts quiet or distant voices before they are sent (the recording
  /// file keeps the sound as it was).
  final LiveGain gain = LiveGain();

  /// Whether voices are quiet enough to be lifted a lot: someone is far
  /// from the microphone.
  bool get quietInput => gain.boosting;

  /// Connections replaced in a row for not answering. Each one doubles the
  /// wait before the next is judged stuck: a recogniser that simply cannot
  /// make out a far voice is not broken, and replacing it again and again
  /// only loses words.
  int _stalls = 0;

  double _clock = 0; // seconds of audio received
  LiveConnection? _conn;
  bool _connecting = false;
  bool _finished = false;
  int _failures = 0;
  DateTime _retryAt = DateTime.fromMillisecondsSinceEpoch(0);
  final List<(double, Uint8List, double)> _pending = [];
  final BytesBuilder _frame = BytesBuilder(copy: false);
  double _frameAt = 0;
  final Map<LiveConnection, _ConnInfo> _info = {};
  static const _frameBytes = liveSampleRate * 2 ~/ 10; // 100 ms
  static const _maxPendingSec = 30.0;

  /// Peak level (dBFS) above which a frame counts as someone speaking.
  static const speechDb = -40.0;

  /// Seconds of speech with no answer at all before a connection counts as
  /// stuck and is replaced.
  static const stuckSec = 40.0;

  /// Longest wait before a connection counts as stuck.
  static const maxStuckSec = 300.0;

  double get _stuckAfter =>
      math.min(maxStuckSec, stuckSec * (1 << _stalls.clamp(0, 4)));

  double get seconds => _clock;

  /// Where the audio was loud enough to hold speech. A final line with no
  /// such sound near it was made up by the service and is not kept.
  final SpeechMap speech = SpeechMap();

  /// Lines dropped because they were heard in silence.
  int dropped = 0;

  /// Whether a line from [start] to [end] is worth keeping. Live times are
  /// rough (some services give only when the words were sent back), so a
  /// wide margin is allowed.
  bool _keep(String text, double start, double end) {
    final ok =
        (!voiceGateEnabled || speech.heard(start, end, pad: 3)) &&
        !isKnownInvention(text);
    if (!ok) {
      dropped++;
      debugPrint('live: dropped a line heard in silence');
    }
    return ok;
  }

  _ConnInfo _of(LiveConnection c) => _info.putIfAbsent(c, _ConnInfo.new);

  /// Adds microphone audio as it is recorded.
  void add(Uint8List pcm) {
    if (_finished) return;
    if (_frame.isEmpty) _frameAt = _clock;
    _clock += pcm.length / (liveSampleRate * 2);
    _frame.add(pcm);
    while (_frame.length >= _frameBytes) {
      final all = _frame.takeBytes();
      final chunk = Uint8List.sublistView(all, 0, _frameBytes);
      final rest = Uint8List.sublistView(all, _frameBytes);
      final db = pcmDb(chunk);
      speech.add(_frameAt, db, sec: 0.1);
      // Levels are judged on the sound as recorded; the recogniser gets it
      // lifted when the voice is quiet.
      _queue(_frameAt, gain.apply(Uint8List.fromList(chunk)), db);
      _frameAt += _frameBytes / (liveSampleRate * 2);
      if (rest.isNotEmpty) _frame.add(Uint8List.fromList(rest));
    }
  }

  void _queue(double at, Uint8List chunk, double db) {
    final c = _conn;
    if (c != null && connected) {
      _sendNow(c, at, chunk, db);
      final info = _of(c);
      final max = c.maxSessionSec;
      // Open for a minute without trouble: the key and network are fine.
      if (info.age.elapsed.inSeconds >= 60) _failures = 0;
      if (max > 0 &&
          (info.sentTo - (info.start ?? at) >= max - 20 ||
              info.age.elapsed.inSeconds >= max - 20)) {
        _rotate(c);
      } else if (c.canStall &&
          info.speechAfterHeard >= 0 &&
          info.sentTo - info.speechAfterHeard >= _stuckAfter) {
        _stuck(c);
      }
      return;
    }
    _pending.add((at, chunk, db));
    // Too much waiting: give up on the oldest audio and remember the gap.
    while (_pending.isNotEmpty && at - _pending.first.$1 > _maxPendingSec) {
      final (t, b, _) = _pending.removeAt(0);
      _addGap(t, t + b.length / (liveSampleRate * 2));
    }
    if (!_connecting && DateTime.now().isAfter(_retryAt)) _open();
  }

  void _sendNow(LiveConnection c, double at, Uint8List chunk, double db) {
    final info = _of(c);
    info.start ??= at;
    info.sentTo = at + chunk.length / (liveSampleRate * 2);
    if (db >= speechDb) {
      info.lastSpeech = at;
      if (info.speechAfterHeard < 0) info.speechAfterHeard = at;
    }
    c.send(chunk);
  }

  void _addGap(double start, double end) {
    if (end - start <= 0) return;
    if (gaps.isNotEmpty && start - gaps.last.end < 0.5) {
      final g = gaps.removeLast();
      gaps.add(
        MicGap(
          start: math.min(g.start, start),
          end: math.max(g.end, end),
          reason: 'live',
        ),
      );
    } else {
      gaps.add(MicGap(start: start, end: end, reason: 'live'));
    }
    gaps.sort((a, b) => a.start.compareTo(b.start));
  }

  /// Audio a connection received but never turned into final lines, when it
  /// dropped or got stuck: listed as a gap if anyone spoke in it.
  void _gapForUnheard(_ConnInfo info) {
    final start = info.start;
    if (start == null) return;
    final from = info.finalTo < 0
        ? start
        : (info.finalTo - 2).clamp(start, info.sentTo);
    if (info.lastSpeech < from) return;
    _addGap(from, info.sentTo);
  }

  /// Audio after the last line of a connection that was [LiveConnection.cut]
  /// while ending: listed as a gap if there was sound in it. Words it was
  /// still hearing are kept as a line instead (see [_closed]).
  void _gapForCut(_ConnInfo info) {
    final start = info.start;
    if (start == null || info.abandoned || _hasWords(info.interim)) return;
    final from = math.max(start, info.heardTo);
    // Line times are rough: the last second may well be in the last line.
    final after = info.heardTo < 0 ? from : from + 1;
    if (after >= info.sentTo) return;
    if (!speech.spans.any((s) => s.$1 < info.sentTo && s.$2 > after)) return;
    _addGap(from, info.sentTo);
  }

  /// Whether interim text holds words, not only the "…" on-device
  /// recognition shows while someone speaks.
  static bool _hasWords(String text) =>
      RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(text);

  Future<void> _open() async {
    _connecting = true;
    _renewPending = false;
    final c = _connect();
    final info = _of(c);
    c.onFinal = (list) {
      if (info.abandoned) return;
      final off = info.start ?? _clock;
      for (final s in list) {
        info.heardTo = math.max(info.heardTo, s.end + off);
        if (s.text.trim().isEmpty) continue;
        if (!_keep(s.text, s.start + off, s.end + off)) continue;
        final line = s.copyWith(
          text: s.text.trim(),
          start: s.start + off,
          end: s.end + off,
        );
        lines.add(line);
        info.placed[s] = line;
      }
      info
        ..heardAny = true
        ..finalTo = info.sentTo
        ..speechAfterHeard = -1
        ..interim = ''
        ..interimTranslation = ''
        ..interimAt = -1;
      if (_conn == c) {
        interim = '';
        interimTranslation = '';
        _failures = 0;
        _stalls = 0;
      }
      notifyListeners();
    };
    c.onTranslation = (source, text) {
      if (info.abandoned) return;
      final before = info.placed[source];
      if (before == null) return; // dropped as made up from silence
      final i = lines.lastIndexOf(before);
      if (i < 0) return;
      lines[i] = info.placed[source] = before.copyWith(
        translation: text.trim(),
      );
      notifyListeners();
    };
    c.onInterimTranslation = (text) {
      if (info.abandoned) return;
      info.interimTranslation = text;
      if (_conn == c) interimTranslation = text;
    };
    c.onInterim = (text) {
      if (info.abandoned) return;
      info
        ..heardAny = true
        ..speechAfterHeard = -1;
      if (info.interim.isEmpty && text.trim().isNotEmpty) {
        info.interimAt = info.sentTo;
      }
      info.interim = text;
      if (_conn == c) {
        interim = text;
        _failures = 0;
        if (text.trim().isNotEmpty) _stalls = 0;
      }
      notifyListeners();
    };
    c.onGoAway = () {
      if (_conn == c && !_finished) _rotate(c);
    };
    try {
      await c.open().timeout(const Duration(seconds: 15));
      if (_finished) {
        c.close();
        return;
      }
      _conn = c;
      connected = true;
      error = null;
      notifyListeners();
      // Audio that waited while connecting goes first, in order.
      final waiting = List.of(_pending);
      _pending.clear();
      for (final (at, b, db) in waiting) {
        _sendNow(c, at, b, db);
      }
      unawaited(c.done.whenComplete(() => _closed(c)));
    } catch (e) {
      debugPrint('live: connect failed: $e');
      c.close();
      _info.remove(c);
      _failed('$e');
    } finally {
      _connecting = false;
    }
    // Made before a renewal was asked for: replaced at once.
    if (_renewPending && _conn == c) {
      _renewPending = false;
      _rotate(c);
    }
  }

  void _failed(String why) {
    _failures++;
    error = why;
    connected = false;
    // 2 s, 4 s, 8 s ... up to 30 s between attempts.
    final wait = Duration(seconds: (1 << _failures.clamp(1, 5)).clamp(2, 30));
    _retryAt = DateTime.now().add(wait);
    notifyListeners();
  }

  /// A connection ended: by our asking (rotation, finish) or by itself.
  void _closed(LiveConnection c) {
    final info = _info[c];
    if (info == null) return; // already handled
    if (info.ending) {
      if (c.cut) _gapForCut(info);
      // Words still being heard when it ended are kept as a line.
      final text = info.interim.trim();
      final off = info.interimAt >= 0 ? info.interimAt : info.sentTo;
      if (_hasWords(text) &&
          !info.abandoned &&
          _keep(text, (off - 2).clamp(info.start ?? 0, off), info.sentTo)) {
        lines.add(
          Segment(
            speaker: 'A',
            text: text,
            start: (off - 2).clamp(info.start ?? 0, off),
            end: info.sentTo,
            translation: _hasWords(info.interimTranslation)
                ? info.interimTranslation.trim()
                : null,
          ),
        );
        info.interim = '';
        notifyListeners();
      }
    }
    if (_conn != c) {
      _info.remove(c);
      return;
    }
    // Dropped by the server or the network.
    _conn = null;
    connected = false;
    interim = interimTranslation = '';
    reconnects++;
    _gapForUnheard(info);
    _info.remove(c);
    if (_finished) {
      notifyListeners();
      return;
    }
    if (!info.heardAny && info.age.elapsed.inSeconds < 30) {
      // Opened, then closed without a word: count it as a failed attempt
      // so a refused key or a used-up quota shows as offline.
      _failed('closed');
    } else {
      _retryAt = DateTime.now().add(const Duration(seconds: 2));
      notifyListeners();
    }
  }

  /// The connection is open but has not answered for [stuckSec] seconds of
  /// speech (longer after each such replacement): its audio since the last
  /// line becomes a gap and a new connection takes over at once.
  void _stuck(LiveConnection c) {
    final info = _of(c);
    debugPrint(
      'live: no answer for ${_stuckAfter.round()}s of sound, reconnecting',
    );
    _gapForUnheard(info);
    info
      ..abandoned = true
      ..ending = true;
    _conn = null;
    connected = false;
    interim = interimTranslation = '';
    reconnects++;
    _stalls++;
    c.close();
    // Not a failure: the socket was open, so the key and network work. The
    // next connection opens at once instead of after a growing wait, and
    // the screen says "reconnecting", not "offline". If the network is
    // really gone, opening fails and is counted as usual.
    _retryAt = DateTime.fromMillisecondsSinceEpoch(0);
    notifyListeners();
    if (!_connecting) _open();
  }

  /// Ends the current session before the provider's limit and opens the next
  /// one; audio in between waits in the queue.
  void _rotate(LiveConnection old) {
    if (_conn != old) return;
    _of(old).ending = true;
    _conn = null;
    connected = false;
    interim = interimTranslation = '';
    unawaited(old.end());
    if (!_connecting) _open();
  }

  /// Set when [renew] is asked while a connection is being opened.
  bool _renewPending = false;

  /// Ends the current session and opens a new one at once, made again by
  /// the connection maker: used when the spoken language was switched.
  /// Words already sent still come back from the old session.
  void renew() {
    if (_finished) return;
    final c = _conn;
    if (c != null) {
      _rotate(c);
    } else if (_connecting) {
      _renewPending = true;
    }
  }

  /// Sends what is left, waits for the last words, then closes. Audio still
  /// waiting for a connection becomes a gap.
  Future<void> finish() async {
    if (_frame.isNotEmpty) {
      final b = _frame.takeBytes();
      final c = _conn;
      final db = pcmDb(b);
      final lifted = gain.apply(b);
      if (c != null && connected) {
        _sendNow(c, _frameAt, lifted, db);
      } else {
        _pending.add((_frameAt, lifted, db));
      }
    }
    _finished = true;
    for (final (t, b, _) in _pending) {
      _addGap(t, t + b.length / (liveSampleRate * 2));
    }
    _pending.clear();
    final c = _conn;
    _conn = null;
    connected = false;
    if (c != null) {
      _of(c).ending = true;
    }
    // A session ended just before (rotation, language switch) may still be
    // giving back its last words: waited for too.
    await Future.wait([
      for (final o in _info.keys.toList())
        () async {
          try {
            await (o == c ? o.end() : o.done).timeout(
              const Duration(seconds: 8),
            );
          } catch (e) {
            debugPrint('live: a session did not end cleanly: $e');
            o.cut = true;
            o.close();
          }
          _closed(o);
        }(),
    ]);
    lines.sort((a, b) => a.start.compareTo(b.start));
    notifyListeners();
  }

  @visibleForTesting
  void debugRetryNow() => _retryAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Stops without waiting for anything (the recording was discarded).
  void cancel() {
    _finished = true;
    _conn?.close();
    _conn = null;
  }
}

/// Shared socket handling for the three providers.
abstract class _SocketConnection extends LiveConnection {
  WebSocket? _ws;
  final _done = Completer<void>();
  final _ready = Completer<void>();
  bool _closed = false;
  bool _ending = false;
  Timer? _keepAlive;
  final Stopwatch _sinceSend = Stopwatch();

  /// Sent while no audio flows (the meeting is paused, the microphone is
  /// being opened again) so the server does not close an idle session.
  void keepAlive() {}

  @override
  Future<void> get done => _done.future;

  Uri get url;
  Map<String, dynamic> get headers => const {};

  /// First message(s) after the socket opens.
  void hello(WebSocket ws);

  /// Whether this provider says it is ready before audio may be sent;
  /// otherwise audio follows the hello at once.
  bool get waitsForReady => true;

  void handle(Map<String, dynamic> msg);

  void ready() {
    if (!_ready.isCompleted) _ready.complete();
  }

  /// The server took the connection but ended it before it was ready.
  void refused() {}

  void fail(Object e) {
    if (_ending) cut = true;
    if (!_ready.isCompleted) {
      refused();
      _ready.completeError(e);
    }
    close();
  }

  @override
  Future<void> open() async {
    final ws = await WebSocket.connect(url.toString(), headers: headers);
    if (_closed) {
      // Given up on (it took too long) while still connecting.
      unawaited(ws.close());
      throw StateError('closed');
    }
    // A ping unanswered within this time closes the socket, so a network
    // that silently went away is noticed and the connection replaced.
    ws.pingInterval = const Duration(seconds: 10);
    _ws = ws;
    _sinceSend.start();
    _keepAlive = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_sinceSend.elapsed.inSeconds >= 5) keepAlive();
    });
    ws.listen(
      (data) {
        try {
          final text = data is String ? data : utf8.decode(data as List<int>);
          final msg = jsonDecode(text);
          if (msg is Map<String, dynamic>) handle(msg);
        } catch (e) {
          debugPrint('live: bad message: $e');
        }
      },
      onError: (Object e) => fail(e),
      onDone: () {
        // Lost while ending, not closed by the server after its last words.
        if (_ending &&
            !_closed &&
            ws.closeCode == WebSocketStatus.abnormalClosure) {
          cut = true;
        }
        if (!_ready.isCompleted) {
          if (!_closed) refused();
          _ready.completeError(
            'closed ${ws.closeCode ?? ''} ${ws.closeReason ?? ''}'.trim(),
          );
        }
        if (!_done.isCompleted) _done.complete();
      },
      cancelOnError: true,
    );
    hello(ws);
    if (!waitsForReady) ready();
    await _ready.future;
  }

  void sendText(String s) {
    try {
      _ws?.add(s);
      _sinceSend.reset();
    } catch (_) {}
  }

  void sendBytes(Uint8List b) {
    try {
      _ws?.add(b);
      _sinceSend.reset();
    } catch (_) {}
  }

  /// Sends the provider's end-of-audio message.
  void sayEnd();

  @override
  Future<void> end() async {
    _ending = true;
    sayEnd();
    await done.timeout(const Duration(seconds: 6), onTimeout: () => cut = true);
    close();
  }

  @override
  void close() {
    _closed = true;
    _keepAlive?.cancel();
    try {
      _ws?.close();
    } catch (_) {}
    if (!_done.isCompleted) _done.complete();
  }
}

/// Gemini Live API transcription (gemini-3.5-transcribe-live). No speaker
/// labels, so every line is "A" until the voices are grouped after the
/// meeting. Sessions last 10 minutes and are renewed before that.
class GeminiLive extends _SocketConnection {
  GeminiLive(this.apiKey, {this.language = 'auto', this.terms = const []});
  final String apiKey;
  final String language;
  final List<String> terms;

  /// The session was refused with terms in it: the next one goes without,
  /// so a list the service does not like never costs the live transcript.
  @visibleForTesting
  static bool termsRefused = false;
  static const model = 'gemini-3.5-transcribe-live';
  double _heard = 0; // seconds of audio sent
  double _lineStart = -1;

  @override
  double get maxSessionSec => 600;

  @override
  Uri get url => Uri.parse(
    'wss://generativelanguage.googleapis.com/ws/'
    'google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent'
    '?key=${Uri.encodeQueryComponent(apiKey)}',
  );

  /// First message: the model, the languages and the terms to listen for.
  @visibleForTesting
  Map<String, dynamic> get config => {
    'setup': {
      'model': 'models/$model',
      'generationConfig': {
        'responseModalities': ['TEXT'],
      },
      'inputAudioTranscription': {
        // One language, every language of a mix, or none for auto.
        'languageCodes': [
          for (final c in spokenParts(language)) languageOf(c)!.geminiLive,
        ],
        if (terms.isNotEmpty && !termsRefused)
          'customVocabulary': terms.take(100).toList(),
      },
    },
  };

  @override
  void hello(WebSocket ws) => sendText(jsonEncode(config));

  @override
  void refused() {
    if (terms.isNotEmpty) termsRefused = true;
  }

  @override
  void send(Uint8List pcm) {
    _heard += pcm.length / (liveSampleRate * 2);
    sendText(
      jsonEncode({
        'realtimeInput': {
          'audio': {
            'data': base64Encode(pcm),
            'mimeType': 'audio/pcm;rate=$liveSampleRate',
          },
        },
      }),
    );
  }

  @override
  void handle(Map<String, dynamic> msg) {
    if (msg.containsKey('setupComplete')) ready();
    if (msg['error'] != null) fail(msg['error']);
    // The server will close this connection soon (about every 10 minutes).
    if (msg['goAway'] != null) onGoAway?.call();
    final c = msg['serverContent'];
    if (c is! Map) return;
    final interim = c['interimInputTranscription'];
    if (interim is Map && '${interim['text'] ?? ''}'.trim().isNotEmpty) {
      if (_lineStart < 0) _lineStart = (_heard - 2).clamp(0, _heard);
      onInterim?.call('${interim['text']}');
    }
    final fin = c['inputTranscription'];
    if (fin is Map) {
      final text = '${fin['text'] ?? ''}'.trim();
      if (text.isEmpty) return;
      // Only utterance-level timing: from the first words heard to now,
      // less the usual delay of a final result.
      final end = (_heard - 0.8).clamp(0.0, _heard);
      final start = _lineStart >= 0 ? _lineStart : (end - 3).clamp(0.0, end);
      _lineStart = -1;
      onFinal?.call([
        Segment(
          speaker: 'A',
          text: text,
          start: start,
          end: end < start ? start : end,
        ),
      ]);
    }
  }

  @override
  void sayEnd() => sendText(
    jsonEncode({
      'realtimeInput': {'audioStreamEnd': true},
    }),
  );
}

/// AssemblyAI streaming v3 with speaker labels (STT-3.7 realtime).
class AssemblyAiLive extends _SocketConnection {
  AssemblyAiLive(this.apiKey, {this.language = 'auto', this.terms = const []});
  final String apiKey;
  final String language;
  final List<String> terms;

  /// The service answered the terms with an error: the next session goes
  /// without them.
  @visibleForTesting
  static bool termsRefused = false;

  /// Names and terms to listen for, sent once the session is open (in the
  /// address they could make it too long); null when there are none.
  @visibleForTesting
  Map<String, dynamic>? get termsMessage => terms.isEmpty || termsRefused
      ? null
      : {
          'type': 'UpdateConfiguration',
          // More than 100 is an error.
          'keyterms_prompt': [
            for (final t in terms)
              if (t.length <= 50) t,
          ].take(100).toList(),
        };
  bool _termsSent = false;

  /// Meeting languages the live model can be told to expect (checked
  /// 22/12/2026).
  static const _steerable = {
    'vi', 'ja', 'en', 'ko', 'zh', 'de', 'es', 'pt', 'fr', 'it', 'ru', //
    'nl', 'tr', 'sv', 'hi', 'ar', 'fa', 'he',
  };

  /// The chosen languages, so unclear speech is not written in another
  /// one; none when auto, or when the model does not know one of them.
  List<String> get _languages {
    final parts = spokenParts(language);
    return parts.every(_steerable.contains) ? parts : const [];
  }

  final Map<int, int> _turns = {}; // turn_order -> index in _sent

  /// Streaming sessions end after 3 hours.
  @override
  double get maxSessionSec => 3 * 3600;

  @override
  Uri get url => Uri.parse(
    'wss://streaming.assemblyai.com/v3/ws?sample_rate=$liveSampleRate'
    '&encoding=pcm_s16le&speech_model=assemblyai-stt-3-7-realtime'
    '&speaker_labels=true&format_turns=true'
    '${_languages.isEmpty ? '' : '&language_codes=${Uri.encodeQueryComponent(jsonEncode(_languages))}'}',
  );

  @override
  Map<String, dynamic> get headers => {'Authorization': apiKey};

  @override
  void hello(WebSocket ws) {}

  @override
  void send(Uint8List pcm) => sendBytes(pcm);

  @override
  void handle(Map<String, dynamic> msg) {
    final type = msg['type'];
    if (type == 'Begin') {
      if (termsMessage case final m?) {
        sendText(jsonEncode(m));
        _termsSent = true;
      }
      ready();
    }
    if (type == 'Termination') close();
    if (msg['error'] != null) {
      // Before any words came back: the terms may be what it refused.
      if (_termsSent && _turns.isEmpty) termsRefused = true;
      fail(msg['error']);
    }
    if (type != 'Turn') return;
    final text = '${msg['transcript'] ?? ''}'.trim();
    final endOfTurn = msg['end_of_turn'] == true;
    final formatted = msg['turn_is_formatted'] == true;
    if (!endOfTurn || !formatted) {
      onInterim?.call(text);
      return;
    }
    final order = (msg['turn_order'] as num?)?.toInt() ?? -1;
    if (_turns.containsKey(order)) return;
    _turns[order] = 1;
    final words = (msg['words'] as List?) ?? const [];
    double ms(Object? v) => ((v as num?) ?? 0).toDouble() / 1000;
    final start = words.isEmpty ? 0.0 : ms((words.first as Map)['start']);
    final end = words.isEmpty ? start : ms((words.last as Map)['end']);
    var speaker = '${msg['speaker_label'] ?? 'A'}';
    if (speaker == 'PENDING' || speaker.isEmpty) speaker = 'A';
    onFinal?.call([
      Segment(speaker: speaker, text: text, start: start, end: end),
    ]);
  }

  @override
  void sayEnd() => sendText(jsonEncode({'type': 'Terminate'}));
}

/// One line of a [SonioxLive] stream and its translation, which arrives in
/// pieces of its own, after the words.
class _SonioxLine {
  _SonioxLine(this.speaker, this.lang, this.start);
  final String speaker;
  String lang;
  final double start;
  double end = 0;
  final StringBuffer text = StringBuffer();
  final StringBuffer translation = StringBuffer();

  /// Words arrived that were not translated yet.
  bool waiting = false;

  /// The line as given to onFinal; null while it is still growing.
  Segment? given;

  bool get done => given != null;
}

/// Soniox real-time (stt-rt-v6): words with speakers, several languages
/// mixed in one sentence. With [translate], what is said in either of the
/// two languages of [language] also comes back in the other one.
class SonioxLive extends _SocketConnection {
  SonioxLive(
    this.apiKey, {
    this.language = 'auto',
    this.terms = const [],
    this.translate = false,
  });
  final String apiKey;
  final String language;
  final List<String> terms;
  final bool translate;

  /// The model answered that it cannot be held to the languages: the next
  /// connection only hints them.
  @visibleForTesting
  static bool strictRefused = false;
  _SonioxLine? _line;

  /// The latest lines, oldest first, whose translation may still come.
  final List<_SonioxLine> _recent = [];

  /// The line the translation arriving now belongs to.
  _SonioxLine? _target;
  final Map<String, String> _labels = {};

  /// A stream lasts at most 300 minutes.
  @override
  double get maxSessionSec => 290 * 60;

  /// Soniox closes a stream that gets nothing for 20 seconds.
  @override
  void keepAlive() => sendText(jsonEncode({'type': 'keepalive'}));

  @override
  Uri get url => Uri.parse('wss://stt-rt.soniox.com/transcribe-websocket');

  @override
  Map<String, dynamic> get headers => {'Authorization': 'Bearer $apiKey'};

  @override
  bool get waitsForReady => false;

  /// The two languages translated into each other, or nothing.
  List<String> get _pair {
    final parts = spokenParts(language);
    return translate && parts.length == 2 ? parts : const [];
  }

  /// First message: the key, the sound format and the languages.
  @visibleForTesting
  Map<String, dynamic> get config => {
    'api_key': apiKey,
    'model': 'stt-rt-v6',
    'audio_format': 'pcm_s16le',
    'sample_rate': liveSampleRate,
    'num_channels': 1,
    // The chosen language or mix; auto lets Soniox detect any.
    // Strict: unclear speech is not written in any other language.
    if (spokenParts(language).isNotEmpty) ...{
      'language_hints': spokenParts(language),
      // Not while translating: a third language is then written as it is
      // instead of being forced into one of the two.
      if (!strictRefused && !translate) 'language_hints_strict': true,
    },
    if (_pair case [final a, final b])
      'translation': {'type': 'two_way', 'language_a': a, 'language_b': b},
    'enable_speaker_diarization': true,
    'enable_language_identification': true,
    'enable_endpoint_detection': true,
    if (terms.isNotEmpty) 'context': {'terms': terms.take(100).toList()},
  };

  @override
  void hello(WebSocket ws) => sendText(jsonEncode(config));

  @override
  void send(Uint8List pcm) => sendBytes(pcm);

  String _label(String raw) => _labels.putIfAbsent(
    raw,
    () => String.fromCharCode(65 + _labels.length % 26),
  );

  void _flush() {
    final line = _line;
    _line = null;
    if (line == null) return;
    final text = line.text.toString().trim();
    if (text.isEmpty) {
      _recent.remove(line);
      return;
    }
    final translated = line.translation.toString().trim();
    final given = line.given = Segment(
      speaker: line.speaker,
      text: text,
      start: line.start,
      end: line.end,
      translation: translated.isEmpty ? null : translated,
      lang: line.lang.isEmpty ? null : line.lang,
    );
    onFinal?.call([given]);
  }

  /// Adds a final word to the line being heard, or starts the next line.
  void _addWord(Map<dynamic, dynamic> t, String text) {
    final speaker = t['speaker'] == null ? 'A' : _label('${t['speaker']}');
    // A mark or a space alone does not say which language is spoken.
    final lang = _pair.isEmpty || !_hasLetter(text)
        ? ''
        : '${t['language'] ?? ''}';
    final start = ((t['start_ms'] as num?) ?? 0) / 1000;
    final end = ((t['end_ms'] as num?) ?? 0) / 1000;
    if (_line case final l?
        when speaker != l.speaker ||
            start - l.end > 1.5 ||
            (lang.isNotEmpty && l.lang.isNotEmpty && lang != l.lang)) {
      _flush();
    }
    final line = _line ??= _begin(_SonioxLine(speaker, lang, start));
    if (line.lang.isEmpty) line.lang = lang;
    line.text.write(text);
    line.end = end;
    if (t['translation_status'] == 'original') line.waiting = true;
    _target = null;
  }

  _SonioxLine _begin(_SonioxLine line) {
    if (_pair.isNotEmpty) {
      _recent.add(line);
      if (_recent.length > 12) _recent.removeAt(0);
    }
    return line;
  }

  /// Adds a final piece of translation to the line it was made from.
  /// Soniox sends no times with it, only the language it came from: it
  /// belongs to the oldest line in that language still waiting for one.
  void _addTranslation(Map<dynamic, dynamic> t, String text) {
    final from = '${t['source_language'] ?? ''}';
    final speaker = t['speaker'] == null ? null : _label('${t['speaker']}');
    bool fits(_SonioxLine l) =>
        (from.isEmpty || l.lang.isEmpty || l.lang == from) &&
        (speaker == null || l.speaker == speaker);
    var line = _target;
    if (line != null && (!fits(line) || _sentencesDone(line))) line = null;
    if (line == null) {
      // A line passed over long ago is not coming any more.
      final now = _recent.isEmpty ? 0.0 : _recent.last.end;
      for (final l in _recent) {
        if (now - l.end > 10) l.waiting = false;
      }
      line =
          _recent.where((l) => l.waiting && fits(l)).firstOrNull ??
          _target ??
          _recent.where(fits).lastOrNull ??
          _recent.lastOrNull;
    }
    if (line == null) return;
    _target = line;
    line
      ..waiting = false
      ..translation.write(text);
    if (line.given case final given?) {
      onTranslation?.call(given, line.translation.toString());
    }
  }

  /// Whether a finished line has as many translated sentences as spoken
  /// ones while a later line waits: what comes next is for that one.
  bool _sentencesDone(_SonioxLine l) {
    if (!l.done || !_recent.any((x) => x != l && x.waiting)) return false;
    final spoken = _sentenceEnd.allMatches('${l.text}').length;
    final translated = _sentenceEnd.allMatches('${l.translation}').length;
    return translated > 0 && translated >= spoken;
  }

  static final _sentenceEnd = RegExp(r'[.!?。！？]+');
  static bool _hasLetter(String s) =>
      RegExp(r'\p{L}', unicode: true).hasMatch(s);

  @override
  void handle(Map<String, dynamic> msg) {
    if (msg['error_code'] != null || msg['error_message'] != null) {
      if ('${msg['error_message']}'.contains('language_hints_strict')) {
        strictRefused = true;
      }
      fail('${msg['error_code'] ?? ''} ${msg['error_message'] ?? ''}');
      return;
    }
    final interim = StringBuffer();
    final translated = StringBuffer();
    for (final t in (msg['tokens'] as List?) ?? const []) {
      if (t is! Map) continue;
      final text = '${t['text'] ?? ''}';
      final isTranslation = t['translation_status'] == 'translation';
      if (t['is_final'] != true) {
        (isTranslation ? translated : interim).write(text);
      } else if (text == '<end>' || text == '<fin>') {
        _flush();
      } else if (isTranslation) {
        _addTranslation(t, text);
      } else {
        _addWord(t, text);
      }
    }
    onInterimTranslation?.call('${_line?.translation ?? ''}$translated');
    onInterim?.call('${_line?.text ?? ''}$interim');
    if (msg['finished'] == true) {
      _flush();
      close();
    }
  }

  @override
  void sayEnd() => sendText('');
}
