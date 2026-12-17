import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/channel_split.dart';
import 'package:meetnote/services/system_audio.dart';

const rate = 16000;

/// Speech-like sound: noise in bursts of 0.4 s on, 0.2 s off.
Float64List talk(double seconds, {int seed = 1, double level = .3}) {
  final r = math.Random(seed);
  final out = Float64List((seconds * rate).round());
  for (var i = 0; i < out.length; i++) {
    final on = (i % (rate * .6)) < rate * .4;
    out[i] = on ? (r.nextDouble() * 2 - 1) * level : 0;
  }
  return out;
}

Uint8List pcm(Float64List x) {
  final b = ByteData(x.length * 2);
  for (var i = 0; i < x.length; i++) {
    b.setInt16(i * 2, (x[i].clamp(-1.0, 1.0) * 32767).round(), Endian.little);
  }
  return b.buffer.asUint8List();
}

/// [x] delayed by [ms] and scaled, as a microphone hears a loudspeaker.
Float64List echoOf(Float64List x, {int ms = 40, double gain = .4}) {
  final d = rate * ms ~/ 1000;
  final out = Float64List(x.length);
  for (var i = d; i < x.length; i++) {
    out[i] = x[i - d] * gain;
  }
  return out;
}

Float64List add(Float64List a, Float64List b) =>
    Float64List.fromList([for (var i = 0; i < a.length; i++) a[i] + b[i]]);

double db(Uint8List p) => 10 * math.log(pcmEnergy(p) + 1e-12) / math.ln10;

/// Runs [mic] and [sys] through the gate in 100 ms chunks.
Uint8List gateAll(EchoGate g, Float64List mic, Float64List sys) {
  final m = pcm(mic);
  final s = pcm(sys);
  final out = BytesBuilder();
  const chunk = rate ~/ 10 * 2;
  for (var at = 0; at < m.length; at += chunk) {
    final end = math.min(m.length, at + chunk);
    out.add(
      g.process(
        Uint8List.sublistView(m, at, end),
        Uint8List.sublistView(s, at, end),
      ),
    );
  }
  return out.takeBytes();
}

Uint8List tail(Uint8List p, double seconds) =>
    Uint8List.sublistView(p, p.length - (seconds * rate).round() * 2);

