/// On-device speech recognition: language packs (sherpa-onnx models) the
/// user downloads once, then live and after-meeting transcription that
/// runs on the phone or PC, offline and free. Nothing is sent anywhere.
///
/// Speech is cut into sentences by a voice activity detector (Silero VAD)
/// and each sentence is recognised by an offline model, in a background
/// isolate so the recording screen stays smooth.
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../languages.dart';
import '../models.dart';
import 'lang_guard.dart';
import 'live_stt.dart';
import 'stt.dart';
import 'voice_engine.dart';
import 'wav_writer.dart';

/// Kind of model in a pack: decides how the recogniser is set up.
enum LocalModelKind {
  transducer,
  senseVoice,
  whisper,

  /// NVIDIA Parakeet TDT: a transducer exported from NeMo.
  nemoTransducer,

  /// Dolphin CTC (40 Asian languages, detects the language itself).
  dolphin,

  /// Meta Omnilingual ASR CTC (1,600 languages, detects it itself).
  omnilingual,
}

/// Where a pack's speakers are, so people see at a glance which pack is
/// theirs. Shown as sections, in this order.
enum PackGroup { vietnam, asia, europe, world }

/// One downloadable language pack.
class LocalPack {
  const LocalPack({
    required this.id,
    required this.name,
    required this.kind,
    required this.group,
    required this.languages,
    required this.downloadBytes,
    required this.diskMb,
    required this.files,
    this.moreLanguages = 0,
    this.heavy = false,
  });

  /// Folder name, and the archive name in sherpa-onnx's asr-models release.
  final String id;

  /// Name shown in the pack list.
  final String name;
  final LocalModelKind kind;
  final PackGroup group;

  /// Meeting languages (codes, `auto` for any language) this pack
  /// transcribes. A pack with several languages also takes a mix of them.
  final List<String> languages;

  /// Languages it knows besides the app's meeting languages, shown as
  /// "+ N more" (people choose those with auto-detect).
  final int moreLanguages;

  /// Large or slow: never the first suggestion when a light pack covers
  /// the same languages.
  final bool heavy;
  final int downloadBytes;

  /// Space it takes once installed.
  final int diskMb;

  /// Role (encoder, decoder, joiner, model, tokens) -> file in the folder.
  /// Every other file of the archive is deleted after unpacking.
  final Map<String, String> files;

  String get url => '$_release/$id.tar.bz2';

  /// Whether it transcribes meeting language [lang] (a mix: all its parts).
  bool covers(String lang) {
    final mix = mixParts(lang);
    return mix.isEmpty
        ? languages.contains(lang)
        : languages.length > 1 && mix.every(languages.contains);
  }
}

const _release =
    'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models';

/// Silero VAD, shared by every pack (about 0.6 MB).
const _vadUrl = '$_release/silero_vad.onnx';
const _vadBytes = 643854;

const _all = [
  'vi', 'ja', 'en', 'ko', 'zh', 'de', 'es', 'pt', //
  'fr', 'it', 'ru', 'nl', 'pl', 'tr', 'uk', 'sv', //
  'th', 'id', 'ms', 'tl', 'hi', 'bn', 'ar', 'fa', 'he',
];

