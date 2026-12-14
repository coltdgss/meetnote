import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'langs.dart';
import 'models.dart';
import 'native.dart';
import 'packs.dart';
import 'recorder.dart';
import 'settings.dart';
import 'store.dart';
import 'wav.dart';
import 'i18n.dart';

/// Which engine writes the words.
enum Engine { os, vi, dolphin, qwen }

String engineLabel(Engine e) => switch (e) {
      Engine.os => t('engine.os'),
      Engine.vi => packVi.title,
      Engine.dolphin => packDolphin.title,
      Engine.qwen => packQwen.title,
    };

Pack? packOf(Engine e) => switch (e) {
      Engine.os => null,
      Engine.vi => packVi,
      Engine.dolphin => packDolphin,
      Engine.qwen => packQwen,
    };

/// Engines that can transcribe [lang] right now, best first: the phone's
/// own recogniser when it already has the language, then the app's packs
/// that are downloaded.
List<Engine> enginesFor(String lang, OsSpeech os) {
  final out = <Engine>[];
  if (os.has(langOf(lang).locale)) out.add(Engine.os);
  if (lang == 'vi' && Packs.installed(packVi)) out.add(Engine.vi);
  if (qwenLangs.contains(lang) && Packs.installed(packQwen)) {
    out.add(Engine.qwen);
  }
  if (dolphinLangs.contains(lang) && Packs.installed(packDolphin)) {
    out.add(Engine.dolphin);
  }
  return out;
}

/// The pack to suggest when no engine can do [lang] yet.
Pack? suggestPack(String lang) {
  if (lang == 'vi') return packVi;
  if (dolphinLangs.contains(lang)) return packDolphin;
  if (qwenLangs.contains(lang)) return packQwen;
  return null;
}

/// One transcription at a time, followed by the screens.
class TranscribeJob {
  static final current = ValueNotifier<TranscribeJob?>(null);

  TranscribeJob(this.meeting, this.engine);
  final Meeting meeting;
  final Engine engine;
  final progress = ValueNotifier<double>(0);
  final message = ValueNotifier<String>(t('transcribe.preparing'));
  bool _cancel = false;
  void cancel() => _cancel = true;

  static Future<void> start(Meeting m, Engine e) async {
    if (current.value != null) {
      throw StateError(t('transcribe.busy'));
    }
    final job = TranscribeJob(m, e);
    current.value = job;
    m.status = 'transcribing';
    await Store.i.save(m);
    await KeepAwake.start(t('notif.transcribing'));
    try {
      final segs = await job._run();
      if (job._cancel) {
        m.status = Store.i.hasOriginal(m) ? 'done' : 'recorded';
      } else {
        m.engine = engineLabel(e);
        m.status = 'done';
        await Store.i.saveNewTranscript(m, segs);
      }
      await Store.i.save(m);
    } catch (err) {
      m.status = 'failed';
      await Store.i.save(m);
      job.message.value = t('common.error', {'e': err});
      rethrow;
    } finally {
      if (e == Engine.os) await Native.osRelease();
      await KeepAwake.stop();
      current.value = null;
    }
  }

  Future<List<Segment>> _run() async {
    final parts = Store.i.audioParts(meeting);
    if (parts.isEmpty) throw StateError(t('meeting.no_audio'));
    final total = parts.fold<double>(0, (s, f) => s + wavSeconds(f.path));
    final cfg = _WorkerConfig(
      vad: await Packs.vadModel(),
      engine: engine.name,
      model: engine == Engine.os ? '' : Packs.path(packOf(engine)!),
      speaker: Settings.splitSpeakers && Packs.installed(packSpeaker)
          ? Packs.path(packSpeaker)
          : '',
    );
    final locale = langOf(meeting.language).locale;
    final rx = ReceivePort();
    final iso = await Isolate.spawn(_worker, [rx.sendPort, cfg.toList()]);
    final events = StreamIterator(rx);
    final raw = <_Raw>[];
    try {
      if (!await events.moveNext()) throw StateError('worker');
      final toWorker = events.current as SendPort;
      var offset = 0.0;
      for (final (i, part) in parts.indexed) {
        if (_cancel) break;
        message.value = t('transcribe.part', {'i': i + 1, 'n': parts.length});
        final len = wavSeconds(part.path);
        toWorker.send([part.path, offset]);
        while (await events.moveNext()) {
          final ev = events.current;
          if (ev is String) throw StateError(ev);
          if (ev == null) break; // part finished
          final m = ev as List;
          final start = m[0] as double;
          final end = m[1] as double;
          var text = m[2] as String;
          final emb = (m[3] as List?)?.cast<double>();
          if (engine == Engine.os) {
            final pcm = (m[4] as TransferableTypedData)
                .materialize()
                .asUint8List();
            try {
              text = await Native.osTranscribe(pcm, locale);
            } catch (e) {
              text = '';
              debugPrint('os stt: $e');
            }
          }
          if (text.trim().isNotEmpty) {
            raw.add(_Raw(start, end, text.trim(), emb));
          }
          progress.value =
              total == 0 ? 0 : math.min(1, (end) / total);
          if (_cancel) break;
        }
        offset += len;
      }
      toWorker.send(null);
    } finally {
      rx.close();
      iso.kill(priority: Isolate.beforeNextEvent);
    }
    message.value = t('transcribe.speakers');
    return _assemble(raw);
  }

