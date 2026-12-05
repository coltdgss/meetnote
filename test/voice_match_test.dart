import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/voice_engine.dart';
import 'package:meetnote/services/voice_match.dart';

Uint8List _wav(List<int> samples, {int rate = 16000, int channels = 1}) {
  final data = ByteData(44 + samples.length * 2);
  void tag(int o, String s) {
    for (var i = 0; i < 4; i++) {
      data.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  data.setUint32(4, 36 + samples.length * 2, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, channels, Endian.little);
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * channels * 2, Endian.little);
  data.setUint16(32, channels * 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  data.setUint32(40, samples.length * 2, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    data.setInt16(44 + i * 2, samples[i], Endian.little);
  }
  return data.buffer.asUint8List();
}

void main() {
  test('reads mono and stereo 16-bit WAV', () {
    final mono = parseWav(_wav([0, 16384, -32768]))!;
    expect(mono.rate, 16000);
    expect(mono.samples, [0, .5, -1]);
    final stereo = parseWav(_wav([16384, 0, -16384, -16384], channels: 2))!;
    expect(stereo.samples, [.25, -.5]);
    expect(parseWav(Uint8List.fromList(List.filled(50, 0))), isNull);
  });

  test('resamples 48 kHz to 16 kHz', () {
    final x = Float32List.fromList(List.generate(48, (i) => i.toDouble()));
    final y = resampleLinear(x, 48000, 16000);
    expect(y.length, 16);
    expect(y[1], 3);
  });

  test('picks the longest lines of a speaker, trimmed', () {
    final segs = [
      Segment(speaker: 'A', text: '', start: 0, end: 1),
      Segment(speaker: 'A', text: '', start: 10, end: 30),
      Segment(speaker: 'B', text: '', start: 30, end: 60),
      Segment(speaker: 'A', text: '', start: 60, end: 65),
    ];
    final r = voiceRanges(segs, 'A', total: 15, maxPiece: 12);
    expect(r.length, 2);
    expect(r.first.$1, closeTo(10.2, 1e-9));
    expect(r.first.$2, closeTo(22.2, 1e-9));
    expect(r.last.$1, closeTo(60.2, 1e-9));
    expect(r.last.$2, closeTo(63.2, 1e-9));
    expect(voiceRanges(segs, 'C'), isEmpty);
  });

  test('matches each speaker to one person, best first', () {
    final people = <String, List<List<double>>>{
      'lan': [
        [1.0, 0, 0],
        [.9, .1, 0],
      ],
      'minh': [
        [0.0, 1, 0],
      ],
    };
    final m = matchVoices(<String, List<double>>{
      'A': [.95, .05, 0],
      'B': [.1, .9, .1],
      'C': [0, 0, 1], // unknown voice
    }, people);
    expect(m['A']!.$1, 'lan');
    expect(m['B']!.$1, 'minh');
    expect(m.containsKey('C'), isFalse);
  });

  test('two speakers cannot both be the same person', () {
    final m = matchVoices(
      <String, List<double>>{
        'A': [1, 0],
        'B': [.9, .1],
      },
      {
        'lan': [
          [1.0, 0],
        ],
      },
    );
    expect(m.keys, ['A']);
  });

  test('a voice too close to two people is left unnamed', () {
    final m = matchVoices(
      <String, List<double>>{
        'A': [1, 1],
      },
      {
        'x': [
          [1.0, .9],
        ],
        'y': [
          [.9, 1.0],
        ],
      },
    );
    expect(m, isEmpty);
  });

  test('voice matches and prints survive saving', () {
    final m = Meeting(
      id: '1',
      title: 't',
      createdAt: DateTime(2026),
      audioFile: 'a.ogg',
      segments: [Segment(speaker: 'A', text: 'x', start: 0, end: 1)],
      speakerVoice: {'A': VoiceMatch(personId: 'p1', score: .8)},
      speakerPrints: {
        'A': [.1, .2],
      },
    );
    final back = Meeting.fromJson(m.toJson());
    expect(back.speakerVoice['A']!.personId, 'p1');
    expect(back.speakerVoice['A']!.score, .8);
    expect(back.speakerPrints['A'], [.1, .2]);
    expect(back.segments.first.withSpeaker('B').speaker, 'B');
    expect(back.segments.first.withSpeaker('B').text, 'x');
  });
}
