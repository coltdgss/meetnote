import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../edition.dart';
import '../models.dart';
import '../settings.dart';
import 'account.dart' show Account;
import 'live_gain.dart';
import 'speech_gate.dart';
import 'wav_writer.dart';
import '../languages.dart';
import '../l10n.dart';
import 'keep_meaning.dart' show lostNumbers, writtenIn;
import 'line_breaks.dart';
import 'local_speech.dart';

/// Live transcription providers the user can pick in Settings.
const liveProviders = ['gemini', 'assemblyai', 'soniox', 'local'];

/// Whether the provider labels who is speaking while it transcribes.
/// On-device recognition does not: voices are told apart after the meeting.
bool liveHasSpeakers(String provider) =>
    provider != 'gemini' && provider != 'local';

/// List price of one hour of live transcription, USD (checked 06/12/2026).
/// Gemini is billed by tokens; this is a rough figure for one hour of audio.
/// [translated]: Soniox translates while it hears.
double livePerHour(String provider, {bool translated = false}) =>
    switch (provider) {
      'assemblyai' => 0.30,
      'soniox' => translated ? 0.18 : 0.12,
      'local' => 0,
      _ => 0.70,
    };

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

/// A new connection to [provider] with the user's key.
LiveConnection liveConnectionFor(
  String provider,
  String key, {
  String language = 'auto',
  List<String> terms = const [],
}) => switch (provider) {
  'assemblyai' => AssemblyAiLive(key, language: language, terms: terms),
  'soniox' => SonioxLive(key, language: language, terms: terms),
  'local' => LocalLive(language, terms: terms),
  _ => GeminiLive(key, language: language, terms: terms),
};

/// The service will not hear this meeting (any longer): no minutes left, no
/// plan. Trying again would not help, so the device goes on at once.
class LiveRefused implements Exception {
  const LiveRefused(this.why);
  final String why;
  @override
  String toString() => why;
}

/// What live transcription is doing with the words not shown yet.
enum LiveWork {
  /// Nobody speaks and nothing waits.
  idle,

  /// Someone speaks; the words come when the sentence ends.
  listening,

  /// The sentence has ended and is being turned into text.
  writing,
}

/// Whether the device takes over while [provider] cannot be reached, in a
/// meeting that began with it. The one place that decides this: a meeting
/// that began on the device never goes online by itself. The commercial
/// edition always does it, the same way in every plan that hears online.
bool deviceStandsIn(Settings s, String provider) =>
    provider != 'local' && (isPlayEdition || s.offlineLocal);

/// Whether the user may have a part the device heard in [m] transcribed by
/// the service the meeting began with. In the commercial edition the plan of
/// today decides.
bool canHearOnline(Settings s, Meeting m) {
  final p = m.liveStt;
  return p != null &&
      p != 'local' &&
      m.deviceSpans.isNotEmpty &&
      (isPlayEdition
          ? Account.instance.hasOnline
          : s.hasKey(Settings.keyFor(p)));
}

/// Whether the middle of [line] lies in one of [spans].
bool inSpans(List<MicGap> spans, Segment line) {
  final mid = (line.start + line.end) / 2;
  return spans.any((g) => mid >= g.start && mid <= g.end);
}

/// One connection to a live transcription service. Opened, fed audio,
/// then ended; [LiveTranscriber] handles reconnecting and the audio clock.
abstract class LiveConnection {
  /// Called with final lines (times relative to this connection's first
  /// audio) and the text still being heard.
  void Function(List<Segment> lines)? onFinal;
  void Function(String interim)? onInterim;

  /// Called with words of a translation that came after the final line they
  /// belong to: the last one given to [onFinal].
  void Function(String text)? onLateTranslation;

  /// Whether lines come with their translation, made while they are heard.
  bool get translates => false;

  /// The translation so far of the words last given to [onInterim].
  String get interimTranslation => '';

  /// Who says the words last given to [onInterim]; empty when not known.
  String get interimSpeaker => '';

  /// Whether [translation] is in the language [text] was said in: the
  /// service took one language for the other and translated it back.
  bool wrongWay(String text, String translation) => false;

  /// Seconds of speech without any answer after which this service counts
  /// as stuck.
  double get stallSec => LiveTranscriber.stuckSec;

  /// Whether sound it had not answered when it was lost may be sent again
  /// to the next connection. Needs a service that gives exact times.
  bool get canReplay => false;

  /// Tells the service who has spoken so far: [voices] are short pieces of
  /// sound with the label of who speaks in them, sent before anything else
  /// so that the same people keep their labels in this connection. [taken]
  /// are all labels used so far: nobody new gets one of them. A service that
  /// labels nobody, or gives no exact times, does nothing.
  void introduce(List<(String, Uint8List)> voices, Set<String> taken) {}

  /// Whether [introduce] works, and voices are worth keeping for it.
  bool get knowsVoices => false;

