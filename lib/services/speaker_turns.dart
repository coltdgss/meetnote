/// Who speaks when, found on the device after the meeting.
///
/// pyannote segmentation 3.0 finds where one voice ends and another begins,
/// also in the middle of a line, CAM++ tells whether two stretches are the
/// same voice, and sherpa-onnx groups them. Speakers are only told apart
/// within one meeting: what describes a voice stays in memory while this
/// runs and is not stored, sent or compared with anybody known.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../edition.dart';
import '../models.dart';
import 'line_breaks.dart';
import 'live_stt.dart' show nextLabel;
import 'voice_engine.dart';
import 'voice_match.dart';
import 'wav_writer.dart';

/// A stretch of speech by one speaker, in seconds. [who] only means
/// something within one list.
typedef SpeakerTurn = ({double start, double end, int who});

/// How far apart two voices may be and still count as one (cosine distance).
/// Measured 30/12/2026 on talks put together from FLEURS readers, 20 of them
/// in Vietnamese and Japanese with two or three speakers: at 0.7 the number
/// of speakers was right most often (0.5 finds too many).
const _sameVoice = .7;

/// Speech is judged in windows of 10 s, each this share of it further: half
/// the work of 0.1 with about the same result.
const _step = .2;

/// Seconds heard at a time: bounded memory on long meetings.
const _pieceSec = 600.0;

/// A speaker with less speech than this in one piece says too little about
/// the voice to be found again in the others.
const _printSec = 2.0;

/// The label of a line whose speaker is not known.
const unknownSpeaker = '?';

/// The turns of the recording at [path], [total] seconds long; null when the
/// models are not on this device. Lines need not be known.
Future<List<SpeakerTurn>?> speakerTurns(String path, double total) async {
  if (!speakersApartAllowed) return null;
  final engine = VoiceEngine.instance;
  if (!await engine.modelPresent()) return null;
  final split = await _segmentationFile();
  final voice = (await engine.modelFile()).path;
  final wav = path.toLowerCase().endsWith('.wav');
  final turns = <SpeakerTurn>[];
  // Everyone found in a piece, with what the voice is like.
  final prints = <List<double>?>[];
  for (var a = 0.0; a < total; a += _pieceSec) {
    // A last piece of a few seconds goes with the one before.
    final last = total - (a + _pieceSec) < 30;
    final b = last ? total : a + _pieceSec;
    final pcm = wav
        ? await readWavRange(path, a, b)
        : await engine.decodeRanges(path, [(a, b)]);
    if (pcm.isEmpty) break;
    final (found, voices) = await _runTurns(split.path, voice, pcm);
    for (final t in found) {
      turns.add((
        start: t.start + a,
        end: t.end + a,
        who: prints.length + t.who,
      ));
    }
    prints.addAll(voices);
    if (last) break;
  }
  return linkPieces(turns, prints);
}

/// Gives the speakers of all pieces one number each: those whose [prints]
/// are alike are the same person. A speaker with too little speech for a
/// print is left out, and the lines go to whoever is heard around them.
@visibleForTesting
List<SpeakerTurn> linkPieces(
  List<SpeakerTurn> turns,
  List<List<double>?> prints,
) {
  if (prints.every((p) => p == null)) return turns;
  final labels = groupVoices(prints, threshold: voiceThreshold);
  return [
    for (final t in turns)
      if (prints[t.who] != null)
        (start: t.start, end: t.end, who: labels[t.who].codeUnitAt(0) - 65),
  ];
}