void main() {
  test('turns down the loudspeaker echo once it has learnt it', () {
    final sys = talk(12);
    final mic = echoOf(sys);
    final out = gateAll(EchoGate(), mic, sys);
    final before = db(tail(pcm(mic), 4));
    final after = db(tail(out, 4));
    expect(before - after, greaterThan(12));
  });

  test('keeps the person at the microphone, alone or over the call', () {
    final g = EchoGate();
    // Learns the echo first.
    final sys = talk(10);
    gateAll(g, echoOf(sys), sys);
    // Then speaks while nothing plays.
    final me = talk(3, seed: 7, level: .3);
    final alone = gateAll(g, me, Float64List(me.length));
    expect((db(alone) - db(pcm(me))).abs(), lessThan(.5));
    // And over the call (louder than its echo).
    final sys2 = talk(3, seed: 3);
    final both = add(me, echoOf(sys2));
    final over = gateAll(g, both, sys2);
    expect(db(pcm(both)) - db(over), lessThan(2));
  });

  test('leaves a headphone microphone alone', () {
    final g = EchoGate();
    final sys = talk(10);
    final r = math.Random(5);
    // Speaks in the gaps of the call; the microphone hears no call at all.
    final mic = Float64List(sys.length);
    for (var i = 0; i < mic.length; i++) {
      final gap = (i % (rate * .6)) >= rate * .4;
      mic[i] = gap ? (r.nextDouble() * 2 - 1) * .2 : 0.0005;
    }
    final out = gateAll(g, mic, sys);
    // The voice survives (only the near-silence during the call is lowered).
    expect(db(pcm(mic)) - db(out), lessThan(1));
    expect(g.couplingDb, lessThan(-30));
  });

  test('the mixer hands out both sides along with the mix', () {
    final m = PcmMixer()..addSystem(pcm(Float64List.fromList([.1, .2])));
    final r = m.mix(pcm(Float64List.fromList([.3, 0, 0])));
    expect(r.system.length, r.mic.length);
    expect(r.mixed.length, 6);
    expect(ByteData.sublistView(r.system).getInt16(0, Endian.little), 3277);
  });

  test('levels round trip and tell the sides apart', () async {
    final dir = await Directory.systemTemp.createTemp('lvl');
    addTearDown(() => dir.delete(recursive: true));
    final w = ChannelLevels('${dir.path}/$channelLevelsFile');
    await w.open();
    final loud = pcm(talk(2, level: .3));
    final quiet = Uint8List(loud.length);
    // 2 s me, 4 s the call, 2 s silence.
    w.add(loud, quiet, loud.length);
    w.add(quiet, loud, loud.length);
    w.add(quiet, loud, loud.length);
    w.add(null, null, loud.length);
    await w.close();
    final l = (await SideLevels.read('${dir.path}/$channelLevelsFile'))!;
    expect(l.length, 80);
    expect(l.sideOf(0, 2), 'mic');
    expect(l.sideOf(2, 4), 'system');
    expect(l.sideOf(6.1, 8), isNull);
    expect(l.hasSystem, isTrue);
  });

  SideLevels levels(List<(double, double, String)> spans, double total) {
    final n = (total * 10).round();
    final mic = Int8List(n)..fillRange(0, n, -90);
    final sys = Int8List(n)..fillRange(0, n, -90);
    for (final (a, b, side) in spans) {
      for (var i = (a * 10).round(); i < (b * 10).round(); i++) {
        (side == 'mic' ? mic : sys)[i] = -20;
      }
    }
    return SideLevels(mic, sys);
  }

  Segment seg(String sp, double a, double b) =>
      Segment(speaker: sp, text: 'x', start: a, end: b);

  test('labels me and the call, and splits a label given to both', () {
    final l = levels([
      (0, 5, 'mic'),
      (5, 15, 'system'),
      (15, 20, 'mic'),
      (20, 25, 'system'),
    ], 30);
    // Recognition gave the second call line to A (the person at the mic).
    final r = labelBySide([
      seg('A', 0, 5),
      seg('B', 5, 15),
      seg('A', 15, 20),
      seg('A', 20, 25),
    ], l);
    expect(r.segments.map((s) => s.speaker), ['A', 'B', 'A', 'B']);
    expect(r.sides, {'A': sideMe, 'B': sideRemote});
  });

  test('a mixed label without a side of its own gets a new one', () {
    final l = levels([
      (0, 10, 'mic'),
      (10, 13, 'system'),
      (13, 16, 'system'),
    ], 20);
    final r = labelBySide([
      seg('A', 0, 10),
      seg('A', 10, 13),
      seg('B', 13, 14),
      seg('C', 14, 16),
    ], l);
    // B and C are both remote, so A's call line gets a new label.
    expect(r.segments[1].speaker, 'D');
    expect(r.sides['A'], sideMe);
    expect(r.sides['D'], sideRemote);
  });

  test('does nothing when the device played nothing', () {
    final l = levels([(0, 10, 'mic')], 10);
    final segs = [seg('A', 0, 5), seg('B', 5, 10)];
    final r = labelBySide(segs, l);
    expect(r.segments, same(segs));
    expect(r.sides, isEmpty);
  });

  test('speaker sides survive saving', () {
    final m = Meeting(
      id: '1',
      title: 't',
      createdAt: DateTime(2026),
      audioFile: 'audio.wav',
      speakerSide: {'A': sideMe},
    );
    expect(Meeting.fromJson(m.toJson()).speakerSide, {'A': sideMe});
  });
}