  /// Whether [translation] of a line in [lang] lost something it must have.
  bool doubtful(String text, String? lang, String translation) => false;

  /// Called when on-device recognition starts to hear, to write or to rest.
  /// Services on the network do not say; see [LiveTranscriber.work].
  void Function(LiveWork work)? onWork;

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

  /// Whether the words of [onInterim] always come again in a final line.
  /// They are then only shown, never kept: sound that was cut off is heard
  /// again after the meeting instead.
  bool get interimIsDraft => false;
}

/// What the transcriber knows about one connection. Times are seconds of
/// the recording.
class _ConnInfo {
  bool device = false; // hears on the device in place of the service
  double? start; // first audio sent
  double sentTo = 0; // end of the last audio sent
  double finalTo = -1; // audio sent when the last final line arrived
  double heardTo = -1; // end of the last final line
  double speechAfterHeard = -1; // first loud audio since the last result
  double lastSpeech = -1; // last loud audio sent
  double interimAt = -1; // audio sent when the current interim began
  String interim = '';
  Segment? lastLine; // the last final line, as it is in the transcript
  LiveWork? work; // what the recogniser says it does; null: it does not say
  bool heardAny = false;
  bool ending = false; // asked to end (rotation or finish)
  double caughtUp = -1; // clock when the sound that had waited was sent

  /// Sound sent and not answered yet, to send again if this one is lost.
  final List<(double, Uint8List, double)> sent = [];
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
  LiveTranscriber(this.provider, this._connect, {this.languages, this.standIn});

  final String provider;

  /// Makes a connection that hears on the device, for while [provider]
  /// cannot be reached; null: that sound is transcribed after the meeting.
  final LiveConnection Function()? standIn;

  /// Seconds without the service before the device takes over. A shorter
  /// loss only delays the words: the sound waits and is sent afterwards.
  static const standInSec = 10.0;

  /// Seconds the service must have been there again before it takes back
  /// over, so that a network that comes and goes does not switch each time.
  static const stableSec = 10.0;

  /// Why the service will not hear the rest of the meeting; null: it does.
  String? get refused => _refused;
  String? _refused;

  /// Whether the device hears now, in place of the service.
  bool get onDevice => _info[_conn]?.device ?? false;

  final List<MicGap> _spans = [];

  /// Parts of the recording heard on the device in place of the service.
  List<MicGap> get deviceSpans => [
    ..._spans,
    if (_info[_conn] case _ConnInfo(device: true, :final start?, :final sentTo))
      MicGap(start: start, end: sentTo, reason: 'on_device'),
  ];

  /// Whether [line] was heard on the device in place of the service.
  bool heardOnDevice(Segment line) => inSpans(deviceSpans, line);

  LiveConnection? _ready; // the service, back but not used yet
  double _readyAt = 0;
  double? _downSince; // clock when the service was lost
  int _quiet = 0; // frames without speech in a row
  int _language = 0; // changes with each [renew]
  bool _deviceOpening = false;

  /// No pack for the language, or it failed: not tried again.
  bool _deviceBroken = false;

  /// The languages spoken in the meeting, which decide where long lines are
  /// broken; asked each time, as they can change while recording.
  final List<String> Function()? languages;
  final LiveConnection Function() _connect;

  /// Final lines so far, times in seconds from the start of the recording.
  final List<Segment> lines = [];

  /// Words heard but not final yet.
  String interim = '';

  /// Whether the service translates each line itself while it hears it.
  bool translates = false;

  /// The translation so far of [interim], when it does.
  String get interimTranslation => switch (_conn) {
    final c? when interim.trim().isNotEmpty => switch (c.interimTranslation
        .trim()) {
      final tr when c.wrongWay(interim, tr) => '',
      final tr => tr,
    },
    _ => '',
  };

  /// Who says [interim]; empty when the service does not tell yet.
  String get interimSpeaker =>
      interim.trim().isEmpty ? '' : _conn?.interimSpeaker ?? '';

  /// Lines whose translation was dropped because it was in the language
  /// they were said in.
  final Set<Segment> _untranslated = Set.identity();

  /// Those lines, once: to be translated another way.
  List<Segment> takeUntranslated() {
    final out = _untranslated.toList();
    _untranslated.clear();
    return out;
  }

  /// [interim] in lines, as it will be broken once it is final.
  List<String> get interimLines => interim.trim().isEmpty
      ? const []
      : linesOf(interim.trim(), languages?.call() ?? const []);

  /// What is going on with the words not shown yet: read from the
  /// recogniser itself, or for a service that does not say, from speech it
  /// was sent and has not answered. Idle while there is no connection.
  LiveWork get work {
    final info = _info[_conn];
    if (info == null || !connected || _finished) return LiveWork.idle;
    if (info.work case final w?) return w;
    final spoke = info.lastSpeech >= 0 && _clock - info.lastSpeech < _answerSec;
    return spoke && (info.speechAfterHeard >= 0 || _hasWords(info.interim))
        ? LiveWork.listening
        : LiveWork.idle;
  }

