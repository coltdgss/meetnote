/// Pure helpers for voice recognition: WAV parsing, choosing the audio of
/// each speaker, comparing voice embeddings and matching speakers to people.
/// No Flutter or native code here, so all of it is unit tested.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../models.dart';

/// Reads 16-bit PCM WAV bytes into mono float samples (-1..1).
/// Returns the samples and the sample rate, or null if the file is not
/// 16-bit PCM WAV.
({Float32List samples, int rate})? parseWav(Uint8List bytes) {
  if (bytes.length < 44) return null;
  final d = ByteData.sublistView(bytes);
  String tag(int o) => String.fromCharCodes(bytes.sublist(o, o + 4));
  if (tag(0) != 'RIFF' || tag(8) != 'WAVE') return null;
  var o = 12;
  int? channels, rate, bits;
  while (o + 8 <= bytes.length) {
    final id = tag(o);
    final size = d.getUint32(o + 4, Endian.little);
    final body = o + 8;
    if (id == 'fmt ') {
      final format = d.getUint16(body, Endian.little);
      channels = d.getUint16(body + 2, Endian.little);
      rate = d.getUint32(body + 4, Endian.little);
      bits = d.getUint16(body + 14, Endian.little);
      if (format != 1 && format != 0xFFFE) return null;
    } else if (id == 'data') {
      if (channels == null || rate == null || bits != 16) return null;
      // A recorder that was stopped abruptly may leave size 0 or too big.
      final end = (size == 0 || body + size > bytes.length)
          ? bytes.length
          : body + size;
      final frames = (end - body) ~/ (2 * channels);
      final out = Float32List(frames);
      for (var i = 0; i < frames; i++) {
        var sum = 0.0;
        for (var c = 0; c < channels; c++) {
          sum += d.getInt16(body + (i * channels + c) * 2, Endian.little);
        }
        out[i] = sum / channels / 32768.0;
      }
      return (samples: out, rate: rate);
    }
    o = body + size + (size.isOdd ? 1 : 0);
  }
  return null;
}

/// Time ranges (seconds) of a speaker's clearest lines to build a voice
/// print from: the longest lines first, each cut to [maxPiece] seconds,
/// skipping lines shorter than [minPiece], until [total] seconds.
List<(double, double)> voiceRanges(
  List<Segment> segments,
  String label, {
  double total = 40,
  double maxPiece = 12,
  double minPiece = 1.5,
}) {
  final mine =
      segments
          .where((s) => s.speaker == label && s.end - s.start >= minPiece)
          .toList()
        ..sort((a, b) => (b.end - b.start).compareTo(a.end - a.start));
  final out = <(double, double)>[];
  var sum = 0.0;
  for (final s in mine) {
    if (sum >= total) break;
    // Skip the first and last 0.2 s, where neighbours' words often bleed in.
    final a = s.start + .2;
    final b = math.min(s.end - .2, a + math.min(maxPiece, total - sum));
    if (b - a < 1) continue;
    out.add((a, b));
    sum += b - a;
  }
  out.sort((x, y) => x.$1.compareTo(y.$1));
  return out;
}

double cosine(List<double> a, List<double> b) {
  if (a.length != b.length || a.isEmpty) return 0;
  var dot = 0.0, na = 0.0, nb = 0.0;
  for (var i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
    na += a[i] * a[i];
    nb += b[i] * b[i];
  }
  if (na == 0 || nb == 0) return 0;
  return dot / math.sqrt(na * nb);
}

/// Unit-length average of several embeddings.
List<double> meanEmbedding(List<List<double>> list) {
  if (list.isEmpty) return const [];
  final dim = list.first.length;
  final out = List<double>.filled(dim, 0);
  for (final e in list) {
    if (e.length != dim) continue;
    final n = math.sqrt(e.fold<double>(0, (a, x) => a + x * x));
    if (n == 0) continue;
    for (var i = 0; i < dim; i++) {
      out[i] += e[i] / n;
    }
  }
  final n = math.sqrt(out.fold<double>(0, (a, x) => a + x * x));
  return n == 0 ? out : [for (final x in out) x / n];
}

