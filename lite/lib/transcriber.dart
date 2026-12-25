import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'audio_setup.dart';
import 'langs.dart';
import 'models.dart';
import 'native.dart';
import 'packs.dart';
import 'recorder.dart';
import 'settings.dart';
import 'store.dart';
import 'wav.dart';
import 'script_filter.dart';
import 'words.dart';
import 'stats.dart';
import 'drive_backup.dart';
import 'bpe_vocab.dart';
import 'i18n.dart';

/// Which engine writes the words.
enum Engine { os, vi, dolphin, qwen }

String engineLabel(Engine e) => switch (e) {
  Engine.os => t('engine.os'),
  Engine.vi => packVi.title,
  Engine.dolphin => packDolphin.title,
  Engine.qwen => packQwen.title,
};

/// The engines saved on a meeting ("vi+dolphin"), named in the display
/// language. Older meetings saved the names themselves, shown as they are.
String enginesText(String saved) {
  final ids = saved.split('+');
  final names = Engine.values.asNameMap();
  if (saved.isEmpty || !ids.every(names.containsKey)) return saved;
  return ids.map((id) => engineLabel(names[id]!)).join(' + ');
}

Pack? packOf(Engine e) => switch (e) {
  Engine.os => null,
  Engine.vi => packVi,
  Engine.dolphin => packDolphin,
  Engine.qwen => packQwen,
};

/// What [e] does with the user's own words, as a line for the screens.
String wordSupport(Engine e) => switch (e) {
  Engine.os => t('words.support_os'),
  Engine.vi => t('words.support_vi'),
  Engine.qwen => t('words.support_qwen'),
  Engine.dolphin => t('words.support_dolphin'),
};

/// At most this many words go to the phone's recogniser as hints.
const maxHintWords = 50;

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

/// The engine to use for each language of [m], best available first; a
/// language with no engine is left out.
Map<String, Engine> autoPlan(Meeting m, OsSpeech os) => {
  for (final l in m.languagesUsed)
    if (enginesFor(l, os).isNotEmpty) l: enginesFor(l, os).first,
};

/// One transcription at a time, followed by the screens.
class TranscribeJob {
  static final current = ValueNotifier<TranscribeJob?>(null);
  static bool _redoing = false;

  TranscribeJob(this.meeting, this.plan) : words = Words.forMeeting(meeting);
  final Meeting meeting;

  /// The user's words for this meeting: global plus its project's.
  final WordList words;

  /// Which engine writes each language of the meeting.
  final Map<String, Engine> plan;
  final progress = ValueNotifier<double>(0);
  final message = ValueNotifier<String>(t('transcribe.preparing'));
  bool _cancel = false;
  void cancel() => _cancel = true;

  static Future<void> start(Meeting m, Map<String, Engine> plan) async {
    if (current.value != null || _redoing) {
      throw StateError(t('transcribe.busy'));
    }
    // A weak phone records and transcribes one after the other, so the
    // recording never has to share the processor.
    if (LiteRecorder.active.value &&
        DeviceAudio.current.tier == DeviceTier.low) {
      throw StateError(t('transcribe.wait_recording'));
    }
    for (final l in m.languagesUsed) {
      if (!plan.containsKey(l)) {
        throw StateError(
          t('transcribe.no_engine_for', {'lang': langOf(l).name}),
        );
      }
    }
    final job = TranscribeJob(m, plan);
    current.value = job;
    m.status = 'transcribing';
    await Store.i.save(m);
    await KeepAwake.start(t('notif.transcribing'));
    try {
      final segs = await job._run();
      if (job._cancel) {
        m.status = Store.i.hasOriginal(m) ? 'done' : 'recorded';
      } else {
        final used = {for (final l in m.languagesUsed) plan[l]!};
        m.engine = used.map((e) => e.name).join('+');
        m.status = 'done';
        // The engine's own words stay as the original; the user's fixes and
        // the removal of words in a wrong alphabet go into the working copy
        // only.
        final (fixed, _) = applyWordsTo(
          dropForeignScriptsIn(m, segs),
          job.words,
        );
        await Store.i.saveNewTranscript(m, segs, working: fixed);
        await _count(m, plan, segs, fixed);
      }
      await Store.i.save(m);
      unawaited(Backup.i.run());
    } catch (err) {
      await Stats.error('transcribe', err);
      m.status = 'failed';
      await Store.i.save(m);
      job.message.value = t('common.error', {'e': err});
      rethrow;
    } finally {
      if (plan.values.contains(Engine.os)) await Native.osRelease();
      await KeepAwake.stop();
      current.value = null;
    }
  }

