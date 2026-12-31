import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote_lite/audio_setup.dart';
import 'package:meetnote_lite/models.dart';
import 'package:meetnote_lite/recorder.dart' show statProfile;
import 'package:meetnote_lite/stats.dart';

double rms(Float32List x, [int a = 0, int? b]) {
  b ??= x.length;
  var s = 0.0;
  for (var i = a; i < b; i++) {
    s += x[i] * x[i];
  }
  return math.sqrt(s / (b - a));
}

Float32List tone(double amp, double seconds, {int rate = 16000}) {
  final n = (seconds * rate).round();
  return Float32List.fromList([
    for (var i = 0; i < n; i++) amp * math.sin(2 * math.pi * 220 * i / rate),
  ]);
}

const flagship = DeviceAudio(
  sdk: 35,
  unprocessed: true,
  noiseSuppressor: true,
  autoGain: true,
  echoCanceler: true,
  builtinMics: 3,
  cores: 8,
  ramMb: 11500,
  known: true,
);

const budget = DeviceAudio(
  sdk: 29,
  autoGain: true,
  builtinMics: 1,
  cores: 4,
  ramMb: 2000,
  lowRam: true,
  known: true,
);

const midPhone = DeviceAudio(
  sdk: 33,
  autoGain: false,
  builtinMics: 2,
  cores: 8,
  ramMb: 4000,
  known: true,
);