/// Packs offered, best first: when several installed packs know a
/// language, the first one is used. Sizes checked 20/12/2026 (download =
/// archive, disk = the files kept). SenseVoice stays on the 2024-07-17
/// build: the 2025-09-09 one wrote Japanese test speech as kanji only.
const localPacks = [
  LocalPack(
    id: 'sherpa-onnx-zipformer-vi-int8-2025-04-20',
    name: 'Zipformer · Tiếng Việt',
    kind: LocalModelKind.transducer,
    group: PackGroup.vietnam,
    languages: ['vi'],
    downloadBytes: 60181038,
    diskMb: 78,
    files: {
      'encoder': 'encoder-epoch-12-avg-8.int8.onnx',
      'decoder': 'decoder-epoch-12-avg-8.onnx',
      'joiner': 'joiner-epoch-12-avg-8.int8.onnx',
      'tokens': 'tokens.txt',
    },
  ),
  LocalPack(
    id: 'sherpa-onnx-sense-voice-zh-en-ja-ko-yue-int8-2024-07-17',
    name: 'SenseVoice · 日本語, English, 한국어, 中文',
    kind: LocalModelKind.senseVoice,
    group: PackGroup.asia,
    languages: ['ja', 'en', 'ko', 'zh'],
    moreLanguages: 1,
    downloadBytes: 163002883,
    diskMb: 229,
    files: {'model': 'model.int8.onnx', 'tokens': 'tokens.txt'},
  ),
  LocalPack(
    id: 'sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8',
    name: 'Parakeet',
    kind: LocalModelKind.nemoTransducer,
    group: PackGroup.europe,
    languages: [
      'en',
      'de',
      'es',
      'pt',
      'fr',
      'it',
      'ru',
      'nl',
      'pl',
      'uk',
      'sv',
    ],
    moreLanguages: 14,
    heavy: true,
    downloadBytes: 488251891,
    diskMb: 672,
    files: {
      'encoder': 'encoder.int8.onnx',
      'decoder': 'decoder.int8.onnx',
      'joiner': 'joiner.int8.onnx',
      'tokens': 'tokens.txt',
    },
  ),
  LocalPack(
    id: 'sherpa-onnx-dolphin-base-ctc-multi-lang-int8-2025-04-02',
    name: 'Dolphin',
    kind: LocalModelKind.dolphin,
    group: PackGroup.asia,
    languages: [
      'vi', 'ja', 'ko', 'zh', 'th', 'id', 'ms', 'tl', 'hi', 'bn', 'ar', //
      'fa', 'ru',
    ],
    moreLanguages: 27,
    downloadBytes: 80671385,
    diskMb: 105,
    files: {'model': 'model.int8.onnx', 'tokens': 'tokens.txt'},
  ),
  LocalPack(
    id: 'sherpa-onnx-whisper-turbo',
    name: 'Whisper turbo',
    kind: LocalModelKind.whisper,
    group: PackGroup.world,
    languages: [..._all, 'auto'],
    moreLanguages: 74,
    heavy: true,
    downloadBytes: 563790207,
    diskMb: 1037,
    files: {
      'encoder': 'turbo-encoder.int8.onnx',
      'decoder': 'turbo-decoder.int8.onnx',
      'tokens': 'turbo-tokens.txt',
    },
  ),
  LocalPack(
    id: 'sherpa-onnx-whisper-base',
    name: 'Whisper base',
    kind: LocalModelKind.whisper,
    group: PackGroup.world,
    languages: [..._all, 'auto'],
    moreLanguages: 74,
    downloadBytes: 207557382,
    diskMb: 161,
    files: {
      'encoder': 'base-encoder.int8.onnx',
      'decoder': 'base-decoder.int8.onnx',
      'tokens': 'base-tokens.txt',
    },
  ),
  LocalPack(
    id: 'sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-int8-2025-11-12',
    name: 'Omnilingual',
    kind: LocalModelKind.omnilingual,
    group: PackGroup.world,
    languages: [..._all, 'auto'],
    moreLanguages: 1575,
    heavy: true,
    downloadBytes: 292571207,
    diskMb: 366,
    files: {'model': 'model.int8.onnx', 'tokens': 'tokens.txt'},
  ),
];

/// Packs that transcribe meeting language [lang], best first. A mix takes
/// the packs that know all its languages, then those that detect any
/// language.
List<LocalPack> localPacksFor(String lang) {
  final exact = [
    for (final p in localPacks)
      if (p.covers(lang)) p,
  ];
  if (mixParts(lang).isEmpty) return exact;
  return [
    ...exact,
    for (final p in localPacks)
      if (!exact.contains(p) && p.covers('auto')) p,
  ];
}

/// The pack for meeting language [lang]: the best one of [installed], or
/// else the one to suggest downloading (light before heavy).
LocalPack? localPackFor(String lang, [Set<String> installed = const {}]) {
  final all = localPacksFor(lang);
  for (final p in all) {
    if (installed.contains(p.id)) return p;
  }
  for (final p in all) {
    if (!p.heavy) return p;
  }
  return all.isEmpty ? null : all.first;
}

/// Files and settings a recogniser needs; plain data, so it can be sent to
/// a background isolate.
class LocalModel {
  const LocalModel({
    required this.kind,
    required this.files,
    required this.language,
    required this.vad,
  });
  final LocalModelKind kind;