  /// Seconds after the last speech within which a service on the network is
  /// still expected to answer.
  static const _answerSec = 6.0;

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

  /// Longer where the device takes over: it needs a moment to load.
  double get _waitSec =>
      standIn != null && !_deviceBroken ? _maxPendingSec * 2 : _maxPendingSec;

  /// Peak level (dBFS) above which a frame counts as someone speaking.
  static const speechDb = -40.0;

  /// Seconds of speech with no answer at all before a connection counts as
  /// stuck and is replaced.
  static const stuckSec = 40.0;

  /// Longest wait before a connection counts as stuck.
  static const maxStuckSec = 300.0;

  double _stuckAfter(LiveConnection c) =>
      math.min(maxStuckSec, c.stallSec * (1 << _stalls.clamp(0, 4)));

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
    _quiet = db < speechDb ? _quiet + 1 : 0;
    final c = _conn;
    if (c != null && connected) {
      final info = _of(c);
      if (info.device) {
        if (_ready != null && _mayReturn(at)) {
          _return(c);
          _sendNow(_conn!, at, chunk, db);
          return;
        }
        _sendNow(c, at, chunk, db);
        if (_ready == null &&
            !_connecting &&
            DateTime.now().isAfter(_retryAt)) {
          _open();
        }
        return;
      }
      _sendNow(c, at, chunk, db);
      if (at - math.max(info.caughtUp, 0) >= stableSec) _downSince = null;
      final max = c.maxSessionSec;
      // Open for a minute without trouble: the key and network are fine.
      if (info.age.elapsed.inSeconds >= 60) _failures = 0;
      if (max > 0 &&
          (info.sentTo - (info.start ?? at) >= max - 20 ||
              info.age.elapsed.inSeconds >= max - 20)) {
        _rotate(c);
      } else if (c.canStall &&
          info.speechAfterHeard >= 0 &&
          // Sound that had waited goes out at once: its answer takes time.
          info.sentTo - math.max(info.speechAfterHeard, info.caughtUp) >=
              _stuckAfter(c)) {
        _stuck(c);
      }
      return;
    }
    _pending.add((at, chunk, db));
    _downSince ??= at;
    if (standIn != null &&
        (_refused != null || at - _downSince! >= standInSec)) {
      _openDevice();
    }
    // Too much waiting: give up on the oldest audio and remember the gap.
    while (_pending.isNotEmpty && at - _pending.first.$1 > _waitSec) {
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
    if (c.canReplay) {
      info.sent.add((at, chunk, db));
      if (at - info.sent.first.$1 > _maxPendingSec) info.sent.removeAt(0);
    }
    c.send(chunk);
  }

