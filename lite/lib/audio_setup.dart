import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'i18n.dart';
import 'native.dart';
import 'settings.dart';

/// Android's microphone sources (MediaRecorder.AudioSource).
class AndroidSource {
  static const mic = 1;
  static const camcorder = 5;
  static const voiceRecognition = 6;
  static const voiceCommunication = 7;
  static const unprocessed = 9;

  static String name(int s) => switch (s) {
        mic => 'mic',
        camcorder => 'camcorder',
        voiceRecognition => 'voiceRecognition',
        voiceCommunication => 'voiceCommunication',
        unprocessed => 'unprocessed',
        _ => 'other',
      };
}

/// How strong the phone is, for how much sound cleaning it can take.
enum DeviceTier { low, mid, high }

/// What this phone's microphones and chips can do. Read once at start and
/// kept, so the record screen has it at once.
class DeviceAudio {
  const DeviceAudio({
    this.sdk = 0,
    this.unprocessed = false,
    this.noiseSuppressor = false,
    this.autoGain = false,
    this.echoCanceler = false,
    this.builtinMics = -1,
    this.cores = 0,
    this.ramMb = 0,
    this.lowRam = false,
    this.known = false,
  });

  final int sdk;

  /// Raw microphone sound with no processing (Android 7+, most phones).
  final bool unprocessed;

  /// The phone's own noise suppressor, automatic gain and echo canceller.
  final bool noiseSuppressor;
  final bool autoGain;
  final bool echoCanceler;

  /// Microphones built into the phone; -1 where Android doesn't say
  /// (before Android 9).
  final int builtinMics;
  final int cores;
  final int ramMb;
  final bool lowRam;

  /// False until the phone has been asked (and on other platforms).
  final bool known;

  /// Low: Android Go, under about 3 GB of memory or 4 cores or fewer.
  /// High: about 6 GB or more and 8 cores. Mid: the rest. Unknown phones
  /// count as mid.
  DeviceTier get tier {
    if (!known) return DeviceTier.mid;
    if (lowRam || ramMb < 3000 || cores <= 4) return DeviceTier.low;
    if (ramMb >= 5000 && cores >= 8) return DeviceTier.high;
    return DeviceTier.mid;
  }

  /// Only one microphone: sound from across a room will be weak whatever
  /// the app does.
  bool get singleMic => builtinMics == 1;

  factory DeviceAudio.fromMap(Map<String, dynamic> m) => DeviceAudio(
        sdk: (m['sdk'] as num?)?.toInt() ?? 0,
        unprocessed: m['unprocessed'] == true,
        noiseSuppressor: m['noiseSuppressor'] == true,
        autoGain: m['autoGain'] == true,
        echoCanceler: m['echoCanceler'] == true,
        builtinMics: (m['builtinMics'] as num?)?.toInt() ?? -1,
        cores: (m['cores'] as num?)?.toInt() ?? 0,
        ramMb: (m['ramMb'] as num?)?.toInt() ?? 0,
        lowRam: m['lowRam'] == true,
        known: true,
      );

  Map<String, dynamic> toMap() => {
        'sdk': sdk,
        'unprocessed': unprocessed,
        'noiseSuppressor': noiseSuppressor,
        'autoGain': autoGain,
        'echoCanceler': echoCanceler,
        'builtinMics': builtinMics,
        'cores': cores,
        'ramMb': ramMb,
        'lowRam': lowRam,
      };

  /// This phone, as last read.
  static DeviceAudio current = const DeviceAudio();

  /// Reads the phone (or the kept copy when the phone can't be asked).
  static Future<DeviceAudio> load() async {
    final m = await Native.deviceAudio();
    if (m != null) {
      current = DeviceAudio.fromMap(m);
      await Settings.setDeviceAudioJson(jsonEncode(current.toMap()));
    } else if (Settings.deviceAudioJson.isNotEmpty) {
      try {
        current = DeviceAudio.fromMap(
          (jsonDecode(Settings.deviceAudioJson) as Map).cast<String, dynamic>(),
        );
      } catch (_) {}
    }
    return current;
  }
}

/// Where the people speaking are.
enum MicMode {
  /// One to three people close to the phone, or a headset.
  near,

  /// A meeting room, people around a table, some far from the phone.
  far,
}

/// How to record and clean the sound on this phone in this mode.
class MicPlan {
  const MicPlan({
    required this.source,
    required this.noiseSuppressor,
    required this.autoGain,
    required this.maxGainDb,
  });

  /// Android source to ask for (the phone may fall back to a plainer one).
  final int source;

  /// The phone's own noise suppressor and automatic gain, while recording.
  final bool noiseSuppressor;
  final bool autoGain;

  /// How much quiet, far voices may be raised before transcription.
  final double maxGainDb;

  @override
  String toString() =>
      'MicPlan(${AndroidSource.name(source)}, ns: $noiseSuppressor, '
      'agc: $autoGain, +${maxGainDb}dB)';
}