  /// Groups voices into speakers and joins short lines of the same speaker.
  static List<Segment> _assemble(List<_Raw> raw) {
    final speakers = _cluster([for (final r in raw) r.emb]);
    final segs = <Segment>[];
    for (final (i, r) in raw.indexed) {
      final sp = speakers[i];
      final last = segs.isEmpty ? null : segs.last;
      if (last != null &&
          last.speaker == sp &&
          r.start - last.end < 0.8 &&
          r.end - last.start < 30) {
        last.text = '${last.text} ${r.text}';
        last.end = r.end;
      } else {
        segs.add(Segment(start: r.start, end: r.end, text: r.text, speaker: sp));
      }
    }
    return segs;
  }

  /// Speaker numbers (1, 2, ...) from voice prints; pieces too short for a
  /// print take the speaker before them. All 0 when there are no prints.
  static List<int> _cluster(List<List<double>?> embs) {
    if (embs.every((e) => e == null)) return List.filled(embs.length, 0);
    final centroids = <List<double>>[];
    final counts = <int>[];
    final out = List<int>.filled(embs.length, 0);
    const threshold = 0.5;
    for (final (i, e) in embs.indexed) {
      if (e == null) continue;
      final v = _norm(e);
      var best = -1;
      var bestSim = -1.0;
      for (final (k, c) in centroids.indexed) {
        final s = _dot(v, _norm(c));
        if (s > bestSim) {
          bestSim = s;
          best = k;
        }
      }
      if (best >= 0 && bestSim >= threshold) {
        final c = centroids[best];
        final n = counts[best];
        for (var j = 0; j < c.length; j++) {
          c[j] = (c[j] * n + v[j]) / (n + 1);
        }
        counts[best] = n + 1;
        out[i] = best + 1;
      } else {
        centroids.add(List.of(v));
        counts.add(1);
        out[i] = centroids.length;
      }
    }
    var prev = 0;
    for (var i = 0; i < out.length; i++) {
      if (out[i] == 0) {
        out[i] = prev;
      } else {
        prev = out[i];
      }
    }
    final firstKnown = out.firstWhere((s) => s > 0, orElse: () => 0);
    for (var i = 0; i < out.length && out[i] == 0; i++) {
      out[i] = firstKnown;
    }
    return out;
  }

  static List<double> _norm(List<double> v) {
    var s = 0.0;
    for (final x in v) {
      s += x * x;
    }
    final n = math.sqrt(s);
    return n == 0 ? v : [for (final x in v) x / n];
  }

  static double _dot(List<double> a, List<double> b) {
    var s = 0.0;
    for (var i = 0; i < a.length && i < b.length; i++) {
      s += a[i] * b[i];
    }
    return s;
  }
}

class _Raw {
  _Raw(this.start, this.end, this.text, this.emb);
  final double start;
  final double end;
  final String text;
  final List<double>? emb;
}

class _WorkerConfig {
  _WorkerConfig({
    required this.vad,
    required this.engine,
    required this.model,
    required this.speaker,
  });
  final String vad;
  final String engine;
  final String model;
  final String speaker;
  List<String> toList() => [vad, engine, model, speaker];
}