  /// Quality statistics for one transcription (only when turned on).
  static Future<void> _count(
    Meeting m,
    Map<String, Engine> plan,
    List<Segment> raw,
    List<Segment> fixed,
  ) async {
    if (!Stats.enabled) return;
    for (final e in secondsPerLanguage(m).entries) {
      final engine = plan[e.key]?.name ?? '';
      await Stats.add(StatKey.meetings, lang: e.key, engine: engine);
      await Stats.add(
        StatKey.seconds,
        lang: e.key,
        engine: engine,
        by: e.value.round(),
      );
    }
    // Lines can be left out of [fixed] when only wrong-alphabet words were
    // in them, so lines are matched by their start, not their place.
    final byStart = {for (final s in fixed) s.start: s.text};
    for (final s in raw) {
      if (byStart[s.start] == s.text) continue;
      final l = m.segLang(s);
      await Stats.add(StatKey.autoFixes, lang: l, engine: plan[l]?.name ?? '');
    }
  }

  /// Transcribes the audio of [s] again in [lang] with [engine] and returns
  /// the new words. The caller saves them.
  static Future<String> redoSegment(
    Meeting m,
    Segment s,
    String lang,
    Engine engine,
  ) async {
    if (current.value != null || _redoing) {
      throw StateError(t('transcribe.busy'));
    }
    _redoing = true;
    final rx = ReceivePort();
    Isolate? iso;
    try {
      final parts = Store.i.audioParts(m);
      if (parts.isEmpty) throw StateError(t('meeting.no_audio'));
      final words = Words.forMeeting(m);
      final cfg = _WorkerConfig(
        vad: await Packs.vadModel(),
        denoiser: m.cleanAudio ? await Packs.denoiseModel() : '',
        clean: m.cleanAudio,
        maxGainDb: micPlan(
          DeviceAudio.current,
          m.micMode == 'far' ? MicMode.far : MicMode.near,
        ).maxGainDb,
        speaker: '',
        engines: [_spec(engine)],
        timeline: [0, 0],
        terms: words.terms,
      );
      iso = await Isolate.spawn(_worker, [rx.sendPort, cfg.toList()]);
      final events = StreamIterator(rx);
      if (!await events.moveNext()) throw StateError('worker');
      final toWorker = events.current as SendPort;
      final locale = langOf(lang).locale;
      final texts = <String>[];
      var offset = 0.0;
      for (final part in parts) {
        final len = wavSeconds(part.path);
        final from = math.max(s.start, offset);
        final to = math.min(s.end, offset + len);
        if (to - from > 0.05) {
          toWorker.send([part.path, offset, from, to]);
          while (await events.moveNext()) {
            final ev = events.current;
            if (ev is String) throw StateError(ev);
            if (ev == null) break;
            if (ev is Map) continue;
            final msg = ev as List;
            var text = msg[2] as String;
            if (engine == Engine.os) {
              final pcm = (msg[4] as TransferableTypedData)
                  .materialize()
                  .asUint8List();
              text = await Native.osTranscribe(
                pcm,
                locale,
                bias: words.terms.take(maxHintWords).toList(),
              );
            }
            if (text.trim().isNotEmpty) texts.add(text.trim());
          }
        }
        offset += len;
      }
      toWorker.send(null);
      await Stats.add(StatKey.redone, lang: lang, engine: engine.name);
      return capFirst(
        applyWords(dropForeignScripts(texts.join(' '), lang), words),
      );
    } catch (e) {
      await Stats.error('redo', e);
      rethrow;
    } finally {
      rx.close();
      iso?.kill(priority: Isolate.beforeNextEvent);
      if (engine == Engine.os) await Native.osRelease();
      _redoing = false;
    }
  }

  static List<String> _spec(Engine e) => [
    e.name,
    e == Engine.os ? '' : Packs.path(packOf(e)!),
  ];

