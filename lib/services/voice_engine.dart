/// On-device voice prints: downloads the speaker model once, decodes meeting
/// audio through the system's own decoder (Android MediaCodec, Windows
/// Media Foundation) and turns speech into embeddings with
/// sherpa-onnx. Nothing is sent to any server.
library;

import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../edition.dart';
import 'voice_match.dart';

/// 3D-Speaker CAM++ (Chinese + English training data, works on any language
/// since it models the voice, not the words). Apache-2.0.
const voiceModelId = 'campplus_zh_en_common_advanced';
const voiceModelUrl =
    'https://github.com/k2-fsa/sherpa-onnx/releases/download/'
    'speaker-recongition-models/'
    '3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx';
const voiceModelBytes = 28281165;

/// Computes one embedding for 16 kHz mono speech. Runs anywhere sherpa-onnx
/// loads, including inside a background isolate and host tests.
List<double> computeEmbedding(String modelPath, Float32List samples) {
  sherpa.initBindings();
  final ex = sherpa.SpeakerEmbeddingExtractor(
    config: sherpa.SpeakerEmbeddingExtractorConfig(
      model: modelPath,
      numThreads: 2,
      debug: false,
    ),
  );
  final stream = ex.createStream();
  try {
    stream.acceptWaveform(samples: samples, sampleRate: 16000);
    stream.inputFinished();
    if (!ex.isReady(stream)) throw StateError('too_short');
    return ex.compute(stream).toList();
  } finally {
    stream.free();
    ex.free();
  }
}

/// Embeddings of many pieces of speech with the model loaded once; null
/// for a piece too short to say anything about the voice.
List<List<double>?> computeEmbeddings(
  String modelPath,
  List<Float32List> pieces,
) {
  sherpa.initBindings();
  final ex = sherpa.SpeakerEmbeddingExtractor(
    config: sherpa.SpeakerEmbeddingExtractorConfig(
      model: modelPath,
      numThreads: 2,
      debug: false,
    ),
  );
  try {
    return [
      for (final samples in pieces)
        () {
          final stream = ex.createStream();
          try {
            stream.acceptWaveform(samples: samples, sampleRate: 16000);
            stream.inputFinished();
            if (!ex.isReady(stream)) return null;
            return ex.compute(stream).toList();
          } finally {
            stream.free();
          }
        }(),
    ];
  } finally {
    ex.free();
  }
}

class VoiceEngine extends ChangeNotifier {
  VoiceEngine._();
  static final VoiceEngine instance = VoiceEngine._();

  static const _channel = MethodChannel('meetnote/audio');

  /// 0-1 while the model downloads, null otherwise.
  double? downloading;

  Future<File> modelFile() async {
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/voice',
    );
    await dir.create(recursive: true);
    return File('${dir.path}/$voiceModelId.onnx');
  }

  Future<bool> ready() async {
    if (!voicePrintsAllowed) return false;
    final f = await modelFile();
    return await f.exists() && await f.length() == voiceModelBytes;
  }

  /// Downloads the model (about 28 MB) once.
  Future<void> download() async {
    if (!voicePrintsAllowed || downloading != null) return;
    downloading = 0;
    notifyListeners();
    final f = await modelFile();
    final tmp = File('${f.path}.part');
    final client = http.Client();
    try {
      final res = await client.send(
        http.Request('GET', Uri.parse(voiceModelUrl)),
      );
      if (res.statusCode != 200) {
        throw HttpException('(HTTP ${res.statusCode})');
      }
      final sink = tmp.openWrite();
      var got = 0;
      await for (final chunk in res.stream) {
        sink.add(chunk);
        got += chunk.length;
        downloading = got / voiceModelBytes;
        notifyListeners();
      }
      await sink.close();
      if (await tmp.length() != voiceModelBytes) {
        throw const HttpException('cut off');
      }
      await tmp.rename(f.path);
    } finally {
      client.close();
      if (await tmp.exists()) await tmp.delete();
      downloading = null;
      notifyListeners();
    }
  }

  /// Embedding of 16 kHz mono samples, computed off the UI thread.
  Future<List<double>> embed(Float32List samples) async {
    final path = (await modelFile()).path;
    return _runEmbed(path, samples);
  }

  /// Embeddings of many pieces at once, in one background task that loads
  /// the model once (a long meeting has well over a thousand lines).
  Future<List<List<double>?>> embedMany(List<Float32List> pieces) async {
    final path = (await modelFile()).path;
    return _runEmbedMany(path, pieces);
  }

  /// Embedding of a 16-bit WAV file (voice samples recorded in the app).
  Future<List<double>> embedWav(String path) async {
    final wav = parseWav(await File(path).readAsBytes());
    if (wav == null) throw const FormatException('bad wav');
    final pcm = wav.rate == 16000
        ? wav.samples
        : resampleLinear(wav.samples, wav.rate, 16000);
    return embed(pcm);
  }

  /// 16 kHz mono samples of the given time ranges of any audio file the system
  /// can play (Ogg Opus, AAC, MP3, WAV...), joined together.
  Future<Float32List> decodeRanges(
    String path,
    List<(double, double)> ranges,
  ) async {
    final bytes = await _channel.invokeMethod<Uint8List>('decodeRanges', {
      'path': path,
      'ranges': [
        for (final r in ranges) [r.$1, r.$2],
      ],
    });
    if (bytes == null || bytes.isEmpty) return Float32List(0);
    // Little-endian 16-bit PCM from the platform side.
    final d = ByteData.sublistView(bytes);
    final out = Float32List(bytes.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = d.getInt16(i * 2, Endian.little) / 32768.0;
    }
    return out;
  }
}

/// Simple linear resampling, good enough for voice prints.
Float32List resampleLinear(Float32List x, int from, int to) {
  if (from == to || x.isEmpty) return x;
  final n = (x.length * to / from).floor();
  final out = Float32List(n);
  final step = from / to;
  for (var i = 0; i < n; i++) {
    final p = i * step;
    final j = p.floor();
    final f = p - j;
    final a = x[j];
    final b = j + 1 < x.length ? x[j + 1] : a;
    out[i] = a + (b - a) * f;
  }
  return out;
}

// Started from top-level functions so the closure cannot carry `this` (a
// ChangeNotifier with widget listeners) into Isolate.run.
Future<List<double>> _runEmbed(String path, Float32List samples) =>
    Isolate.run(() => computeEmbedding(path, samples));

Future<List<List<double>?>> _runEmbedMany(
  String path,
  List<Float32List> pieces,
) => Isolate.run(() => computeEmbeddings(path, pieces));