/// Tells the lines [segs] apart by [turns]. Lines that already have a
/// speaker keep it, and [unknownSpeaker] ones get the label of the same
/// voice, or a new one. A line in which somebody else goes on is parted
/// there; [part] says which lines may be.
List<Segment> labelByTurns(
  List<Segment> segs,
  List<SpeakerTurn> turns, {
  List<String> langs = const [],
  bool Function(Segment)? part,
}) {
  if (turns.isEmpty) return segs;
  // Voices of the speakers the service has told already.
  final votes = <int, Map<String, double>>{};
  for (final s in segs) {
    if (s.speaker == unknownSpeaker) continue;
    for (final t in turns) {
      final sec = _shared(s, t);
      if (sec <= 0) continue;
      final v = votes.putIfAbsent(t.who, () => {});
      v[s.speaker] = (v[s.speaker] ?? 0) + sec;
    }
  }
  final names = {
    for (final e in votes.entries)
      e.key: e.value.entries.reduce((a, b) => b.value > a.value ? b : a).key,
  };
  final used = {
    for (final s in segs)
      if (s.speaker != unknownSpeaker) s.speaker,
  };
  String nameOf(int who) => names.putIfAbsent(who, () {
    final l = nextLabel(used);
    used.add(l);
    return l;
  });

  final out = <Segment>[];
  for (final s in segs) {
    if (s.speaker != unknownSpeaker) {
      out.add(s);
      continue;
    }
    final parts = part?.call(s) ?? true
        ? _parts(s, turns, langs)
        : [(line: s, who: _mostly(s, turns))];
    for (final p in parts) {
      out.add(p.line.withSpeaker(nameOf(p.who)));
    }
  }
  return out;
}

double _shared(Segment s, SpeakerTurn t) =>
    math.min(s.end, t.end) - math.max(s.start, t.start);

/// Who speaks most of [s], or the nearest speaker when nobody was heard.
int _mostly(Segment s, List<SpeakerTurn> turns) {
  final secs = <int, double>{};
  for (final t in turns) {
    final sec = _shared(s, t);
    if (sec > 0) secs[t.who] = (secs[t.who] ?? 0) + sec;
  }
  if (secs.isNotEmpty) {
    return secs.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }
  return turns.reduce((a, b) => _shared(s, b) > _shared(s, a) ? b : a).who;
}

/// Shortest time a speaker holds the floor within a line to get an own one.
const _partSec = 1.0;

/// [s] in one part for each speaker who follows another in it. The words are
/// shared out by time and parted at the nearest place the language allows.
List<({Segment line, int who})> _parts(
  Segment s,
  List<SpeakerTurn> turns,
  List<String> langs,
) {
  final whole = [(line: s, who: _mostly(s, turns))];
  final runs = <({double start, double end, int who})>[];
  final inside = [
    for (final t in turns)
      if (_shared(s, t) >= _partSec) t,
  ]..sort((a, b) => a.start.compareTo(b.start));
  for (final t in inside) {
    final from = math.max(s.start, t.start), to = math.min(s.end, t.end);
    if (runs.isNotEmpty && runs.last.who == t.who) {
      final r = runs.removeLast();
      runs.add((start: r.start, end: math.max(r.end, to), who: r.who));
    } else {
      runs.add((start: from, end: to, who: t.who));
    }
  }
  if (runs.length < 2) return whole;
  final out = <({Segment line, int who})>[];
  var at = 0;
  var from = s.start;
  for (final (i, r) in runs.indexed) {
    if (i + 1 == runs.length) {
      out.add((line: _cut(s, at, s.text.length, from, s.end), who: r.who));
      break;
    }
    // Between the end of one and the beginning of the next; they may overlap.
    final when = ((r.end + runs[i + 1].start) / 2).clamp(from, s.end);
    final cut = placeNear(
      s.text,
      (when - s.start) / (s.end - s.start),
      lineLanguage(s.text, langs),
    );
    if (cut == null || cut <= at) return whole;
    out.add((line: _cut(s, at, cut, from, when.toDouble()), who: r.who));
    at = cut;
    from = when.toDouble();
  }
  return out.any((p) => p.line.text.isEmpty) ? whole : out;
}

Segment _cut(Segment s, int a, int b, double from, double to) {
  final text = s.text.substring(a, b).trim();
  return Segment(
    speaker: s.speaker,
    text: text,
    start: from,
    end: to,
    confidence: s.confidence,
    unsure: [
      for (final w in s.unsure)
        if (text.contains(w)) w,
    ],
    // Its translation was of the whole line.
    lang: s.lang,
  );
}

