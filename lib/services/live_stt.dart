import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../models.dart';
import 'wav_writer.dart';

/// Live transcription providers the user can pick in Settings.
const liveProviders = ['gemini', 'assemblyai', 'soniox'];

/// Whether the provider labels who is speaking while it transcribes.
bool liveHasSpeakers(String provider) => provider != 'gemini';

/// List price of one hour of live transcription, USD (checked 06/12/2026).
/// Gemini is billed by tokens; this is a rough figure for one hour of audio.
double livePerHour(String provider) => switch (provider) {
  'assemblyai' => 0.30,
  'soniox' => 0.12,
  _ => 0.70,
};

String liveLabel(String provider) => switch (provider) {
  'assemblyai' => 'AssemblyAI',
  'soniox' => 'Soniox',
  _ => 'Gemini',
};

/// A new connection to [provider] with the user's key.
LiveConnection liveConnectionFor(
  String provider,
  String key, {
  String language = 'auto',
  List<String> terms = const [],
}) => switch (provider) {
  'assemblyai' => AssemblyAiLive(key),
  'soniox' => SonioxLive(key, language: language, terms: terms),
  _ => GeminiLive(key, language: language),
};

/// One connection to a live transcription service. Opened, fed audio,
/// then ended; [LiveTranscriber] handles reconnecting and the audio clock.
abstract class LiveConnection {
  /// Called with final lines (times relative to this connection's first
  /// audio) and the text still being heard.
  void Function(List<Segment> lines)? onFinal;
  void Function(String interim)? onInterim;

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

  /// Seconds after which the provider ends a session by itself; the
  /// transcriber opens a new connection just before.
  double get maxSessionSec => 0;
}

/// Turns microphone audio into transcript lines while the meeting goes on.
/// Lost connections are opened again; audio that could not be sent within
/// 30 seconds is listed in [gaps] so it can be transcribed after the meeting.
class LiveTranscriber extends ChangeNotifier {
  LiveTranscriber(this.provider, this._connect);

  final String provider;
  final LiveConnection Function() _connect;

  /// Final lines so far, times in seconds from the start of the recording.
  final List<Segment> lines = [];

  /// Words heard but not final yet.
  String interim = '';

  /// Parts of the recording that were not transcribed live.
  final List<MicGap> gaps = [];

  bool connected = false;
  String? error;

  /// True after several failed attempts in a row: the key or the network is
  /// wrong, so the rest is transcribed after the meeting.
  bool get failing => _failures >= 3;

  double _clock = 0; // seconds of audio received
  LiveConnection? _conn;
  double _connSent = 0;
  bool _connecting = false;
  bool _finished = false;
  int _failures = 0;
  DateTime _retryAt = DateTime.fromMillisecondsSinceEpoch(0);
  final List<(double, Uint8List)> _pending = [];
  final BytesBuilder _frame = BytesBuilder(copy: false);
  double _frameAt = 0;
  static const _frameBytes = liveSampleRate * 2 ~/ 10; // 100 ms
  static const _maxPendingSec = 30.0;