  Future<List<Segment>> _run() async {
    final parts = Store.i.audioParts(meeting);
    if (parts.isEmpty) throw StateError(t('meeting.no_audio'));
    final total = parts.fold<double>(0, (s, f) => s + wavSeconds(f.path));
    final engines = plan.values.toSet().toList();
    // When each engine takes over: [seconds, engine index, ...].
    final timeline = <num>[0, engines.indexOf(plan[meeting.language]!)];
    for (final sw in meeting.langSwitches) {
      timeline.addAll([sw.at, engines.indexOf(plan[sw.lang]!)]);
    }
    final clean = meeting.cleanAudio;
    final tier = DeviceAudio.current.tier;
    final cp = cleanPlan(tier);
    final cfg = _WorkerConfig(
      vad: await Packs.vadModel(),
      denoiser: clean && cp.denoise ? await Packs.denoiseModel() : '',
      clean: clean,
      maxGainDb: micPlan(
        DeviceAudio.current,
        meeting.micMode == 'far' ? MicMode.far : MicMode.near,
      ).maxGainDb,
      // Fewer threads while a recording is running, so it keeps the
      // processor it needs.
      threads: LiteRecorder.active.value
          ? cp.threads
          : (tier == DeviceTier.low ? 2 : 4),
      speaker: Settings.splitSpeakers && Packs.installed(packSpeaker)
          ? Packs.path(packSpeaker)
          : '',
      engines: [for (final e in engines) _spec(e)],
      timeline: timeline,
      terms: words.terms,
    );
    final multi = meeting.multiLanguage;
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
          if (ev is Map) {
            if (ev['denoiseSkipped'] == true) {
              await Stats.add(
                StatKey.denoiseSkipped,
                kind:
                    'slow.${meeting.micMode == 'far' ? 'far' : 'near'}_${tier.name}',
              );
            }
            continue;
          }
          final m = ev as List;
          final start = m[0] as double;
          final end = m[1] as double;
          var text = m[2] as String;
          final emb = (m[3] as List?)?.cast<double>();
          final lang = meeting.languageAt(start);
          if (m.length > 4) {
            final pcm = (m[4] as TransferableTypedData)
                .materialize()
                .asUint8List();
            try {
              text = await Native.osTranscribe(
                pcm,
                langOf(lang).locale,
                bias: words.terms.take(maxHintWords).toList(),
              );
            } catch (e) {
              text = '';
              debugPrint('os stt: $e');
            }
          }
          if (text.trim().isNotEmpty) {
            raw.add(_Raw(start, end, text.trim(), emb, multi ? lang : ''));
          }
          progress.value = total == 0 ? 0 : math.min(1, (end) / total);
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
  @visibleForTesting
  static List<Segment> assembleForTest(
    List<(double, double, String, String)> lines,
  ) => _assemble([for (final l in lines) _Raw(l.$1, l.$2, l.$3, null, l.$4)]);

  static List<Segment> _assemble(List<_Raw> raw) {
    final speakers = _cluster([for (final r in raw) r.emb]);
    final segs = <Segment>[];
    for (final (i, r) in raw.indexed) {
      final sp = speakers[i];
      final last = segs.isEmpty ? null : segs.last;
      if (last != null &&
          last.speaker == sp &&
          last.lang == r.lang &&
          r.start - last.end < 0.8 &&
          r.end - last.start < 30) {
        last.text = '${last.text} ${r.text}';
        last.end = r.end;
      } else {
        segs.add(
          Segment(
            start: r.start,
            end: r.end,
            text: capFirst(r.text),
            speaker: sp,
            lang: r.lang,
          ),
        );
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
  _Raw(this.start, this.end, this.text, this.emb, this.lang);
  final double start;
  final double end;
  final String text;
  final List<double>? emb;
  final String lang;
}

class _WorkerConfig {
  _WorkerConfig({
    required this.vad,
    required this.speaker,
    required this.engines,
    required this.timeline,
    this.terms = const [],
    this.denoiser = '',
    this.clean = false,
    this.maxGainDb = 12,
    this.threads = 4,
  });
  final String vad;
  final String speaker;

  /// Noise-removal model file; empty to skip noise removal.
  final String denoiser;

  /// Clean the sound before transcribing (noise removal where [denoiser]
  /// is set, then level evening). The recording itself is never changed.
  final bool clean;
  final double maxGainDb;

  /// Processor threads for the engines.
  final int threads;

  /// [name, model folder] per engine; 'os' has no folder.
  final List<List<String>> engines;

  /// Flat [seconds, engine index, ...] in time order.
  final List<num> timeline;

  /// The user's own words, for engines that can listen for them.
  final List<String> terms;
  List<Object> toList() => [
    vad,
    speaker,
    engines,
    timeline,
    terms,
    denoiser,
    clean,
    maxGainDb,
    threads,
  ];
}

/// Hotword lines for the Vietnamese pack: its words are written in
/// capitals, and ':' would be read as a score.
@visibleForTesting
String viHotwords(List<String> terms) => terms
    .map((w) => w.replaceAll(RegExp(r'[:\r\n]'), ' ').trim().toUpperCase())
    .where((w) => w.isNotEmpty)
    .join('\n');

/// The words for Qwen, comma-separated and kept short: they go into the
/// model's prompt, which has a fixed length.
@visibleForTesting
String qwenHotwords(List<String> terms) {
  final out = <String>[];
  var len = 0;
  for (final w in terms) {
    final x = w.replaceAll(',', ' ').trim();
    if (x.isEmpty || len + x.length > 200) continue;
    out.add(x);
    len += x.length + 1;
  }
  return out.join(',');
}

/// The engine [engine] with its model in [dir]; null for the phone's own.
sherpa.OfflineRecognizer? makeRecognizer(
  String engine,
  String dir, [
  List<String> terms = const [],
  int threads = 4,
]) {
  sherpa.OfflineModelConfig model;
  var decoding = 'greedy_search';
  var hotwordsFile = '';
  switch (engine) {
    case 'vi':
      var vocab = '';
      if (terms.isNotEmpty) {
        final v = ensureBpeVocab('$dir/bpe.model');
        final lines = viHotwords(terms);
        if (v != null && lines.isNotEmpty) {
          final f = File('$dir/hotwords.txt')..writeAsStringSync('$lines\n');
          vocab = v;
          hotwordsFile = f.path;
          decoding = 'modified_beam_search';
        }
      }
      model = sherpa.OfflineModelConfig(
        transducer: sherpa.OfflineTransducerModelConfig(
          encoder: '$dir/encoder-epoch-12-avg-8.int8.onnx',
          decoder: '$dir/decoder-epoch-12-avg-8.onnx',
          joiner: '$dir/joiner-epoch-12-avg-8.int8.onnx',
        ),
        tokens: '$dir/tokens.txt',
        numThreads: threads,
        debug: false,
        modelingUnit: vocab.isEmpty ? '' : 'bpe',
        bpeVocab: vocab,
      );
    case 'dolphin':
      model = sherpa.OfflineModelConfig(
        dolphin: sherpa.OfflineDolphinModelConfig(
          model: '$dir/model.int8.onnx',
        ),
        tokens: '$dir/tokens.txt',
        numThreads: threads,
        debug: false,
      );
    case 'qwen':
      model = sherpa.OfflineModelConfig(
        qwen3Asr: sherpa.OfflineQwen3AsrModelConfig(
          convFrontend: '$dir/conv_frontend.onnx',
          encoder: '$dir/encoder.int8.onnx',
          decoder: '$dir/decoder.int8.onnx',
          tokenizer: '$dir/tokenizer',
          hotwords: qwenHotwords(terms),
        ),
        tokens: '',
        numThreads: threads,
        debug: false,
      );
    default:
      return null;
  }
  return sherpa.OfflineRecognizer(
    sherpa.OfflineRecognizerConfig(
      model: model,
      decodingMethod: decoding,
      hotwordsFile: hotwordsFile,
      hotwordsScore: 2.0,
    ),
  );
}

/// Runs on its own isolate: finds speech with the VAD, takes a voice print
/// of each piece and, for the app's own engines, writes its words. For the
/// phone's recogniser it sends the piece's audio back instead.
/// Sends: its SendPort; then per piece [start, end, text, emb?, pcm?];
/// null after each part; a String on error.
Future<void> _worker(List<Object> args) async {
  final out = args[0] as SendPort;
  final c = args[1] as List;
  final vadPath = c[0] as String;
  final speakerPath = c[1] as String;
  final engines = [for (final e in c[2] as List) (e as List).cast<String>()];
  final timeline = [for (final x in c[3] as List) (x as num).toDouble()];
  final terms = (c[4] as List).cast<String>();
  final denoiserPath = c[5] as String;
  final clean = c[6] as bool;
  final maxGainDb = (c[7] as num).toDouble();
  final threads = c[8] as int;
  final rx = ReceivePort();
  out.send(rx.sendPort);
  late final sherpa.VoiceActivityDetector vad;
  sherpa.SpeakerEmbeddingExtractor? ex;
  try {
    sherpa.initBindings();
    vad = sherpa.VoiceActivityDetector(
      config: sherpa.VadModelConfig(
        sileroVad: sherpa.SileroVadModelConfig(
          model: vadPath,
          minSilenceDuration: 0.4,
          minSpeechDuration: 0.25,
          maxSpeechDuration: 20,
        ),
        numThreads: 1,
        debug: false,
      ),
      bufferSizeInSeconds: 60,
    );
    if (speakerPath.isNotEmpty) {
      ex = sherpa.SpeakerEmbeddingExtractor(
        config: sherpa.SpeakerEmbeddingExtractorConfig(
          model: speakerPath,
          numThreads: 2,
          debug: false,
        ),
      );
    }
  } catch (e) {
    out.send('model: $e');
    return;
  }
  sherpa.OfflineSpeechDenoiser? denoiser;
  if (clean && denoiserPath.isNotEmpty) {
    try {
      denoiser = sherpa.OfflineSpeechDenoiser(
        sherpa.OfflineSpeechDenoiserConfig(
          model: sherpa.OfflineSpeechDenoiserModelConfig(
            gtcrn: sherpa.OfflineSpeechDenoiserGtcrnModelConfig(
              model: denoiserPath,
            ),
            numThreads: math.min(threads, 2),
            debug: false,
          ),
        ),
      );
    } catch (_) {
      denoiser = null; // Level evening still runs.
    }
  }

  /// Noise removal (until it proves too slow on this phone), then level
  /// evening. Works on a copy; the recording on disk is not touched.
  Float32List cleanUp(Float32List x) {
    if (!clean || x.isEmpty) return x;
    var y = x;
    final d = denoiser;
    if (d != null) {
      final watch = Stopwatch()..start();
      final r = d.run(samples: x, sampleRate: sampleRate);
      watch.stop();
      if (r.sampleRate == sampleRate &&
          r.samples.length >= x.length - sampleRate ~/ 10) {
        y = r.samples.length == x.length
            ? r.samples
            : (Float32List(x.length)
                ..setRange(0, math.min(x.length, r.samples.length), r.samples));
      }
      final seconds = x.length / sampleRate;
      if (seconds >= 30 &&
          watch.elapsedMilliseconds / 1000 > seconds * CleanPlan.tooSlow) {
        d.free();
        denoiser = null;
        out.send({'denoiseSkipped': true});
      }
    }
    return evenLevel(y, sampleRate: sampleRate, maxGainDb: maxGainDb);
  }

  final v = vad;
  final x = ex;

  // One model in memory at a time; it is swapped when the language changes
  // to one another engine handles.
  var loaded = -1;
  sherpa.OfflineRecognizer? rec;
  sherpa.OfflineRecognizer? recognizerAt(double sec) {
    var idx = timeline.length > 1 ? timeline[1].toInt() : 0;
    for (var i = 0; i + 1 < timeline.length; i += 2) {
      if (timeline[i] <= sec + 0.001) idx = timeline[i + 1].toInt();
    }
    if (idx == loaded) return rec;
    rec?.free();
    rec = makeRecognizer(engines[idx][0], engines[idx][1], terms, threads);
    loaded = idx;
    return rec;
  }

  void handle(Float32List samples, double start) {
    final end = start + samples.length / sampleRate;
    final r = recognizerAt(start);
    var text = '';
    if (r != null) {
      final s = r.createStream();
      s.acceptWaveform(samples: samples, sampleRate: sampleRate);
      r.decode(s);
      text = r.getResult(s).text;
      s.free();
      if (engines[loaded][0] == 'vi') text = text.toLowerCase();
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
      final raw = readWavSamples(path);
      if (job.length == 4) {
        final samples = raw;
        // One stretch of the file, decoded as a single piece.
        final from = ((job[2] as double) - offset) * sampleRate;
        final to = ((job[3] as double) - offset) * sampleRate;
        final a = from.round().clamp(0, samples.length);
        final b = to.round().clamp(a, samples.length);
        if (b > a) {
          handle(
            cleanUp(Float32List.sublistView(samples, a, b)),
            offset + a / sampleRate,
          );
        }
        out.send(null);
        continue;
      }
      final samples = cleanUp(raw);
      v.reset();
      const win = 512;
      void drain() {
        while (!v.isEmpty()) {
          final seg = v.front();
          handle(seg.samples, offset + seg.start / sampleRate);
          v.pop();
        }
      }

      for (var i = 0; i + win <= samples.length; i += win) {
        v.acceptWaveform(Float32List.sublistView(samples, i, i + win));
        drain();
      }
      v.flush();
      drain();
      out.send(null);
    } catch (e) {
      out.send('$e');
    }
  }
  rec?.free();
  x?.free();
  denoiser?.free();
  v.free();
}