  /// Role -> absolute path.
  final Map<String, String> files;

  /// Meeting language code (`auto` lets the model detect it).
  final String language;
  final String vad;
}

/// Downloads, lists and deletes language packs.
class LocalPacks extends ChangeNotifier {
  LocalPacks._();
  static final LocalPacks instance = LocalPacks._();

  /// Folder for packs (tests point it elsewhere).
  @visibleForTesting
  static Future<Directory> Function() rootDir = () async =>
      Directory('${(await getApplicationSupportDirectory()).path}/asr');

  /// Pack id -> 0-1 while it downloads (1 while it unpacks).
  final Map<String, double> downloading = {};

  /// Pack id -> last download error.
  final Map<String, String> errors = {};
  final Set<String> _cancel = {};
  Set<String> _installed = {};

  /// Ids of installed packs, as of the last [refresh].
  Set<String> get installed => _installed;

  Future<Directory> _root() async {
    final d = await rootDir();
    await d.create(recursive: true);
    return d;
  }

  Future<File> _vadFile() async =>
      File('${(await _root()).path}/silero_vad.onnx');

  Future<bool> _ready(LocalPack p) async {
    final dir = '${(await _root()).path}/${p.id}';
    if (!await File('$dir/.ready').exists()) return false;
    final vad = await _vadFile();
    return await vad.exists() && await vad.length() == _vadBytes;
  }

  /// Reads which packs are installed.
  Future<Set<String>> refresh() async {
    _installed = {
      for (final p in localPacks)
        if (await _ready(p)) p.id,
    };
    notifyListeners();
    return _installed;
  }

  /// The best installed pack for meeting language [lang], if any.
  Future<LocalPack?> _packFor(String lang) async {
    for (final p in localPacksFor(lang)) {
      if (await _ready(p)) return p;
    }
    return null;
  }

  /// Whether meeting language [lang] can be transcribed on this device.
  Future<bool> readyFor(String lang) async => await _packFor(lang) != null;

  /// Recogniser files for meeting language [lang], or null when no pack
  /// for it is installed.
  Future<LocalModel?> modelFor(String lang) async {
    final p = await _packFor(lang);
    if (p == null) return null;
    final dir = '${(await _root()).path}/${p.id}';
    return LocalModel(
      kind: p.kind,
      files: {for (final e in p.files.entries) e.key: '$dir/${e.value}'},
      language: lang,
      vad: (await _vadFile()).path,
    );
  }

  /// Stops a download in progress.
  void cancel(String id) => _cancel.add(id);

  /// Waits until the download of pack [id] in progress ends, installed or
  /// not; returns at once when it is not downloading.
  Future<void> downloaded(String id) async {
    if (!downloading.containsKey(id)) return;
    final done = Completer<void>();
    void check() {
      if (!downloading.containsKey(id) && !done.isCompleted) done.complete();
    }

    addListener(check);
    try {
      await done.future;
    } finally {
      removeListener(check);
    }
  }

  /// Downloads and unpacks [p] (and the shared VAD), in the background of
  /// the app: progress is in [downloading], failures in [errors].
  Future<void> download(LocalPack p) async {
    if (downloading.containsKey(p.id)) return;
    downloading[p.id] = 0;
    errors.remove(p.id);
    _cancel.remove(p.id);
    notifyListeners();
    final root = await _root();
    final archive = File('${root.path}/${p.id}.tar.bz2');
    final dir = Directory('${root.path}/${p.id}');
    try {
      final vad = await _vadFile();
      if (!await vad.exists() || await vad.length() != _vadBytes) {
        await _fetch(_vadUrl, vad, _vadBytes, p.id, (_) {});
      }
      await _fetch(p.url, archive, p.downloadBytes, p.id, (f) {
        downloading[p.id] = f * .97;
        notifyListeners();
      });
      if (await dir.exists()) await dir.delete(recursive: true);
      final from = archive.path, to = root.path;
      // Unpacked as a stream in the background: never all in memory.
      await _runExtract(from, to);
      await _keepOnly(dir, p.files.values.toSet());
      for (final f in p.files.values) {
        if (!await File('${dir.path}/$f').exists()) {
          throw FileSystemException('missing after unpack', f);
        }
      }
      await File('${dir.path}/.ready').writeAsString(p.id);
      _installed = {..._installed, p.id};
    } catch (e) {
      if (!_cancel.contains(p.id)) errors[p.id] = '$e';
      if (await dir.exists()) await dir.delete(recursive: true);
    } finally {
      if (await archive.exists()) await archive.delete();
      _cancel.remove(p.id);
      downloading.remove(p.id);
      notifyListeners();
    }
  }