/// How sure a voice match must be. CAM++ embeddings of the same person
/// usually score 0.65-0.9, different people below 0.5.
const voiceThreshold = 0.55;

/// The best score must beat the second-best person by this much.
const voiceMargin = 0.08;

/// Matches each speaker label to at most one person and each person to at
/// most one label, best scores first. [people] maps person id to that
/// person's voice samples. Returns label -> (person id, score).
Map<String, (String, double)> matchVoices(
  Map<String, List<double>> speakers,
  Map<String, List<List<double>>> people, {
  double threshold = voiceThreshold,
  double margin = voiceMargin,
}) {
  final means = {
    for (final e in people.entries)
      if (e.value.isNotEmpty) e.key: meanEmbedding(e.value),
  };
  final pairs = <(String, String, double)>[];
  for (final s in speakers.entries) {
    final scores = [
      for (final p in means.entries) (p.key, cosine(s.value, p.value)),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    if (scores.isEmpty || scores.first.$2 < threshold) continue;
    // Two people sounding alike: too close to call.
    if (scores.length > 1 && scores.first.$2 - scores[1].$2 < margin) continue;
    for (final x in scores) {
      if (x.$2 >= threshold) pairs.add((s.key, x.$1, x.$2));
    }
  }
  pairs.sort((a, b) => b.$3.compareTo(a.$3));
  final out = <String, (String, double)>{};
  final taken = <String>{};
  for (final (label, person, score) in pairs) {
    if (out.containsKey(label) || taken.contains(person)) continue;
    out[label] = (person, score);
    taken.add(person);
  }
  return out;
}

/// Groups lines by voice when live transcription gave no speaker labels.
/// [prints] holds one voice print per line, or null for lines too short to
/// tell. Returns one label per line (A, B, C...): a line joins the closest
/// group above [threshold], else starts a new one (at most [maxSpeakers]);
/// lines without a print take the label of the line before (or after).
List<String> groupVoices(
  List<List<double>?> prints, {
  double threshold = 0.5,
  int maxSpeakers = 8,
}) {
  final groups = <List<List<double>>>[];
  final centres = <List<double>>[];
  final out = List<int>.filled(prints.length, -1);
  int best(List<double> p) {
    var bi = -1;
    var bs = -2.0;
    for (var i = 0; i < centres.length; i++) {
      final s = cosine(p, centres[i]);
      if (s > bs) {
        bs = s;
        bi = i;
      }
    }
    if (bi < 0 || (bs < threshold && centres.length < maxSpeakers)) return -1;
    return bi;
  }

  for (var i = 0; i < prints.length; i++) {
    final p = prints[i];
    if (p == null || p.isEmpty) continue;
    var g = best(p);
    if (g < 0) {
      groups.add([p]);
      centres.add(meanEmbedding([p]));
      g = groups.length - 1;
    } else {
      groups[g].add(p);
      centres[g] = meanEmbedding(groups[g]);
    }
    out[i] = g;
  }
  // Second pass against the final centres, so early lines are not stuck in
  // a group formed before the voices were well known.
  for (var i = 0; i < prints.length; i++) {
    final p = prints[i];
    if (p == null || p.isEmpty || centres.isEmpty) continue;
    var bi = 0;
    var bs = -2.0;
    for (var j = 0; j < centres.length; j++) {
      final s = cosine(p, centres[j]);
      if (s > bs) {
        bs = s;
        bi = j;
      }
    }
    out[i] = bi;
  }
  // Number groups in order of first appearance.
  final order = <int, int>{};
  for (final g in out) {
    if (g >= 0) order.putIfAbsent(g, () => order.length);
  }
  final labels = <String>[];
  for (var i = 0; i < out.length; i++) {
    var g = out[i];
    if (g < 0) {
      // Borrow from the nearest line before, else after.
      for (var k = i - 1; k >= 0 && g < 0; k--) {
        g = out[k];
      }
      for (var k = i + 1; k < out.length && g < 0; k++) {
        g = out[k];
      }
    }
    labels.add(String.fromCharCode(65 + (g < 0 ? 0 : order[g]!) % 26));
  }
  return labels;
}