sherpa.OfflineRecognizer? _recognizer(String engine, String dir) {
  sherpa.OfflineModelConfig model;
  switch (engine) {
    case 'vi':
      model = sherpa.OfflineModelConfig(
        transducer: sherpa.OfflineTransducerModelConfig(
          encoder: '$dir/encoder-epoch-12-avg-8.int8.onnx',
          decoder: '$dir/decoder-epoch-12-avg-8.onnx',
          joiner: '$dir/joiner-epoch-12-avg-8.int8.onnx',
        ),
        tokens: '$dir/tokens.txt',
        numThreads: 4,
        debug: false,
      );
    case 'dolphin':
      model = sherpa.OfflineModelConfig(
        dolphin: sherpa.OfflineDolphinModelConfig(model: '$dir/model.int8.onnx'),
        tokens: '$dir/tokens.txt',
        numThreads: 4,
        debug: false,
      );
    case 'qwen':
      model = sherpa.OfflineModelConfig(
        qwen3Asr: sherpa.OfflineQwen3AsrModelConfig(
          convFrontend: '$dir/conv_frontend.onnx',
          encoder: '$dir/encoder.int8.onnx',
          decoder: '$dir/decoder.int8.onnx',
          tokenizer: '$dir/tokenizer',
        ),
        tokens: '',
        numThreads: 4,
        debug: false,
      );
    default:
      return null;
  }
  return sherpa.OfflineRecognizer(sherpa.OfflineRecognizerConfig(model: model));
}

/// Runs on its own isolate: finds speech with the VAD, takes a voice print
/// of each piece and, for the app's own engines, writes its words. For the
/// phone's recogniser it sends the piece's audio back instead.
/// Sends: its SendPort; then per piece [start, end, text, emb?, pcm?];
/// null after each part; a String on error.
Future<void> _worker(List<Object> args) async {
  final out = args[0] as SendPort;
  final c = (args[1] as List).cast<String>();
  final rx = ReceivePort();
  out.send(rx.sendPort);
  late final sherpa.VoiceActivityDetector vad;
  sherpa.OfflineRecognizer? rec;
  sherpa.SpeakerEmbeddingExtractor? ex;
  try {
    sherpa.initBindings();
    vad = sherpa.VoiceActivityDetector(
      config: sherpa.VadModelConfig(
        sileroVad: sherpa.SileroVadModelConfig(
          model: c[0],
          minSilenceDuration: 0.4,
          minSpeechDuration: 0.25,
          maxSpeechDuration: 20,
        ),
        numThreads: 1,
        debug: false,
      ),
      bufferSizeInSeconds: 60,
    );
    rec = _recognizer(c[1], c[2]);
    if (c[3].isNotEmpty) {
      ex = sherpa.SpeakerEmbeddingExtractor(
        config: sherpa.SpeakerEmbeddingExtractorConfig(
          model: c[3],
          numThreads: 2,
          debug: false,
        ),
      );
    }
  } catch (e) {
    out.send('model: $e');
    return;
  }
  final v = vad;
  final r = rec;
  final x = ex;

  void handle(sherpa.SpeechSegment seg, double offset) {
    final samples = seg.samples;
    final start = offset + seg.start / sampleRate;
    final end = start + samples.length / sampleRate;
    var text = '';
    if (r != null) {
      final s = r.createStream();
      s.acceptWaveform(samples: samples, sampleRate: sampleRate);
      r.decode(s);
      text = r.getResult(s).text;
      s.free();
    }
    List<double>? emb;
    if (x != null && samples.length >= sampleRate) {
      final s = x.createStream();
      s.acceptWaveform(samples: samples, sampleRate: sampleRate);
      s.inputFinished();
      if (x.isReady(s)) emb = x.compute(s).toList();
      s.free();
    }
    out.send([
      start,
      end,
      text,
      emb,
      if (r == null) TransferableTypedData.fromList([toPcm16(samples)]),
    ]);
  }

  await for (final msg in rx) {
    if (msg == null) break;
    final job = msg as List;
    final path = job[0] as String;
    final offset = job[1] as double;
    try {
      final samples = readWavSamples(path);
      v.reset();
      const win = 512;
      for (var i = 0; i + win <= samples.length; i += win) {
        v.acceptWaveform(Float32List.sublistView(samples, i, i + win));
        while (!v.isEmpty()) {
          handle(v.front(), offset);
          v.pop();
        }
      }
      v.flush();
      while (!v.isEmpty()) {
        handle(v.front(), offset);
        v.pop();
      }
      out.send(null);
    } catch (e) {
      out.send('$e');
    }
  }
  r?.free();
  x?.free();
  v.free();
  rx.close();
}