  Future<void> _fetch(
    String url,
    File out,
    int bytes,
    String id,
    void Function(double) progress,
  ) async {
    final tmp = File('${out.path}.part');
    final client = http.Client();
    try {
      final res = await client.send(http.Request('GET', Uri.parse(url)));
      if (res.statusCode != 200) {
        throw HttpException('(HTTP ${res.statusCode})');
      }
      final sink = tmp.openWrite();
      var got = 0;
      try {
        await for (final chunk in res.stream) {
          if (_cancel.contains(id)) throw const HttpException('cancelled');
          sink.add(chunk);
          got += chunk.length;
          progress(got / bytes);
        }
      } finally {
        await sink.close();
      }
      if (await tmp.length() != bytes) throw const HttpException('cut off');
      await tmp.rename(out.path);
    } finally {
      client.close();
      if (await tmp.exists()) await tmp.delete();
    }
  }

  /// Deletes everything in [dir] but [keep] (test sounds, full-precision
  /// copies of the model, readmes).
  static Future<void> _keepOnly(Directory dir, Set<String> keep) async {
    await for (final e in dir.list()) {
      final name = e.path.split(Platform.pathSeparator).last.split('/').last;
      if (!keep.contains(name)) await e.delete(recursive: true);
    }
  }

  /// Removes an installed pack.
  Future<void> delete(LocalPack p) async {
    final dir = Directory('${(await _root()).path}/${p.id}');
    if (await dir.exists()) await dir.delete(recursive: true);
    _installed = {..._installed}..remove(p.id);
    notifyListeners();
  }
}

/// Recogniser for [m]. Call [sherpa.initBindings] first.
sherpa.OfflineRecognizer _recognizer(LocalModel m) {
  final f = m.files;
  // Auto and mixes: the model detects the language of each piece.
  final lang = languageOf(m.language) == null ? '' : m.language;
  final model = switch (m.kind) {
    LocalModelKind.transducer => sherpa.OfflineModelConfig(
      transducer: sherpa.OfflineTransducerModelConfig(
        encoder: f['encoder']!,
        decoder: f['decoder']!,
        joiner: f['joiner']!,
      ),
      tokens: f['tokens']!,
      numThreads: 2,
      debug: false,
    ),
    LocalModelKind.senseVoice => sherpa.OfflineModelConfig(
      senseVoice: sherpa.OfflineSenseVoiceModelConfig(
        model: f['model']!,
        language: lang,
        useInverseTextNormalization: true,
      ),
      tokens: f['tokens']!,
      numThreads: 2,
      debug: false,
    ),
    LocalModelKind.nemoTransducer => sherpa.OfflineModelConfig(
      transducer: sherpa.OfflineTransducerModelConfig(
        encoder: f['encoder']!,
        decoder: f['decoder']!,
        joiner: f['joiner']!,
      ),
      tokens: f['tokens']!,
      modelType: 'nemo_transducer',
      numThreads: 2,
      debug: false,
    ),
    LocalModelKind.dolphin => sherpa.OfflineModelConfig(
      dolphin: sherpa.OfflineDolphinModelConfig(model: f['model']!),
      tokens: f['tokens']!,
      numThreads: 2,
      debug: false,
    ),
    LocalModelKind.omnilingual => sherpa.OfflineModelConfig(
      omnilingual: sherpa.OfflineOmnilingualAsrCtcModelConfig(
        model: f['model']!,
      ),
      tokens: f['tokens']!,
      numThreads: 2,
      debug: false,
    ),
    LocalModelKind.whisper => sherpa.OfflineModelConfig(
      whisper: sherpa.OfflineWhisperModelConfig(
        encoder: f['encoder']!,
        decoder: f['decoder']!,
        language: lang,
        task: 'transcribe',
      ),
      tokens: f['tokens']!,
      numThreads: 2,
      debug: false,
    ),
  };
  return sherpa.OfflineRecognizer(sherpa.OfflineRecognizerConfig(model: model));
}

