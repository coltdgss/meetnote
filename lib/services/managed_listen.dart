/// Online transcription in the commercial edition. The app has no key of
/// the user's: for each connection the server gives one that works once and
/// for a limited time. The sound then goes straight from the device to
/// Soniox, never through our server.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../models.dart';
import 'account.dart';
import 'http_util.dart';
import 'live_stt.dart';
import 'voice_engine.dart';
import 'wav_writer.dart';

/// A Soniox connection opened with a key from the server.
class ManagedSonioxLive extends SonioxLive {
  ManagedSonioxLive({
    required this.meeting,
    required this.position,
    this.part,
    super.language,
    super.terms,
  }) : super('');

  /// The meeting's name towards the server ([meetingKey]).
  final String meeting;

  /// Called with the minutes the meeting may still be heard online, once
  /// those of the plan are used up.
  void Function(int minutes)? onOver;

  /// Seconds recorded so far.
  final double Function() position;

  /// The part to hear again after the meeting, in seconds; null: live.
  final (double, double)? part;

  /// How often the server hears how far the meeting is.
  static const tickEvery = Duration(minutes: 5);

  ListenGrant? _grant;
  final _open = Stopwatch();
  Timer? _ticks;
  bool _told = false;
  bool _shut = false;

  /// The words of [part] came back.
  bool heardPart = false;

  @override
  String get apiKey => _grant?.key ?? '';

  @override
  Uri get url => Uri.parse(
    'wss://${_grant?.host ?? 'stt-rt.soniox.com'}/transcribe-websocket',
  );

  @override
  double get maxSessionSec =>
      math.min(super.maxSessionSec, (_grant?.seconds ?? 300 * 60).toDouble());

  @override
  Future<void> open() async {
    try {
      _grant = await Account.instance.openListen(
        meeting: meeting,
        seconds: position(),
        translate: translates,
        part: part,
      );
    } on ApiException catch (e) {
      // The plan says no: asking again would not help.
      if (e.status == 402 || e.status == 409) throw LiveRefused(e.message);
      rethrow;
    }
    // Without it in the plan the device translates.
    if (!_grant!.translate) translate = null;
    // Given up on while the server was asked.
    if (_shut) {
      _tell(done: true);
      throw StateError('closed');
    }
    _open.start();
    _ticks = Timer.periodic(tickEvery, (_) => _tell());
    await super.open();
  }

  @visibleForTesting
  void tellForTest() => _tell();

  void _tell({bool done = false}) {
    final g = _grant;
    if (g == null || _told) return;
    _told = done;
    unawaited(
      Account.instance
          .tickListen(
            g.id,
            heard: _open.elapsedMilliseconds / 1000,
            seconds: position(),
            done: done,
            ok: heardPart,
          )
          .then((m) {
            // The usage ring follows the meeting.
            unawaited(
              Account.instance.refreshIfOld(const Duration(minutes: 1)),
            );
            if (m == null || m.left > 0 || _shut) return;
            final more = (Account.instance.state?.listenOver ?? 0) - m.over;
            if (more > 0) onOver?.call(more.ceil());
          })
          // The server also checks the lengths by itself.
          .catchError((Object e) => debugPrint('listening not reported: $e')),
    );
  }

  @override
  void close() {
    _shut = true;
    _ticks?.cancel();
    super.close();
    _tell(done: true);
  }
}

/// Hears [from]..[to] of the recording at [path] with [c]: at the pace it
/// was spoken, as the service asks for. Lines have the recording's times.
Future<List<Segment>> hearPart(
  ManagedSonioxLive c,
  String path,
  double from,
  double to, {
  @visibleForTesting double pace = 1,
}) async {
  final wav = path.toLowerCase().endsWith('.wav');
  final Float32List samples;
  try {
    samples = wav
        ? await readWavRange(path, from, to)
        : await VoiceEngine.instance.decodeRanges(path, [(from, to)]);
  } catch (e) {
    debugPrint('part not read: $e');
    throw Exception('rehear_failed');
  }
  if (samples.isEmpty) throw Exception('rehear_failed');
  final pcm = ByteData(samples.length * 2);
  for (final (i, x) in samples.indexed) {
    pcm.setInt16(
      i * 2,
      (x * 32767).round().clamp(-32768, 32767),
      Endian.little,
    );
  }
  final bytes = pcm.buffer.asUint8List();
  final out = <Segment>[];
  c.onFinal = out.addAll;
  c.onLateTranslation = (text) {
    if (out.isEmpty) return;
    final l = out.removeLast();
    out.add(l.withTranslation('${l.translation ?? ''}$text'));
  };
  var lost = false;
  try {
    await c.open().timeout(const Duration(seconds: 25));
    unawaited(c.done.whenComplete(() => lost = true));
    const step = liveSampleRate * 2 ~/ 10; // 100 ms
    final clock = Stopwatch()..start();
    for (var i = 0; i < bytes.length; i += step) {
      if (lost) throw const SocketException('connection lost');
      c.send(Uint8List.sublistView(bytes, i, math.min(i + step, bytes.length)));
      final due = (i / step + 1) * 100 / pace;
      final wait = due - clock.elapsedMilliseconds;
      if (wait > 0) {
        await Future<void>.delayed(Duration(milliseconds: wait.ceil()));
      }
    }
    // Its last words come after the end of the sound.
    c.cut = false;
    c.heardPart = out.isNotEmpty;
    c.onFinal = (l) {
      out.addAll(l);
      c.heardPart = true;
    };
    await c.end();
    if (c.cut) {
      c.heardPart = false;
      throw const SocketException('connection lost');
    }
  } finally {
    c.close();
  }
  return [
    for (final l in out)
      Segment(
        speaker: l.speaker,
        text: l.text,
        start: l.start + from,
        end: l.end + from,
        lang: l.lang,
        translation: l.translation,
      ),
  ];
}