/// The best way to record on [d] in [mode].
///
/// Near, or with a microphone plugged in: the voice recognition source,
/// which phones tune for speech close by and leave mostly unprocessed for
/// transcription. No extra phone effects: the app cleans the sound itself
/// before transcribing.
///
/// Far: phones with more than one microphone record the room through the
/// camcorder source, which phones tune to pick up everything around them.
/// A phone with a single microphone stays on voice recognition. The phone's
/// automatic gain helps where it has one, and the app raises quiet voices
/// more before transcribing.
MicPlan micPlan(DeviceAudio d, MicMode mode, {bool external = false}) {
  if (external || mode == MicMode.near) {
    return const MicPlan(
      source: AndroidSource.voiceRecognition,
      noiseSuppressor: false,
      autoGain: false,
      maxGainDb: 12,
    );
  }
  return MicPlan(
    source: d.singleMic ? AndroidSource.voiceRecognition : AndroidSource.camcorder,
    noiseSuppressor: false,
    autoGain: d.autoGain,
    maxGainDb: 24,
  );
}

/// Whether to suggest a separate microphone before recording.
bool suggestExternalMic(DeviceAudio d, MicMode mode, {bool external = false}) =>
    !external && mode == MicMode.far && (d.singleMic || d.tier == DeviceTier.low);

/// Sound cleaning before transcription, by how strong the phone is.
class CleanPlan {
  const CleanPlan({required this.denoise, required this.threads});

  /// Run the noise-removal model (it is small; only very weak phones that
  /// turn out too slow skip it, see [tooSlow]).
  final bool denoise;
  final int threads;

  /// The model took more than this share of the sound's length: the rest
  /// of the meeting is transcribed with level evening only.
  static const tooSlow = 0.35;
}

CleanPlan cleanPlan(DeviceTier tier) => switch (tier) {
      DeviceTier.low => const CleanPlan(denoise: true, threads: 1),
      DeviceTier.mid => const CleanPlan(denoise: true, threads: 2),
      DeviceTier.high => const CleanPlan(denoise: true, threads: 2),
    };

/// Evens out the level so quiet and far voices come up to about the same
/// loudness as near ones, without raising silence and background hiss.
///
/// Looks at the loudness of every 0.25 s; where there is sound above the
/// noise gate, it raises it toward [targetRms] by at most [maxGainDb] (and
/// never lowers it by more than 6 dB). Changes glide over the window so
/// they can't be heard as jumps, and peaks are rounded off softly instead of
/// clipping.
Float32List evenLevel(
  Float32List x, {
  int sampleRate = 16000,
  double targetRms = 0.1,
  double maxGainDb = 12,
  double gateRms = 0.003,
}) {
  final out = Float32List(x.length);
  if (x.isEmpty) return out;
  final win = (sampleRate / 4).round();
  final maxGain = math.pow(10, maxGainDb / 20).toDouble();
  const minGain = 0.5; // -6 dB
  final n = (x.length + win - 1) ~/ win;
  final gains = List<double>.filled(n, 1);
  for (var w = 0; w < n; w++) {
    final a = w * win;
    final b = math.min(x.length, a + win);
    var s = 0.0;
    for (var i = a; i < b; i++) {
      s += x[i] * x[i];
    }
    final rms = math.sqrt(s / (b - a));
    gains[w] = rms < gateRms ? 1 : (targetRms / rms).clamp(minGain, maxGain);
  }
  // Smooth: rise slowly (so a word's start isn't boosted into a click),
  // fall fast (so a loud voice after a quiet one isn't blasted).
  for (var w = 1; w < n; w++) {
    final prev = gains[w - 1];
    if (gains[w] > prev) gains[w] = prev + (gains[w] - prev) * 0.5;
  }
  for (var i = 0; i < x.length; i++) {
    // Glide between window centres.
    final pos = i / win - 0.5;
    final w0 = pos.floor().clamp(0, n - 1);
    final w1 = (w0 + 1).clamp(0, n - 1);
    final f = (pos - w0).clamp(0.0, 1.0);
    final g = gains[w0] + (gains[w1] - gains[w0]) * f;
    out[i] = _soft(x[i] * g);
  }
  return out;
}

/// Leaves everything under 0.8 alone and bends louder peaks smoothly
/// toward 1 instead of cutting them off.
double _soft(double v) {
  const k = 0.8;
  final a = v.abs();
  if (a <= k) return v;
  final y = k + (1 - k) * _tanh((a - k) / (1 - k));
  return v < 0 ? -y : y;
}

double _tanh(double x) {
  final e = math.exp(2 * x);
  return (e - 1) / (e + 1);
}

/// "This phone: 3 microphones, powerful processor." for the screens.
String deviceLine(DeviceAudio d) {
  if (!d.known) return t('mic.device_unknown');
  final mics = d.builtinMics < 0
      ? t('mic.mics_unknown')
      : d.builtinMics == 1
          ? t('mic.mics_1')
          : t('mic.mics_n', {'n': d.builtinMics});
  return t('mic.device', {'mics': mics, 'tier': t('mic.tier_${d.tier.name}')});
}