/// Gets the voice model when it is missing and costs no mobile data. Whoever
/// installed a language pack before it came along has none.
Future<void> fetchVoiceModel() async {
  final engine = VoiceEngine.instance;
  if (!speakersApartAllowed || await engine.modelPresent()) return;
  try {
    final net = await Connectivity().checkConnectivity();
    if (!net.contains(ConnectivityResult.wifi) &&
        !net.contains(ConnectivityResult.ethernet)) {
      return;
    }
    await engine.download().timeout(const Duration(minutes: 3));
  } catch (e) {
    debugPrint('voice model not downloaded: $e');
  }
}

/// The model that finds where speakers change. It comes with the app.
Future<File> _segmentationFile() async {
  const name = 'pyannote_segmentation_3.int8.onnx';
  final dir = (await VoiceEngine.instance.modelFile()).parent;
  final f = File('${dir.path}/$name');
  final data = await rootBundle.load('assets/voice/$name');
  if (!await f.exists() || await f.length() != data.lengthInBytes) {
    final tmp = File('${f.path}.part');
    await tmp.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      flush: true,
    );
    await tmp.rename(f.path);
  }
  return f;
}

/// Turns of one piece, and a print of each speaker in it by number. Runs
/// anywhere sherpa-onnx loads.
(List<SpeakerTurn>, List<List<double>?>) turnsOf(
  String segmentation,
  String voice,
  Float32List pcm,
) {
  sherpa.initBindings();
  final d = sherpa.OfflineSpeakerDiarization(
    sherpa.OfflineSpeakerDiarizationConfig(
      segmentation: sherpa.OfflineSpeakerSegmentationModelConfig(
        pyannote: sherpa.OfflineSpeakerSegmentationPyannoteModelConfig(
          model: segmentation,
          windowShiftRatio: _step,
        ),
        numThreads: 2,
        debug: false,
      ),
      embedding: sherpa.SpeakerEmbeddingExtractorConfig(
        model: voice,
        numThreads: 2,
        debug: false,
      ),
      clustering: const sherpa.FastClusteringConfig(
        numClusters: -1,
        threshold: _sameVoice,
      ),
      minDurationOn: .3,
      minDurationOff: .5,
    ),
  );
  final List<SpeakerTurn> turns;
  try {
    turns = [
      for (final x in d.process(samples: pcm))
        (start: x.start, end: x.end, who: x.speaker),
    ]..sort((a, b) => a.start.compareTo(b.start));
  } finally {
    d.free();
  }
  final count = turns.fold(0, (n, t) => math.max(n, t.who + 1));
  final pieces = [
    for (var who = 0; who < count; who++) _speech(pcm, turns, who),
  ];
  return (
    turns,
    [
      for (final (i, p) in computeEmbeddings(voice, pieces).indexed)
        pieces[i].length < _printSec * 16000 ? null : p,
    ],
  );
}

/// Up to 30 s of [who], from the longest turns.
Float32List _speech(Float32List pcm, List<SpeakerTurn> turns, int who) {
  final mine = turns.where((t) => t.who == who).toList()
    ..sort((a, b) => (b.end - b.start).compareTo(a.end - a.start));
  final out = <double>[];
  for (final t in mine) {
    if (out.length >= 30 * 16000) break;
    final a = (t.start * 16000).round().clamp(0, pcm.length);
    final b = (math.min(t.end, t.start + 10) * 16000).round();
    out.addAll(Float32List.sublistView(pcm, a, b.clamp(a, pcm.length)));
  }
  return Float32List.fromList(out);
}

// Started from a top-level function so that the closure carries nothing else
// into the other isolate.
Future<(List<SpeakerTurn>, List<List<double>?>)> _runTurns(
  String segmentation,
  String voice,
  Float32List pcm,
) => Isolate.run(() => turnsOf(segmentation, voice, pcm));
