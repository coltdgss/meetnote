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

class FakeConn extends LiveConnection {
  FakeConn({this.failOpen = false});
  final bool failOpen;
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
        live.add(frame());
        await Future<void>.delayed(Duration.zero);
        for (var i = 0; i < 9; i++) {
          live.add(frame());
        }
        expect(conns.length, 1);
        expect(conns.first.sent.length, 10);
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
