import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/live_stt.dart';
import 'package:meetnote/services/voice_match.dart';
import 'package:meetnote/services/wav_writer.dart';

/// 100 ms of silence at 16 kHz.
Uint8List frame() => Uint8List(3200);

/// 100 ms of loud sound, like someone speaking.
Uint8List loud() {
  final b = ByteData(3200);
  for (var k = 0; k < 1600; k++) {
    b.setInt16(k * 2, k.isEven ? 8000 : -8000, Endian.little);
  }
  return b.buffer.asUint8List();
}

/// 100 ms of a steady sound peaking at [amp] (of 32767).
Uint8List tone(int amp) {
  final b = ByteData(3200);
  for (var k = 0; k < 1600; k++) {
    b.setInt16(k * 2, k.isEven ? amp : -amp, Endian.little);
  }
  return b.buffer.asUint8List();
}

class FakeConn extends LiveConnection {
  FakeConn({this.failOpen = false, this.maxSec = 0, this.stalls = true});
  final bool failOpen;
  final double maxSec;
  final bool stalls;

  @override
  bool get canStall => stalls;

  @override
  double get maxSessionSec => maxSec;
  final sent = <Uint8List>[];
  final _done = Completer<void>();
  bool ended = false;

  @override
  Future<void> open() async {
    if (failOpen) throw const SocketException('offline');
  }

  @override
  void send(Uint8List pcm) => sent.add(pcm);

  @override
  Future<void> end() async {
    ended = true;
    if (!_done.isCompleted) _done.complete();
  }

  @override
  void close() {
    if (!_done.isCompleted) _done.complete();
  }

  void drop() => close();

  @override
  Future<void> get done => _done.future;
}