  /// Puts the sound [info]'s connection was lost with back in the queue, so
  /// its words still come live. What is older becomes a gap.
  void _lost(LiveConnection c, _ConnInfo info) {
    final start = info.start;
    if (!c.canReplay || _finished || start == null) {
      _gapForUnheard(info);
      return;
    }
    if (info.sent.isEmpty) return; // all of it was answered
    final from = math.max(start, info.heardTo);
    if (info.lastSpeech < from) return; // nobody spoke since
    final again = [
      for (final f in info.sent)
        if (f.$1 + .05 >= from) f,
    ];
    if (again.isEmpty) return;
    if (again.first.$1 - from > 0.2) _addGap(from, again.first.$1);
    _pending.insertAll(0, again);
    info.sent.clear();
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

  /// Whether interim text holds words, not only punctuation.
  static bool _hasWords(String text) =>
      RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(text);

  /// The connection used gave an answer: the network and the key work,
  /// unless it was the device that answered.
  void _answered(_ConnInfo info) {
    if (info.device) return;
    _failures = 0;
    _downSince = null;
  }

  void _wire(LiveConnection c, _ConnInfo info) {
    c.onFinal = (list) {
      if (info.abandoned) return;
      final off = info.start ?? _clock;
      for (final s in list) {
        if (c.knowsVoices) {
          _keepVoice(
            info,
            Segment(
              speaker: s.speaker,
              text: '',
              start: s.start + off,
              end: s.end + off,
            ),
          );
        }
        info.heardTo = math.max(info.heardTo, s.end + off);
        info.lastLine = null;
        if (s.text.trim().isEmpty) continue;
        if (!_keep(s.text, s.start + off, s.end + off)) continue;
        // The device breaks its own lines, by the pauses it heard. A line
        // with its translation stays whole, or the two would not match.
        final parts = provider == 'local' || info.device || c.translates
            ? [(s.start, s.end, s.text.trim(), null)]
            : brokenLines(
                s.start,
                s.end,
                s.text.trim(),
                null,
                languages?.call() ?? const [],
              );
        for (final (a, b, text, _) in parts) {
          final wrong =
              s.translation != null && c.wrongWay(text, s.translation!);
          final tr = wrong ? null : s.translation;
          final line = Segment(
            // Its labels are not those of the service.
            speaker: info.device ? '?' : s.speaker,
            text: text,
            start: a + off,
            end: b + off,
            // Its language was the one mistaken: told again later.
            lang: wrong ? null : s.lang,
            translation: tr,
            translationDoubt: tr != null && c.doubtful(text, s.lang, tr),
          );
          lines.add(line);
          if (wrong) _untranslated.add(line);
          info.lastLine = wrong ? null : line;
        }
      }
      info
        ..sent.removeWhere((f) => f.$1 + .05 < info.heardTo)
        ..heardAny = true
        ..finalTo = info.sentTo
        ..speechAfterHeard = -1
        ..interim = ''
        ..interimAt = -1;
      if (_conn == c) {
        interim = '';
        _answered(info);
        _stalls = 0;
      }
      notifyListeners();
    };
    c.onLateTranslation = (text) {
      final last = info.lastLine;
      if (last == null) return;
      final i = lines.lastIndexWhere((l) => identical(l, last));
      if (i < 0) return;
      final tr = '${last.translation ?? ''}$text';
      if (tr.trim().isEmpty) return;
      if (c.wrongWay(last.text, tr)) {
        info.lastLine = null;
        final bare = Segment(
          speaker: last.speaker,
          text: last.text,
          start: last.start,
          end: last.end,
        );
        lines[i] = bare;
        _untranslated.add(bare);
        notifyListeners();
        return;
      }
      info.lastLine = lines[i] = last.withTranslation(
        last.translation == null ? tr.trimLeft() : tr,
        doubt: c.doubtful(last.text, last.lang, tr),
      );
      notifyListeners();
    };
    c.onWork = (work) {
      if (info.abandoned || info.work == work) return;
      info
        ..work = work
        ..heardAny = true
        ..speechAfterHeard = -1;
      if (_conn == c) _answered(info);
      notifyListeners();
    };
    c.onInterim = (text) {
      if (info.abandoned) return;
      info
        ..heardAny = true
        ..speechAfterHeard = -1;
      if (!c.interimIsDraft) {
        if (info.interim.isEmpty && text.trim().isNotEmpty) {
          info.interimAt = info.sentTo;
        }
        info.interim = text;
      }
      if (_conn == c) {
        interim = text;
        _answered(info);
        if (text.trim().isNotEmpty) _stalls = 0;
      }
      notifyListeners();
    };
    c.onGoAway = () {
      if (_conn == c && !_finished) _rotate(c);
    };
  }

  Future<void> _open() async {
    _connecting = true;
    _renewPending = false;
    final c = _connect();
    final info = _of(c);
    _wire(c, info);
    try {
      await c.open().timeout(const Duration(seconds: 15));
      if (_finished) {
        c.close();
        return;
      }
      unawaited(c.done.whenComplete(() => _closed(c)));
      if (onDevice) {
        // Back, but maybe not for long: see [_mayReturn].
        _ready = c;
        _readyAt = _clock;
      } else {
        _use(c, info);
      }
    } catch (e) {
      debugPrint('live: connect failed: $e');
      c.close();
      _info.remove(c);
      _failed('$e');
      if (e is LiveRefused) {
        _refused = e.why;
        // Not asked again, unless the language changes.
        _retryAt = DateTime.now().add(const Duration(days: 1));
        if (standIn != null && !onDevice) unawaited(_openDevice());
      }
    } finally {
      _connecting = false;
    }
    // Made before a renewal was asked for: replaced at once.
    if (_renewPending && _conn == c) {
      _renewPending = false;
      _rotate(c);
    } else if (_renewPending && _ready == c) {
      _renewPending = false;
      _dropReady();
    }
  }

  /// A few seconds of each speaker so far, by label: only in memory, and
  /// only for the service that hears the meeting anyway, so that somebody
  /// keeps the same label after the connection was opened again.
  final Map<String, Uint8List> _voices = {};

  static const _voiceMinSec = 1.5;
  static const _voiceMaxSec = 4.0;

  /// Keeps the sound of [line], just heard, if it tells more about the voice
  /// than what there is.
  void _keepVoice(_ConnInfo info, Segment line) {
    final had = _voices[line.speaker]?.length ?? 0;
    final most = (_voiceMaxSec * 10).round();
    if (had >= most * _frameBytes) return;
    // The edges may hold the neighbours' words.
    final frames = [
      for (final f in info.sent)
        if (f.$1 >= line.start + .1 && f.$1 + .1 <= line.end - .1) f.$2,
    ].take(most).toList();
    if (frames.length < _voiceMinSec * 10 ||
        frames.length * _frameBytes <= had) {
      return;
    }
    final all = BytesBuilder(copy: false);
    frames.forEach(all.add);
    _voices[line.speaker] = all.takeBytes();
  }

  /// Makes [c] the connection that hears.
  void _use(LiveConnection c, _ConnInfo info) {
    if (c.knowsVoices) {
      final taken = {
        for (final l in lines)
          if (l.speaker != '?') l.speaker,
      };
      // Whoever spoke last is the likeliest to go on.
      final recent = <String>{for (final l in lines.reversed) l.speaker};
      if (taken.isNotEmpty) {
        c.introduce(
          [
            for (final who in recent)
              if (_voices[who] case final v?) (who, v),
          ].take(6).toList(),
          taken,
        );
      }
    }
    _conn = c;
    translates = c.translates;
    connected = true;
    error = null;
    notifyListeners();
    // Audio that waited while connecting goes first, in order.
    final waiting = List.of(_pending);
    _pending.clear();
    for (final (at, b, db) in waiting) {
      _sendNow(c, at, b, db);
    }
    info.caughtUp = _clock;
  }

  /// Hears on the device while the service cannot be reached.
  Future<void> _openDevice() async {
    if (_deviceOpening || _deviceBroken || _finished) return;
    _deviceOpening = true;
    final asked = _language;
    final c = standIn!();
    final info = _of(c)..device = true;
    _wire(c, info);
    try {
      await c.open().timeout(const Duration(seconds: 20));
      if (_finished || _conn != null || asked != _language) {
        // The service came back first, or another language is spoken now.
        c.close();
        _info.remove(c);
        return;
      }
      unawaited(
        c.done
            .then((_) {}, onError: (Object _) {})
            .whenComplete(() => _closed(c)),
      );
      _use(c, info);
    } catch (e) {
      debugPrint('live: not heard on the device: $e');
      c.close();
      _info.remove(c);
      if (asked == _language) _deviceBroken = true;
    } finally {
      _deviceOpening = false;
    }
  }

  /// Whether to go back to the service now: it has been there for
  /// [stableSec], and nobody is in the middle of a sentence.
  bool _mayReturn(double at) {
    final since = at - _readyAt;
    return since >= stableSec && (_quiet >= 5 || since >= stableSec * 3);
  }

  void _return(LiveConnection device) {
    final c = _ready!;
    _ready = null;
    final info = _of(device)..ending = true;
    _endSpan(info, info.sentTo);
    interim = '';
    _failures = 0;
    _downSince = null;
    // Its last sentence still comes.
    unawaited(device.end());
    _use(c, _of(c));
  }

  /// Closes the service's connection that waits to take over.
  void _dropReady() {
    final c = _ready;
    if (c == null) return;
    _ready = null;
    _info.remove(c);
    c.close();
  }

  void _endSpan(_ConnInfo info, double end) {
    final start = info.start;
    if (!info.device || start == null || end - start < .1) return;
    if (_spans.isNotEmpty && start - _spans.last.end < 1) {
      final s = _spans.removeLast();
      _spans.add(MicGap(start: s.start, end: end, reason: 'on_device'));
    } else {
      _spans.add(MicGap(start: start, end: end, reason: 'on_device'));
    }
  }

  void _failed(String why) {
    _failures++;
    error = why;
    if (!onDevice) connected = false;
    // 2 s, 4 s, 8 s ... up to 30 s between attempts.
    final wait = Duration(seconds: (1 << _failures.clamp(1, 5)).clamp(2, 30));
    _retryAt = DateTime.now().add(wait);
    notifyListeners();
  }

  /// A connection ended: by our asking (rotation, finish) or by itself.
  void _closed(LiveConnection c) {
    final info = _info[c];
    if (info == null) return; // already handled
    if (_ready == c) {
      // Gone again before it was used: the device goes on.
      _ready = null;
      _info.remove(c);
      _failed('closed');
      return;
    }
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
    if (info.device) {
      _endSpan(info, math.max(info.heardTo, info.start ?? 0));
      _deviceBroken = true;
    }
    // Dropped by the server or the network.
    _conn = null;
    connected = false;
    interim = '';
    reconnects++;
    _lost(c, info);
    _info.remove(c);
    if (_finished) {
      notifyListeners();
      return;
    }
    if (_ready case final r?) {
      _ready = null;
      _use(r, _of(r));
      return;
    }
    if (!info.heardAny && info.age.elapsed.inSeconds < 30) {
      // Opened, then closed without a word: count it as a failed attempt
      // so a refused key or a used-up quota shows as offline.
      _failed('closed');
    } else {
      // At once, unless it was lost as soon as it was opened.
      _retryAt = c.canReplay && info.age.elapsed.inSeconds >= 10
          ? DateTime.now()
          : DateTime.now().add(const Duration(seconds: 2));
      notifyListeners();
    }
  }

  /// The connection is open but has not answered for its stallSec seconds of
  /// speech (longer after each such replacement): its audio since the last
  /// line becomes a gap and a new connection takes over at once.
  void _stuck(LiveConnection c) {
    final info = _of(c);
    debugPrint(
      'live: no answer for ${_stuckAfter(c).round()}s of sound, reconnecting',
    );
    _lost(c, info);
    info
      ..abandoned = true
      ..ending = true;
    _conn = null;
    connected = false;
    interim = '';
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
    final info = _of(old)..ending = true;
    _endSpan(info, info.sentTo);
    _conn = null;
    connected = false;
    interim = '';
    unawaited(old.end());
    if (!_connecting) _open();
  }

  /// Ends the connection for a long pause: the service charges for as long
  /// as it is open. The next sound opens a new one.
  void rest() {
    final c = _conn;
    if (_finished || c == null || !connected || onDevice) return;
    _of(c).ending = true;
    _conn = null;
    connected = false;
    interim = '';
    unawaited(c.end());
    notifyListeners();
  }

  /// Set when [renew] is asked while a connection is being opened.
  bool _renewPending = false;

  /// Ends the current session and opens a new one at once, made again by
  /// the connection maker: used when the spoken language was switched.
  /// Words already sent still come back from the old session.
  ///
  /// [keepDevice]: only the service is told something new, so the device,
  /// if it hears now, goes on.
  void renew({bool keepDevice = false}) {
    if (_finished) return;
    if (_connecting && onDevice) _renewPending = true;
    _dropReady();
    if (keepDevice && (onDevice || _deviceOpening)) return;
    _language++;
    _deviceBroken = false;
    // Still no network: the device goes on in the new language at once.
    if (onDevice) _downSince = _clock - standInSec;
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
    _dropReady();
    for (final (t, b, _) in _pending) {
      _addGap(t, t + b.length / (liveSampleRate * 2));
    }
    _pending.clear();
    final c = _conn;
    _conn = null;
    connected = false;
    if (c != null) {
      final info = _of(c)..ending = true;
      _endSpan(info, info.sentTo);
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
    _dropReady();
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

/// The first of A, B, C... that is not in [used].
String nextLabel(Set<String> used) {
  for (var i = 0; ; i++) {
    final l = i < 26 ? String.fromCharCode(65 + i) : 'S${i - 25}';
    if (!used.contains(l)) return l;
  }
}

/// Soniox real-time (stt-rt-v6): words with speakers, several languages
/// mixed in one sentence.
class SonioxLive extends _SocketConnection {
  SonioxLive(this.apiKey, {this.language = 'auto', this.terms = const []});
  final String apiKey;
  final String language;
  final List<String> terms;

  /// The model answered that it cannot be held to the languages: the next
  /// connection only hints them.
  @visibleForTesting
  static bool strictRefused = false;

  /// Translate between these two languages while hearing them; null: no.
  /// Set before the connection opens.
  (String, String)? translate;

  /// Fixed translations to use, in both directions.
  List<(String, String)> translateTerms = const [];

  /// What the meeting is about, to choose the right words.
  String topic = '';

  /// The model refused to translate: the transcript matters more, so the
  /// next connection does without.
  @visibleForTesting
  static bool translateRefused = false;

  @override
  bool get translates => translate != null && !translateRefused;

  final StringBuffer _said = StringBuffer(); // translation of [_line]
  String _saidNext = ''; // the part of it that may still change
  String? _lang; // language [_line] began in
  String _lastSpeaker = ''; // of the line given last
  String? _lastLang;

  /// Words of [_line]'s speaker in another language: a borrowed word, or
  /// the beginning of a line of their own. See [_ownLine].
  final StringBuffer _turn = StringBuffer();
  final StringBuffer _turnSaid = StringBuffer();
  String? _turnLang;
  double _turnStart = 0;
  double _turnEnd = 0;

  /// Whether a translation came since the last word that was said.
  bool _translated = false;

  @override
  String get interimTranslation => '$_said$_turnSaid$_saidNext';

  String _speakerNext = ''; // of the words that may still change

  @override
  String get interimSpeaker => _line.isEmpty ? _speakerNext : _speaker;

  /// It answers within a second while people speak.
  @override
  double get stallSec => 12;

  @override
  bool get canReplay => true;

  @override
  bool wrongWay(String text, String translation) {
    final pair = translate;
    if (pair == null) return false;
    final langs = [pair.$1, pair.$2];
    final said = writtenIn(text, langs);
    return said != null && said == writtenIn(translation, langs);
  }

  @override
  bool doubtful(String text, String? lang, String translation) {
    final pair = translate;
    if (pair == null || lang == null) return false;
    final to = lang == pair.$1 ? pair.$2 : pair.$1;
    return lostNumbers(text, lang, translation, to).isNotEmpty;
  }

  /// [translateTerms] both ways, within the room the service gives.
  List<Map<String, String>> get _fixedTerms {
    final out = <Map<String, String>>[];
    var room = 3000;
    for (final (a, b) in translateTerms) {
      room -= 2 * (a.length + b.length);
      if (room < 0) break;
      out
        ..add({'source': a, 'target': b})
        ..add({'source': b, 'target': a});
    }
    return out;
  }

  final StringBuffer _line = StringBuffer();
  String _speaker = '';
  double _start = 0;
  double _end = 0;
  final Map<String, String> _labels = {};

  /// Labels of the meeting so far, which nobody new may get.
  Set<String> _taken = {};

  /// Which part of the sound sent first belongs to whom, in milliseconds.
  final List<(String, int, int)> _intro = [];
  int _introMs = 0;

  /// How long each voice of this connection was heard in each part.
  final Map<String, Map<String, int>> _introVotes = {};

  /// Words of the introduction may still come.
  bool _introducing = false;

  @override
  bool get knowsVoices => true;

  @override
  void introduce(List<(String, Uint8List)> voices, Set<String> taken) {
    _taken = {...taken};
    if (voices.isEmpty) return;
    const perMs = liveSampleRate * 2 ~/ 1000;
    // Silence between two voices, so that neither runs over.
    final hush = Uint8List(600 * perMs);
    for (final (who, pcm) in voices) {
      final ms = pcm.length ~/ perMs;
      _intro.add((who, _introMs, _introMs + ms));
      for (final part in [pcm, hush]) {
        for (var i = 0; i < part.length; i += 100 * perMs) {
          send(
            Uint8List.sublistView(
              part,
              i,
              math.min(i + 100 * perMs, part.length),
            ),
          );
        }
      }
      _introMs += ms + 600;
    }
    _introducing = true;
    // Its words are settled before the meeting goes on.
    sendText(jsonEncode({'type': 'finalize'}));
  }

  /// Notes which voice of this connection speaks from [from] to [to] ms of
  /// the introduction.
  void _heardIntro(String raw, int from, int to) {
    for (final (who, a, b) in _intro) {
      final int ms = math.min(to, b) - math.max(from, a);
      if (ms <= 0) continue;
      final votes = _introVotes.putIfAbsent(raw, () => {});
      votes[who] = (votes[who] ?? 0) + ms;
    }
  }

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
      if (!strictRefused) 'language_hints_strict': true,
    },
    'enable_speaker_diarization': true,
    'enable_language_identification': true,
    'enable_endpoint_detection': true,
    if (translates)
      'translation': {
        'type': 'two_way',
        'language_a': translate!.$1,
        'language_b': translate!.$2,
      },
    if (terms.isNotEmpty || translates)
      'context': {
        if (translates)
          'general': [
            {'key': 'setting', 'value': 'business meeting'},
            if (topic.isNotEmpty) {'key': 'topic', 'value': topic},
          ],
        if (terms.isNotEmpty) 'terms': terms.take(100).toList(),
        if (translates && translateTerms.isNotEmpty)
          'translation_terms': _fixedTerms,
      },
  };

  @override
  void hello(WebSocket ws) => sendText(jsonEncode(config));

  @override
  void send(Uint8List pcm) => sendBytes(pcm);

  String _label(String raw) => _labels.putIfAbsent(raw, () {
    if (_introVotes[raw] case final votes?) {
      return votes.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    }
    final used = {..._taken, ..._labels.values};
    return nextLabel(used);
  });

  /// Whether the words in [_turn] are a line of their own rather than a word
  /// borrowed from another language.
  bool get _ownLine {
    final n = spokenSize('$_turn');
    return n >= 4 || (n >= 2 && _sentenceDone.hasMatch('$_line'));
  }

  /// Whether the translated line is long enough to end before [next]. Only
  /// where the words so far and their translation belong together: once the
  /// translation has come. Lines without one are broken when they are final.
  bool _full(String next) =>
      translates &&
      _translated &&
      _turnLang == null &&
      lineIsFull('$_line', next, _lang ?? spokenParts(language).firstOrNull);

  static final _sentenceDone = RegExp(r'[.!?。！？…]\s*$');

  /// Ends the line before [_turn], which goes on as the next one.
  void _split() {
    final turn = '$_turn', said = '$_turnSaid', lang = _turnLang;
    final (from, to) = (_turnStart, _turnEnd);
    _dropTurn();
    _flush();
    _line.write(turn);
    _said.write(said);
    _lang = lang;
    _start = from;
    _end = to;
  }

  /// [_turn] belongs to [_line] after all.
  void _joinTurn() {
    if (_turnLang == null) return;
    _line.write('$_turn');
    _said.write('$_turnSaid');
    _end = _turnEnd;
    _dropTurn();
  }

  void _dropTurn() {
    _turn.clear();
    _turnSaid.clear();
    _turnLang = null;
  }

  void _flush() {
    if (_turnLang != null) {
      if (_ownLine || _sentenceDone.hasMatch('$_line')) {
        return _splitAndFlush();
      }
      _joinTurn();
    }
    final text = _line.toString().trim();
    final said = _said.toString().trim();
    final lang = _lang;
    _line.clear();
    _said.clear();
    _saidNext = '';
    _lang = null;
    _translated = false;
    if (text.isEmpty) return;
    _lastSpeaker = _speaker;
    _lastLang = lang;
    onFinal?.call([
      Segment(
        speaker: _speaker.isEmpty ? 'A' : _speaker,
        text: text,
        start: _start,
        end: _end,
        lang: translates ? lang : null,
        translation: said.isEmpty ? null : said,
      ),
    ]);
  }

  void _splitAndFlush() {
    _split();
    _flush();
  }

  @override
  void handle(Map<String, dynamic> msg) {
    if (msg['error_code'] != null || msg['error_message'] != null) {
      if ('${msg['error_message']}'.contains('language_hints_strict')) {
        strictRefused = true;
      } else if ('${msg['error_code']}' == '400' &&
          '${msg['error_message']}'.contains('translation')) {
        // Not for a service that is only busy: that passes.
        translateRefused = true;
      }
      fail('${msg['error_code'] ?? ''} ${msg['error_message'] ?? ''}');
      return;
    }
    final interim = StringBuffer(), next = StringBuffer();
    _speakerNext = '';
    for (final t in (msg['tokens'] as List?) ?? const []) {
      if (t is! Map) continue;
      final text = '${t['text'] ?? ''}';
      final lang = t['language'] as String?;
      if (t['translation_status'] == 'translation') {
        if (_introducing) continue;
        if (t['is_final'] != true) {
          next.write(text);
          continue;
        }
        // Translated words carry no times. They follow what was said, and
        // may come once its line has ended: then by another speaker, or in
        // the language that is spoken now.
        final who = t['speaker'] == null ? null : _label('${t['speaker']}');
        if (_line.isEmpty ||
            (who != null && who != _speaker && who == _lastSpeaker) ||
            (_turnLang == null &&
                lang != null &&
                lang == _lang &&
                _lastLang != null &&
                lang != _lastLang &&
                (who == null || who == _lastSpeaker))) {
          onLateTranslation?.call(text);
        } else if (_turnLang != null && lang != null && lang != _turnLang) {
          _turnSaid.write(text);
        } else {
          _said.write(text);
          _translated = true;
        }
        continue;
      }
      if (text == '<end>' || text == '<fin>') {
        if (_introducing) {
          // The end of a voice in it, or of all of it.
          if (text == '<fin>') _introducing = false;
          continue;
        }
        _flush();
        continue;
      }
      final from = (t['start_ms'] as num?)?.toInt() ?? 0;
      final to = (t['end_ms'] as num?)?.toInt() ?? 0;
      if (_introMs > 0 && (from + to) / 2 < _introMs) {
        if (t['is_final'] == true && t['speaker'] != null) {
          _heardIntro('${t['speaker']}', from, to);
        }
        continue;
      }
      if (t['is_final'] != true) {
        if (_speakerNext.isEmpty && t['speaker'] != null) {
          _speakerNext = _label('${t['speaker']}');
        }
        interim.write(text);
        continue;
      }
      _introducing = false;
      final spk = t['speaker'] == null ? 'A' : _label('${t['speaker']}');
      final s = math.max(0, from - _introMs) / 1000;
      final e = math.max(0, to - _introMs) / 1000;
      final before = _turnLang == null ? _end : _turnEnd;
      if (_line.isNotEmpty &&
          (spk != _speaker || s - before > 1.5 || _full(text))) {
        _flush();
      }
      if (_line.isEmpty) {
        _speaker = spk;
        _start = s;
        _lang = lang;
      }
      _translated = false;
      if (lang != null && _lang != null && lang != _lang) {
        // Words of a third language stay where they are.
        if (_line.isNotEmpty && (_turnLang == null || lang == _turnLang)) {
          if (_turnLang == null) {
            _turnLang = lang;
            _turnStart = s;
          }
          _turn.write(text);
          _turnEnd = e;
          if (spokenSize('$_line') < 2 &&
              spokenSize('$_turn') >= 4 &&
              !_sentenceDone.hasMatch('$_line')) {
            // It was the first word that was borrowed.
            _joinTurn();
            _lang = lang;
          } else if (_ownLine) {
            _split();
          }
          continue;
        }
      } else if (_turnLang != null) {
        _joinTurn();
      }
      (_turnLang == null ? _line : _turn).write(text);
      _turnLang == null ? _end = e : _turnEnd = e;
    }
    _saidNext = '$next';
    onInterim?.call('$_line$_turn$interim');
    if (msg['finished'] == true) {
      _flush();
      close();
    }
  }

  @override
  void sayEnd() => sendText('');
}