sherpa.VoiceActivityDetector _vad(LocalModel m) => sherpa.VoiceActivityDetector(
  config: sherpa.VadModelConfig(
    sileroVad: sherpa.SileroVadModelConfig(
      model: m.vad,
      // Below the usual 0.5 so a voice far from the microphone still counts
      // as speech; live sound also arrives lifted (live_gain.dart).
      threshold: .4,
      minSilenceDuration: .5,
      minSpeechDuration: .25,
      // A sentence is cut at 15 s, so a line never waits long.
      maxSpeechDuration: 15,
    ),
    numThreads: 1,
    debug: false,
  ),
  bufferSizeInSeconds: 60,
);

/// Text of one sentence, only in the languages of the meeting.
String _decode(
  sherpa.OfflineRecognizer rec,
  Float32List samples,
  List<String> langs,
) {
  final s = rec.createStream();
  try {
    s.acceptWaveform(samples: samples, sampleRate: liveSampleRate);
    rec.decode(s);
    final r = rec.getResult(s);
    return cleanLocalText(keepSpoken(r.text, langs, heardAs: r.lang));
  } finally {
    s.free();
  }
}

/// Tidies a recogniser's text: no spaces at the ends or doubled, and no
/// lines that are only punctuation (models write those for noise).
/// Text in capitals only (the Vietnamese model writes that way) becomes
/// ordinary sentence case.
String cleanLocalText(String text) {
  var t = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (!RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(t)) return '';
  if (t.toUpperCase() == t && t.toLowerCase() != t) {
    t = t.toLowerCase();
    t = t[0].toUpperCase() + t.substring(1);
  }
  return t;
}

/// Converts little-endian 16-bit PCM to samples in -1..1.
Float32List pcmToFloat(Uint8List pcm) {
  final d = ByteData.sublistView(pcm);
  final out = Float32List(pcm.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = d.getInt16(i * 2, Endian.little) / 32768.0;
  }
  return out;
}

/// Lines (start, end, text) of [samples], seconds counted from [offset].
List<(double, double, String)> transcribeSamples(
  LocalModel m,
  Float32List samples, {
  double offset = 0,
}) {
  sherpa.initBindings();
  final rec = _recognizer(m);
  final vad = _vad(m);
  final langs = spokenParts(m.language);
  final out = <(double, double, String)>[];
  void drain() {
    while (!vad.isEmpty()) {
      final seg = vad.front();
      vad.pop();
      final text = _decode(rec, seg.samples, langs);
      if (text.isEmpty) continue;
      final a = seg.start / liveSampleRate;
      out.add((
        offset + a,
        offset + a + seg.samples.length / liveSampleRate,
        text,
      ));
    }
  }

  try {
    const w = 512;
    for (var i = 0; i + w <= samples.length; i += w) {
      vad.acceptWaveform(Float32List.sublistView(samples, i, i + w));
      drain();
    }
    vad.flush();
    drain();
  } finally {
    vad.free();
    rec.free();
  }
  return out;
}

/// After-meeting transcription with an installed pack. Lines get one
/// speaker; the pipeline tells voices apart afterwards when it can.
class LocalStt implements SpeechToText {
  LocalStt(this.model);
  final LocalModel model;

  /// Seconds decoded and recognised at a time: bounded memory on long
  /// meetings, and one model load per piece.
  static const pieceSec = 600.0;

  @override
  Future<List<Segment>> transcribe(
    File audio, {
    required String language,
    List<String> keyterms = const [],
    void Function(String)? onProgress,
    String? resumeJob,
    void Function(String? job)? onJob,
    double durationSec = 0,
  }) async {
    final wav = audio.path.toLowerCase().endsWith('.wav');
    var total = durationSec;
    if (total <= 0 && wav) total = (await audio.length() - 44) / 32000;
    if (total <= 0) total = 6 * 3600; // unknown: read until nothing is left
    final m = model;
    final out = <Segment>[];
    for (var a = 0.0; a < total; a += pieceSec) {
      final b = a + pieceSec;
      final samples = wav
          ? await readWavRange(audio.path, a, b)
          : await VoiceEngine.instance.decodeRanges(audio.path, [(a, b)]);
      if (samples.isEmpty) break;
      final lines = await _runTranscribe(m, samples, a);
      out.addAll([
        for (final (s, e, t) in lines)
          Segment(speaker: 'A', text: t, start: s, end: e),
      ]);
    }
    return out;
  }
}