void main() {
  group('WAV', () {
    test('writer keeps a valid header and slices by time', () async {
      final dir = await Directory.systemTemp.createTemp('wav');
      final w = WavWriter('${dir.path}/a.wav');
      await w.open();
      // 2 s: first second value 1000, second value -1000.
      for (var i = 0; i < 20; i++) {
        final b = ByteData(3200);
        for (var k = 0; k < 1600; k++) {
          b.setInt16(k * 2, i < 10 ? 1000 : -1000, Endian.little);
        }
        await w.add(b.buffer.asUint8List());
      }
      await w.close();
      expect(w.seconds, closeTo(2, 1e-9));
      final bytes = await File('${dir.path}/a.wav').readAsBytes();
      expect(bytes.length, 44 + 64000);
      final wav = parseWav(bytes)!;
      expect(wav.rate, 16000);
      expect(wav.samples.length, 32000);

      final s = await readWavRange('${dir.path}/a.wav', 1.5, 2);
      expect(s.length, 8000);
      expect(s.first, closeTo(-1000 / 32768, 1e-6));

      final cut = await sliceWav(
        '${dir.path}/a.wav',
        .5,
        1.5,
        '${dir.path}/b.wav',
      );
      final p = parseWav(await cut.readAsBytes())!;
      expect(p.samples.length, 16000);
      expect(p.samples.first, closeTo(1000 / 32768, 1e-6));
      expect(p.samples.last, closeTo(-1000 / 32768, 1e-6));
      await dir.delete(recursive: true);
    });

    test(
      'repairWavHeader fixes a header left behind by a cut-off app',
      () async {
        final dir = await Directory.systemTemp.createTemp('wav');
        final path = '${dir.path}/cut.wav';
        // Header still says 0 bytes, as if the app died in the first seconds.
        final pcm = Uint8List(32000 * 3);
        await File(path).writeAsBytes([...wavHeader(0), ...pcm]);
        int dataSize() =>
            ByteData.sublistView(File(path).readAsBytesSync())
                .getUint32(40, Endian.little);
        expect(dataSize(), 0);
        await repairWavHeader(path);
        expect(dataSize(), 32000 * 3);
        // Not a WAV of the app's own: left alone.
        final other = File('${dir.path}/x.wav')
          ..writeAsBytesSync(List.filled(80, 7));
        await repairWavHeader(other.path);
        expect(other.readAsBytesSync(), List.filled(80, 7));
        await dir.delete(recursive: true);
      },
    );

    test('sliceWav copies a long window in pieces', () async {
      final dir = await Directory.systemTemp.createTemp('wav');
      final path = '${dir.path}/long.wav';
      // 70 s: more than one 1 MB piece.
      final pcm = Uint8List(32000 * 70);
      for (var i = 0; i < pcm.length; i++) {
        pcm[i] = i % 251;
      }
      await File(path).writeAsBytes([...wavHeader(pcm.length), ...pcm]);
      final cut = await sliceWav(path, 1, 66, '${dir.path}/cut.wav');
      final bytes = await cut.readAsBytes();
      expect(bytes.length, 44 + 32000 * 65);
      expect(bytes.sublist(44), pcm.sublist(32000, 32000 * 66));
      expect(
        ByteData.sublistView(bytes).getUint32(40, Endian.little),
        32000 * 65,
      );
      await dir.delete(recursive: true);
    });

    test('pcmDb reads loudness', () {
      expect(pcmDb(Uint8List(100)), -160);
      final b = ByteData(4)..setInt16(0, 32767, Endian.little);
      expect(pcmDb(b.buffer.asUint8List()), closeTo(0, .01));
    });
  });

  group('LiveTranscriber', () {
    test(
      'sends 100 ms frames and offsets results by connection start',
      () async {
        final conns = <FakeConn>[];
        final live = LiveTranscriber('assemblyai', () {
          final c = FakeConn();
          conns.add(c);
          return c;
        });
        // Someone speaks for half a second, then 2.5 s of quiet.
        live.add(loud());
        await Future<void>.delayed(Duration.zero);
        for (var i = 0; i < 29; i++) {
          live.add(i < 4 ? loud() : frame());
        }
        expect(conns.length, 1);
        expect(conns.first.sent.length, 30);
        conns.first.onFinal!([
          Segment(speaker: 'B', text: 'xin chào', start: .2, end: .8),
        ]);
        expect(live.lines.single.speaker, 'B');
        expect(live.lines.single.start, closeTo(.2, 1e-9));

        // The server drops the connection; audio waits, then a new one opens.
        conns.first.drop();
        await Future<void>.delayed(Duration.zero);
        expect(live.connected, isFalse);
        await live.finish();
        // Audio received after the drop could not be sent: listed as a gap.
        expect(live.gaps, isEmpty);
      },
    );

    test('says words are on their way only while they are', () async {
      final conns = <FakeConn>[];
      final live = LiveTranscriber('gemini', () {
        conns.add(FakeConn());
        return conns.last;
      });
      live.add(frame());
      await Future<void>.delayed(Duration.zero);
      expect(live.work, LiveWork.idle);
      live.add(loud());
      expect(live.work, LiveWork.listening);
      final c = conns.single;
      c.onInterim!('xin');
      expect(live.work, LiveWork.listening);
      c.onFinal!([Segment(speaker: 'A', text: 'xin chào', start: 0, end: .2)]);
      expect(live.work, LiveWork.idle);

      // No answer long after the last word: nothing more is promised.
      live.add(loud());
      expect(live.work, LiveWork.listening);
      for (var i = 0; i < 70; i++) {
        live.add(frame());
      }
      expect(live.work, LiveWork.idle);

      live.add(loud());
      c.drop();
      await Future<void>.delayed(Duration.zero);
      expect(live.work, LiveWork.idle);
      await live.finish();
    });

    test('audio that cannot be sent becomes a gap', () async {
      final live = LiveTranscriber('gemini', () => FakeConn(failOpen: true));
      for (var i = 0; i < 50; i++) {
        live.add(frame());
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await live.finish();
      expect(live.lines, isEmpty);
      expect(live.gaps.length, 1);
      expect(live.gaps.single.start, 0);
      expect(live.gaps.single.end, closeTo(5, 1e-6));
    });
  });

  group('LiveTranscriber on long meetings', () {
    LiveTranscriber make(List<FakeConn> conns, {double maxSec = 0}) =>
        LiveTranscriber('gemini', () {
          final c = FakeConn(maxSec: maxSec);
          conns.add(c);
          return c;
        });

    Future<void> feed(
      LiveTranscriber live,
      int frames,
      Uint8List Function() f,
    ) async {
      for (var i = 0; i < frames; i++) {
        live.add(f());
        if (i % 50 == 0) await Future<void>.delayed(Duration.zero);
      }
      await Future<void>.delayed(Duration.zero);
    }

    test(
      'a connection that stops answering is replaced, its audio a gap',
      () async {
        final conns = <FakeConn>[];
        final live = make(conns);
        await feed(live, 100, loud); // 10 s
        conns.first.onFinal!([
          Segment(speaker: 'A', text: 'một', start: 1, end: 3),
        ]);
        // 45 s of speech with no answer at all.
        await feed(live, 450, loud);
        expect(live.reconnects, 1);
        // A new connection opens at once: a stall is not a failure, so
        // there is no growing wait and the screen never says offline.
        await feed(live, 5, loud);
        expect(conns.length, 2);
        expect(live.connected, isTrue);
        expect(live.failing, isFalse);
        expect(live.gaps, isNotEmpty);
        // The gap starts near the last line and covers the unanswered speech.
        expect(live.gaps.first.start, closeTo(8, 0.2));
        expect(live.gaps.first.end, greaterThan(45));
        // Late words from the stuck connection are not added twice.
        conns.first.onFinal!([
          Segment(speaker: 'A', text: 'muộn', start: 0, end: 1),
        ]);
        expect(live.lines.map((l) => l.text), ['một']);
        await live.finish();
      },
    );

    test('each stall in a row waits longer before replacing', () async {
      final conns = <FakeConn>[];
      final live = make(conns);
      // A far voice the recogniser cannot make out: loud enough to count as
      // sound, but nothing comes back. 5 minutes of it.
      await feed(live, 3000, loud);
      // 40 s, then 80 s, then 160 s: three replacements, never "failing".
      expect(live.reconnects, 3);
      expect(live.failing, isFalse);
      expect(live.connected, isTrue);
      // Words again: back to the short wait.
      conns.last.onFinal!([
        Segment(speaker: 'A', text: 'nghe rồi', start: 0, end: 1),
      ]);
      await feed(live, 450, loud);
      expect(live.reconnects, 4);
      await live.finish();
    });

    test('on-device recognition is never treated as stuck', () async {
      final conns = <FakeConn>[];
      final live = LiveTranscriber('local', () {
        final c = FakeConn(stalls: false);
        conns.add(c);
        return c;
      });
      await feed(live, 1200, loud); // 2 minutes, nothing recognised
      expect(conns.length, 1);
      expect(live.reconnects, 0);
      await live.finish();
    });

    test('quiet, distant speech is lifted before it is sent', () async {
      final conns = <FakeConn>[];
      final live = make(conns);
      // Room noise at about -70 dBFS, then speech peaking at about
      // -48 dBFS (far from the microphone), with short pauses.
      await feed(live, 30, () => tone(10));
      var i = 0;
      await feed(live, 59, () => i++ % 4 == 3 ? tone(10) : tone(130));
      final last = conns.first.sent.last;
      expect(pcmDb(last), greaterThan(-36));
      expect(live.quietInput, isTrue);
      // ...and its lines are kept, not dropped as "heard in silence".
      conns.first.onFinal!([
        Segment(speaker: 'A', text: 'xa mic', start: 4, end: 7),
      ]);
      expect(live.lines.single.text, 'xa mic');
      await live.finish();
    });

    test('silence is not mistaken for a stuck connection', () async {
      final conns = <FakeConn>[];
      final live = make(conns);
      await feed(live, 900, frame); // 90 s of silence
      expect(conns.length, 1);
      expect(live.connected, isTrue);
      await live.finish();
      expect(live.gaps, isEmpty);
    });

    test('a dropped connection lists the speech it never answered', () async {
      final conns = <FakeConn>[];
      final live = make(conns);
      await feed(live, 100, loud);
      conns.first.onFinal!([
        Segment(speaker: 'A', text: 'một', start: 1, end: 9),
      ]);
      await feed(live, 100, loud);
      conns.first.drop();
      await Future<void>.delayed(Duration.zero);
      expect(live.connected, isFalse);
      expect(live.gaps.single.start, closeTo(8, 0.2));
      expect(live.gaps.single.end, closeTo(20, 0.2));
      await live.finish();
    });

    test('session renewal keeps the words still being heard', () async {
      final conns = <FakeConn>[];
      final live = make(conns, maxSec: 60);
      await feed(live, 100, loud);
      conns.first.onInterim!('đang nói dở');
      await feed(live, 400, frame); // passes 40 s: renewed
      expect(conns.length, 2);
      expect(conns.first.ended, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(live.lines.single.text, 'đang nói dở');
      expect(live.gaps, isEmpty);
      await live.finish();
    });

    test('switching the language opens a new session in it', () async {
      var lang = 'vi';
      final langs = <String>[];
      final conns = <FakeConn>[];
      final live = LiveTranscriber('gemini', () {
        langs.add(lang);
        final c = FakeConn();
        conns.add(c);
        return c;
      });
      await feed(live, 10, loud);
      conns.first.onInterim!('xin chào');
      lang = 'ja';
      live.renew();
      await Future<void>.delayed(Duration.zero);
      expect(langs, ['vi', 'ja']);
      expect(conns.first.ended, isTrue);
      // Words the old session was still hearing are kept.
      expect(live.lines.single.text, 'xin chào');
      await feed(live, 10, loud);
      expect(conns[1].sent, isNotEmpty);
      expect(live.gaps, isEmpty);
      await live.finish();
    });

    test('a switch while connecting replaces that connection', () async {
      var lang = 'vi';
      final langs = <String>[];
      final live = LiveTranscriber('gemini', () {
        langs.add(lang);
        return FakeConn();
      });
      live.add(frame()); // starts connecting
      live.add(frame());
      lang = 'ja';
      live.renew();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(langs, ['vi', 'ja']);
      await live.finish();
    });

    test('a goAway from the server opens the next connection', () async {
      final conns = <FakeConn>[];
      final live = make(conns);
      await feed(live, 10, frame);
      conns.first.onGoAway!();
      await Future<void>.delayed(Duration.zero);
      expect(conns.length, 2);
      expect(conns.first.ended, isTrue);
      await feed(live, 10, frame);
      expect(live.connected, isTrue);
      expect(conns[1].sent, isNotEmpty);
      await live.finish();
    });

    test('connections that close at once count as failures', () async {
      final conns = <FakeConn>[];
      final live = make(conns);
      for (var i = 0; i < 3; i++) {
        live.add(frame());
        await Future<void>.delayed(Duration.zero);
        conns.last.drop();
        await Future<void>.delayed(Duration.zero);
        // Skip the wait between attempts.
        live.debugRetryNow();
      }
      expect(live.failing, isTrue);
      await live.finish();
    });

    test('lines heard in silence are dropped', () async {
      final conns = <FakeConn>[];
      final live = make(conns);
      await feed(live, 50, frame); // 5 s of silence
      await feed(live, 20, loud); // 2 s of speech
      await feed(live, 100, frame); // 10 s of silence
      conns.first.onFinal!([
        Segment(speaker: 'A', text: 'alo alo một hai ba', start: 0, end: 1),
        Segment(speaker: 'A', text: 'xin chào mọi người', start: 5, end: 7),
        Segment(speaker: 'A', text: 'cảm ơn các bạn', start: 14, end: 16),
      ]);
      expect(live.lines.map((l) => l.text), ['xin chào mọi người']);
      expect(live.dropped, 2);
      await live.finish();
    });

    test('Gemini goAway message asks for a new connection', () {
      final c = GeminiLive('k');
      var asked = false;
      c.onGoAway = () => asked = true;
      c.handle({
        'goAway': {'timeLeft': '10s'},
      });
      expect(asked, isTrue);
    });
  });

  group('providers', () {
    test('AssemblyAI keeps one line per formatted turn', () {
      final c = AssemblyAiLive('k');
      final got = <Segment>[];
      String interim = '';
      c.onFinal = got.addAll;
      c.onInterim = (s) => interim = s;
      c.handle({'type': 'Turn', 'transcript': 'xin', 'end_of_turn': false});
      expect(interim, 'xin');
      final turn = {
        'type': 'Turn',
        'turn_order': 0,
        'transcript': 'Xin chào.',
        'end_of_turn': true,
        'turn_is_formatted': true,
        'speaker_label': 'B',
        'words': [
          {'text': 'Xin', 'start': 1000, 'end': 1300},
          {'text': 'chào.', 'start': 1300, 'end': 1800},
        ],
      };
      c.handle(turn);
      c.handle(turn);
      expect(got.length, 1);
      expect(got.single.speaker, 'B');
      expect(got.single.start, 1);
      expect(got.single.end, 1.8);
    });

    test('Soniox groups final tokens by speaker and endpoint', () {
      final c = SonioxLive('k');
      final got = <Segment>[];
      c.onFinal = got.addAll;
      c.onInterim = (_) {};
      c.handle({
        'tokens': [
          {
            'text': 'こんにちは',
            'start_ms': 0,
            'end_ms': 600,
            'is_final': true,
            'speaker': '1',
          },
          {
            'text': ' chào',
            'start_ms': 700,
            'end_ms': 900,
            'is_final': true,
            'speaker': '2',
          },
          {
            'text': ' anh',
            'start_ms': 900,
            'end_ms': 1100,
            'is_final': true,
            'speaker': '2',
          },
          {'text': '<end>', 'is_final': true},
          {
            'text': ' tiếp',
            'start_ms': 1200,
            'end_ms': 1300,
            'is_final': false,
          },
        ],
      });
      expect(got.map((s) => s.text), ['こんにちは', 'chào anh']);
      expect(got.map((s) => s.speaker), ['A', 'B']);
      expect(got.last.start, .7);
      expect(got.last.end, 1.1);
    });

    test('Gemini lines get times from the audio clock', () {
      final c = GeminiLive('k');
      final got = <Segment>[];
      c.onFinal = got.addAll;
      c.onInterim = (_) {};
      for (var i = 0; i < 50; i++) {
        c.send(frame());
      }
      c.handle({
        'serverContent': {
          'interimInputTranscription': {'text': 'xin'},
        },
      });
      for (var i = 0; i < 30; i++) {
        c.send(frame());
      }
      c.handle({
        'serverContent': {
          'inputTranscription': {'text': 'xin chào mọi người'},
        },
      });
      expect(got.single.text, 'xin chào mọi người');
      expect(got.single.speaker, 'A');
      expect(got.single.start, closeTo(3, 1e-6));
      expect(got.single.end, closeTo(7.2, 1e-6));
    });
  });

  test('groupVoices labels lines by voice', () {
    final a = [1.0, 0.0, 0.0];
    final a2 = [0.95, 0.1, 0.0];
    final b = [0.0, 1.0, 0.0];
    final labels = groupVoices([a, b, null, a2, b]);
    expect(labels, ['A', 'B', 'B', 'A', 'B']);
    expect(groupVoices([null, a]), ['A', 'A']);
  });
}