void main() {
  group('evenLevel', () {
    test('raises a quiet, far voice toward the target', () {
      final quiet = tone(0.01, 3);
      final out = evenLevel(quiet, maxGainDb: 24);
      expect(out.length, quiet.length);
      // Ignore the first second while the gain rises.
      expect(rms(out, 16000), greaterThan(rms(quiet, 16000) * 5));
      expect(rms(out, 16000), lessThan(0.15));
    });

    test('the near limit raises less than the far one', () {
      final quiet = tone(0.01, 3);
      final near = rms(evenLevel(quiet, maxGainDb: 12), 16000);
      final far = rms(evenLevel(quiet, maxGainDb: 24), 16000);
      expect(far, greaterThan(near * 2));
    });

    test('leaves silence and faint hiss alone', () {
      final hiss = tone(0.001, 2);
      final out = evenLevel(hiss, maxGainDb: 24);
      for (var i = 0; i < hiss.length; i += 97) {
        expect(out[i], closeTo(hiss[i], 1e-6));
      }
    });

    test('never goes past full scale, even on loud input', () {
      final loud = tone(0.99, 1);
      final out = evenLevel(loud, maxGainDb: 24);
      expect(out.every((v) => v.abs() <= 1.0), isTrue);
    });

    test('empty sound stays empty', () {
      expect(evenLevel(Float32List(0)), isEmpty);
    });
  });

  group('phone strength', () {
    test('Android Go and small phones are low', () {
      expect(budget.tier, DeviceTier.low);
      expect(
        const DeviceAudio(cores: 8, ramMb: 6000, lowRam: true, known: true).tier,
        DeviceTier.low,
      );
      expect(const DeviceAudio(cores: 4, ramMb: 8000, known: true).tier, DeviceTier.low);
    });

    test('middle and flagship phones', () {
      expect(midPhone.tier, DeviceTier.mid);
      expect(flagship.tier, DeviceTier.high);
    });

    test('a phone that was never asked counts as mid', () {
      expect(const DeviceAudio().tier, DeviceTier.mid);
    });

    test('kept copy reads back the same', () {
      final back = DeviceAudio.fromMap(flagship.toMap());
      expect(back.toMap(), flagship.toMap());
      expect(back.known, isTrue);
      expect(back.tier, DeviceTier.high);
    });

    test('older Android with no microphone count', () {
      final d = DeviceAudio.fromMap({'sdk': 26, 'cores': 8, 'ramMb': 4000});
      expect(d.builtinMics, -1);
      expect(d.singleMic, isFalse);
    });
  });

  group('micPlan', () {
    test('near uses voice recognition with no phone effects', () {
      for (final d in [flagship, budget, midPhone, const DeviceAudio()]) {
        final p = micPlan(d, MicMode.near);
        expect(p.source, AndroidSource.voiceRecognition);
        expect(p.noiseSuppressor, isFalse);
        expect(p.autoGain, isFalse);
        expect(p.maxGainDb, 12);
      }
    });

    test('far on a phone with several mics records the room', () {
      final p = micPlan(flagship, MicMode.far);
      expect(p.source, AndroidSource.camcorder);
      expect(p.autoGain, isTrue);
      expect(p.maxGainDb, 24);
      expect(micPlan(midPhone, MicMode.far).autoGain, isFalse);
    });

    test('far on a single-mic phone stays on voice recognition', () {
      final p = micPlan(budget, MicMode.far);
      expect(p.source, AndroidSource.voiceRecognition);
      expect(p.maxGainDb, 24);
    });

    test('a plugged-in mic is treated as near', () {
      final p = micPlan(flagship, MicMode.far, external: true);
      expect(p.source, AndroidSource.voiceRecognition);
      expect(p.maxGainDb, 12);
    });
  });

  group('external mic hint', () {
    test('shown for far mode on weak or single-mic phones', () {
      expect(suggestExternalMic(budget, MicMode.far), isTrue);
      expect(
        suggestExternalMic(
          const DeviceAudio(builtinMics: 1, cores: 8, ramMb: 8000, known: true),
          MicMode.far,
        ),
        isTrue,
      );
    });

    test('not shown near, on strong phones, or with a mic plugged in', () {
      expect(suggestExternalMic(budget, MicMode.near), isFalse);
      expect(suggestExternalMic(flagship, MicMode.far), isFalse);
      expect(suggestExternalMic(budget, MicMode.far, external: true), isFalse);
    });
  });

  test('cleaning plan by phone strength', () {
    expect(cleanPlan(DeviceTier.low).threads, 1);
    expect(cleanPlan(DeviceTier.mid).threads, 2);
    expect(cleanPlan(DeviceTier.high).threads, 2);
    expect(DeviceTier.values.every((t) => cleanPlan(t).denoise), isTrue);
    expect(CleanPlan.tooSlow, lessThan(1));
  });

  group('meeting keeps its mic choices', () {
    Map<String, dynamic> base() => {
          'id': 'm1',
          'name': 'Test',
          'created': DateTime(2026, 12, 14).toIso8601String(),
        };

    test('round trip', () {
      final m = Meeting(
        id: 'm1',
        folder: '/x',
        name: 'Test',
        created: DateTime(2026, 12, 14),
        micMode: 'far',
        micSource: 'camcorder',
        cleanAudio: false,
      );
      final back = Meeting.fromJson('/x', m.toJson());
      expect(back.micMode, 'far');
      expect(back.micSource, 'camcorder');
      expect(back.cleanAudio, isFalse);
    });

    test('new meetings are cleaned by default', () {
      final m = Meeting(id: 'm1', folder: '/x', name: 'T', created: DateTime(2026));
      expect(m.cleanAudio, isTrue);
      expect(Meeting.fromJson('/x', m.toJson()).cleanAudio, isTrue);
    });

    test('meetings saved before cleaning existed are left as they were', () {
      final old = Meeting.fromJson('/x', base());
      expect(old.cleanAudio, isFalse);
      expect(old.micMode, '');
    });
  });

  test('hold-up and skipped-cleaning counters keep their detail', () {
    for (final mode in MicMode.values) {
      final kind = 'stall.${statProfile(mode)}';
      expect(Stats.keyFor(StatKey.recordGaps, kind: kind), 'recordGaps|||$kind');
      final slow = 'slow.${statProfile(mode)}';
      expect(Stats.keyFor(StatKey.denoiseSkipped, kind: slow), 'denoiseSkipped|||$slow');
    }
    expect(Stats.keyFor(StatKey.recordGaps, kind: 'restart.far_low'), 'recordGaps|||restart.far_low');
    expect(Stats.keyFor(StatKey.errors, kind: 'record.mic'), 'errors|||record.mic');
  });
}