  double get seconds => _clock;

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
      _queue(_frameAt, Uint8List.fromList(chunk));
      _frameAt += _frameBytes / (liveSampleRate * 2);
      if (rest.isNotEmpty) _frame.add(Uint8List.fromList(rest));
    }
  }

  void _queue(double at, Uint8List chunk) {
    final c = _conn;
    if (c != null && connected) {
      _sendNow(c, at, chunk);
      if (c.maxSessionSec > 0 && _connSent >= c.maxSessionSec - 20) {
        _rotate();
      }
      return;
    }
    _pending.add((at, chunk));
    // Too much waiting: give up on the oldest audio and remember the gap.
    while (_pending.isNotEmpty && at - _pending.first.$1 > _maxPendingSec) {
      final (t, b) = _pending.removeAt(0);
      _addGap(t, t + b.length / (liveSampleRate * 2));
    }
    if (!_connecting && DateTime.now().isAfter(_retryAt)) _open();
  }

  void _sendNow(LiveConnection c, double at, Uint8List chunk) {
    final start = _starts[c] ??= at;
    _connSent = at + chunk.length / (liveSampleRate * 2) - start;
    c.send(chunk);
  }

  void _addGap(double start, double end) {
    if (gaps.isNotEmpty && start - gaps.last.end < 0.5) {
      final g = gaps.removeLast();
      gaps.add(MicGap(start: g.start, end: end, reason: 'live'));
    } else {
      gaps.add(MicGap(start: start, end: end, reason: 'live'));
    }
  }

  Future<void> _open() async {
    _connecting = true;
    final c = _connect();
    c.onFinal = (list) {
      final off = _connStartFor(c);
      for (final s in list) {
        if (s.text.trim().isEmpty) continue;
        lines.add(
          Segment(
            speaker: s.speaker,
            text: s.text.trim(),
            start: s.start + off,
            end: s.end + off,
          ),
        );
      }
      interim = '';
      notifyListeners();
    };
    c.onInterim = (text) {
      interim = text;
      notifyListeners();
    };
    try {
      await c.open().timeout(const Duration(seconds: 15));
      if (_finished) {
        c.close();
        return;
      }
      _conn = c;
      _connSent = 0;
      connected = true;
      error = null;
      _failures = 0;
      notifyListeners();
      // Audio that waited while connecting goes first, in order.
      final waiting = List.of(_pending);
      _pending.clear();
      for (final (at, b) in waiting) {
        _sendNow(c, at, b);
      }
      unawaited(
        c.done.whenComplete(() {
          if (_conn != c) return;
          _conn = null;
          connected = false;
          if (!_finished) {
            _retryAt = DateTime.now().add(const Duration(seconds: 2));
          }
          notifyListeners();
        }),
      );
    } catch (e) {
      debugPrint('live: connect failed: $e');
      c.close();
      _failures++;
      error = '$e';
      connected = false;
      // 2 s, 4 s, 8 s ... up to 30 s between attempts.
      final wait = Duration(seconds: (1 << _failures.clamp(1, 5)).clamp(2, 30));
      _retryAt = DateTime.now().add(wait);
      notifyListeners();
    } finally {
      _connecting = false;
    }
  }

  // Recording time of each connection's first audio: its results are
  // relative to that.
  final Map<LiveConnection, double> _starts = {};
  double _connStartFor(LiveConnection c) => _starts[c] ?? _clock;

  /// Ends the current session before the provider's limit and opens the next
  /// one; audio in between waits in the queue.
  void _rotate() {
    final old = _conn;
    if (old == null) return;
    _conn = null;
    connected = false;
    unawaited(old.end());
    _open();
  }

  /// Sends what is left, waits for the last words, then closes. Audio still
  /// waiting for a connection becomes a gap.
  Future<void> finish() async {
    if (_frame.isNotEmpty) {
      final b = _frame.takeBytes();
      final c = _conn;
      if (c != null && connected) {
        _sendNow(c, _frameAt, b);
      } else {
        _pending.add((_frameAt, b));
      }
    }
    _finished = true;
    for (final (t, b) in _pending) {
      _addGap(t, t + b.length / (liveSampleRate * 2));
    }
    _pending.clear();
    final c = _conn;
    if (c != null) {
      await c.end().timeout(const Duration(seconds: 8), onTimeout: c.close);
    }
    _conn = null;
    connected = false;
    lines.sort((a, b) => a.start.compareTo(b.start));
    notifyListeners();
  }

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

  void fail(Object e) {
    if (!_ready.isCompleted) _ready.completeError(e);
    close();
  }

  @override
  Future<void> open() async {
    final ws = await WebSocket.connect(url.toString(), headers: headers);
    ws.pingInterval = const Duration(seconds: 15);
    _ws = ws;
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
        if (!_ready.isCompleted) {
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
    } catch (_) {}
  }

  void sendBytes(Uint8List b) {
    try {
      _ws?.add(b);
    } catch (_) {}
  }

  /// Sends the provider's end-of-audio message.
  void sayEnd();

  @override
  Future<void> end() async {
    sayEnd();
    await done.timeout(const Duration(seconds: 6), onTimeout: () {});
    close();
  }

  @override
  void close() {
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
  GeminiLive(this.apiKey, {this.language = 'auto'});
  final String apiKey;
  final String language;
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

  @override
  void hello(WebSocket ws) {
    sendText(
      jsonEncode({
        'setup': {
          'model': 'models/$model',
          'generationConfig': {
            'responseModalities': ['TEXT'],
          },
          'inputAudioTranscription': {
            'languageCodes': switch (language) {
              'vi' => ['vi-VN'],
              'ja' => ['ja-JP'],
              'en' => ['en-US'],
              _ => <String>[],
            },
          },
        },
      }),
    );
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
  AssemblyAiLive(this.apiKey);
  final String apiKey;
  final Map<int, int> _turns = {}; // turn_order -> index in _sent

  @override
  Uri get url => Uri.parse(
    'wss://streaming.assemblyai.com/v3/ws?sample_rate=$liveSampleRate'
    '&encoding=pcm_s16le&speech_model=assemblyai-stt-3-7-realtime'
    '&speaker_labels=true&format_turns=true',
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
    if (type == 'Begin') ready();
    if (type == 'Termination') close();
    if (msg['error'] != null) fail(msg['error']);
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

/// Soniox real-time (stt-rt-v6): words with speakers, Vietnamese and
/// Japanese mixed in one sentence.
class SonioxLive extends _SocketConnection {
  SonioxLive(this.apiKey, {this.language = 'auto', this.terms = const []});
  final String apiKey;
  final String language;
  final List<String> terms;
  final StringBuffer _line = StringBuffer();
  String _speaker = '';
  double _start = 0;
  double _end = 0;
  final Map<String, String> _labels = {};

  @override
  Uri get url => Uri.parse('wss://stt-rt.soniox.com/transcribe-websocket');

  @override
  Map<String, dynamic> get headers => {'Authorization': 'Bearer $apiKey'};

  @override
  bool get waitsForReady => false;

  @override
  void hello(WebSocket ws) {
    sendText(
      jsonEncode({
        'api_key': apiKey,
        'model': 'stt-rt-v6',
        'audio_format': 'pcm_s16le',
        'sample_rate': liveSampleRate,
        'num_channels': 1,
        'language_hints': switch (language) {
          'vi' => ['vi'],
          'ja' => ['ja'],
          'en' => ['en'],
          _ => ['vi', 'ja'],
        },
        'enable_speaker_diarization': true,
        'enable_language_identification': true,
        'enable_endpoint_detection': true,
        if (terms.isNotEmpty) 'context': {'terms': terms.take(100).toList()},
      }),
    );
  }

  @override
  void send(Uint8List pcm) => sendBytes(pcm);

  String _label(String raw) => _labels.putIfAbsent(
    raw,
    () => String.fromCharCode(65 + _labels.length % 26),
  );

  void _flush() {
    final text = _line.toString().trim();
    _line.clear();
    if (text.isEmpty) return;
    onFinal?.call([
      Segment(
        speaker: _speaker.isEmpty ? 'A' : _speaker,
        text: text,
        start: _start,
        end: _end,
      ),
    ]);
  }

  @override
  void handle(Map<String, dynamic> msg) {
    if (msg['error_code'] != null || msg['error_message'] != null) {
      fail('${msg['error_code'] ?? ''} ${msg['error_message'] ?? ''}');
      return;
    }
    final interim = StringBuffer();
    for (final t in (msg['tokens'] as List?) ?? const []) {
      if (t is! Map) continue;
      final text = '${t['text'] ?? ''}';
      if (t['is_final'] != true) {
        interim.write(text);
        continue;
      }
      if (text == '<end>' || text == '<fin>') {
        _flush();
        continue;
      }
      final spk = t['speaker'] == null ? 'A' : _label('${t['speaker']}');
      final s = ((t['start_ms'] as num?) ?? 0) / 1000;
      final e = ((t['end_ms'] as num?) ?? 0) / 1000;
      if (_line.isNotEmpty && (spk != _speaker || s - _end > 1.5)) _flush();
      if (_line.isEmpty) {
        _speaker = spk;
        _start = s.toDouble();
      }
      _line.write(text);
      _end = e.toDouble();
    }
    onInterim?.call('$_line$interim');
    if (msg['finished'] == true) {
      _flush();
      close();
    }
  }

  @override
  void sayEnd() => sendText('');
}