/// Live transcription on the device: audio goes to a background isolate
/// that cuts sentences with the VAD and recognises each one.
class LocalLive extends LiveConnection {
  LocalLive(this.language);
  final String language;

  Isolate? _iso;
  SendPort? _to;
  final _done = Completer<void>();
  Completer<void>? _ended;

  @override
  bool get canStall => false;

  @override
  Future<void> open() async {
    final model = await LocalPacks.instance.modelFor(language);
    if (model == null) throw StateError('no_local_pack');
    final from = ReceivePort();
    final ready = Completer<SendPort>();
    from.listen((msg) {
      switch (msg) {
        case SendPort p:
          ready.complete(p);
        case (double a, double b, String text):
          onFinal?.call([Segment(speaker: 'A', text: text, start: a, end: b)]);
        case bool speaking:
          onInterim?.call(speaking ? '…' : '');
        case 'ended':
          _ended?.complete();
          from.close();
          if (!_done.isCompleted) _done.complete();
        case String error:
          if (!ready.isCompleted) ready.completeError(StateError(error));
          from.close();
          if (!_done.isCompleted) _done.completeError(StateError(error));
      }
    });
    _iso = await Isolate.spawn(_liveWorker, (from.sendPort, model));
    _to = await ready.future;
  }

  @override
  void send(Uint8List pcm) => _to?.send(TransferableTypedData.fromList([pcm]));

  @override
  Future<void> end() async {
    final to = _to;
    if (to == null) return close();
    _ended = Completer<void>();
    to.send('end');
    // Recognising the last sentence takes a moment.
    await _ended!.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        cut = true;
        close();
      },
    );
  }

  @override
  void close() {
    _iso?.kill(priority: Isolate.immediate);
    _iso = null;
    _to = null;
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<void> get done => _done.future;
}

void _liveWorker((SendPort, LocalModel) start) {
  final (out, model) = start;
  final sherpa.OfflineRecognizer rec;
  final sherpa.VoiceActivityDetector vad;
  try {
    sherpa.initBindings();
    rec = _recognizer(model);
    vad = _vad(model);
  } catch (e) {
    out.send('$e');
    return;
  }
  final port = ReceivePort();
  out.send(port.sendPort);
  const w = 512;
  var buf = Float32List(0);
  var speaking = false;
  final langs = spokenParts(model.language);

  void drain() {
    final now = vad.isDetected();
    if (now != speaking) {
      speaking = now;
      out.send(now);
    }
    while (!vad.isEmpty()) {
      final seg = vad.front();
      vad.pop();
      final text = _decode(rec, seg.samples, langs);
      if (text.isEmpty) continue;
      final a = seg.start / liveSampleRate;
      out.send((a, a + seg.samples.length / liveSampleRate, text));
    }
  }

  port.listen((msg) {
    if (msg is TransferableTypedData) {
      final x = pcmToFloat(msg.materialize().asUint8List());
      final all = Float32List(buf.length + x.length)
        ..setAll(0, buf)
        ..setAll(buf.length, x);
      var i = 0;
      for (; i + w <= all.length; i += w) {
        vad.acceptWaveform(Float32List.sublistView(all, i, i + w));
      }
      buf = Float32List.fromList(Float32List.sublistView(all, i));
      drain();
    } else if (msg == 'end') {
      vad.flush();
      drain();
      vad.free();
      rec.free();
      port.close();
      out.send('ended');
    }
  });
}

// Background work is started from top-level functions on purpose: a closure
// made inside an instance method can carry `this` along, and Isolate.run then
// fails trying to copy the whole object graph (listeners, widgets, streams).
Future<void> _runExtract(String from, String to) =>
    Isolate.run(() => extractFileToDisk(from, to));

Future<List<(double, double, String)>> _runTranscribe(
  LocalModel model,
  Float32List samples,
  double offset,
) => Isolate.run(() => transcribeSamples(model, samples, offset: offset));
