import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models.dart';
import '../settings.dart';
import 'live_stt.dart';
import 'llm.dart';
import 'prompts.dart';
import 'usage.dart';
import 'verify.dart';

/// Sends one stretch of transcript and returns the parsed [chunkSchema] answer.
typedef ChunkRequest = Future<Map<String, dynamic>> Function(
  String system,
  String transcript,
);

/// Works through a meeting while it is still being recorded: every
/// [every] seconds of audio, the lines heard since the last stretch go to
/// the fast model, which finds terms, likely mishearings and names and
/// writes short notes. After the meeting only the last stretch is left for
/// the term pass, and the notes show as a draft summary meanwhile.
class RollingNotes extends ChangeNotifier {
  RollingNotes({
    required this.lines,
    required this.clock,
    required this.request,
    required this.system,
    this.header = '',
    this.every = 600,
    this.minLines = 4,
  });

  /// Transcript lines so far (live transcription adds to this list).
  final List<Segment> Function() lines;

  /// Seconds of audio recorded so far.
  final double Function() clock;
  final ChunkRequest request;
  final String system;

  /// Known terms, participants and mishearings, sent before each stretch.
  final String header;
  final double every;
  final int minLines;

  /// Stretches done so far, oldest first.
  final List<LiveChunk> chunks = [];
  bool busy = false;
  String? error;

  int _from = 0;
  double _since = 0;
  DateTime _retryAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _closed = false;
  VoidCallback? _detach;

  /// Notes for a live transcription, or null when they are off (free plan,
  /// no analysis key, or switched off in Settings).
  static RollingNotes? forLive(
    LiveTranscriber live,
    Settings s, {
    String? outputLang,
  }) {
    if (!s.liveNotesOn) return null;
    if (Usage.instance.overLimit(s.effectiveLlm, free: s.isFree)) return null;
    final ai = Analyzer.fromSettings(s, fast: true, part: 'notes');
    final r = RollingNotes(
      lines: () => live.lines,
      clock: () => live.seconds,
      request: ai.chunkNotes,
      system: chunkSystemPrompt(
        outputLang ?? s.outputLang,
        meaningLang: s.effectiveUiLang,
      ),
      header: knownTermsHeader(s),
    );
    live.addListener(r.poll);
    r._detach = () => live.removeListener(r.poll);
    return r;
  }

  /// Starts the next stretch when enough audio and lines have come in.
  void poll() {
    if (busy || _closed) return;
    final all = lines();
    if (all.length - _from < minLines) return;
    if (clock() - _since < every) return;
    if (DateTime.now().isBefore(_retryAt)) return;
    unawaited(_run(all));
  }

  Future<void> _run(List<Segment> all) async {
    busy = true;
    notifyListeners();
    final upto = all.length;
    final part = List.of(all.sublist(_from, upto));
    final at = clock();
    try {
      final res = await request(system, chunkPrompt(part, chunks, header));
      if (_closed) return;
      chunks.add(chunkFromAnswer(res, part));
      _from = upto;
      _since = at;
      error = null;
    } catch (e) {
      // Tried again a little later; the lines stay for the next stretch.
      debugPrint('rolling notes: $e');
      error = '$e';
      _retryAt = DateTime.now().add(const Duration(minutes: 2));
    } finally {
      busy = false;
      if (!_closed) notifyListeners();
    }
  }

  /// Stops making notes; a stretch still on its way is dropped.
  void close() {
    _closed = true;
    _detach?.call();
    _detach = null;
  }

  @override
  void dispose() {
    close();
    super.dispose();
  }
}

/// Known terms, participants and mishearings, for the term pass and for
/// notes made while recording. [more] are terms found earlier in this meeting.
String knownTermsHeader(Settings s, [List<String> more = const []]) {
  final known = sttKeyterms(s.hearingText, [...more, ...s.learnedTerms]);
  return [
    if (known.isNotEmpty) 'Known terms: ${known.join(', ')}',
    if (s.knownPeople.isNotEmpty)
      'Known participants: ${s.knownPeople.join(', ')}',
    if (s.learnedFixes.isNotEmpty)
      'Known mishearings (wrong -> right): ${s.learnedFixes.entries.map((e) => '${e.key} -> ${e.value}').join('; ')}',
  ].map((l) => '$l\n').join();
}

/// The request for one stretch: what is known, the notes of earlier
/// stretches, then the stretch's lines numbered from 1.
String chunkPrompt(List<Segment> part, List<LiveChunk> earlier, String header) {
  final b = StringBuffer(header);
  if (earlier.isNotEmpty) {
    b.writeln('\nEarlier in this meeting:');
    for (final c in earlier) {
      b.writeln('- ${fmtTime(c.start)}-${fmtTime(c.end)}: ${c.notes}');
    }
  }
  b.writeln('\nThis stretch:');
  for (final (i, x) in part.indexed) {
    final who = x.speaker.trim().isEmpty ? '' : '${x.speaker}: ';
    b.writeln('[#${i + 1} ${fmtTime(x.start)}] $who${x.text}');
  }
  return b.toString();
}

/// Turns the model's answer for a stretch into times in the recording.
LiveChunk chunkFromAnswer(Map<String, dynamic> res, List<Segment> part) {
  Segment? at(Object? seg) {
    if (part.isEmpty) return null;
    final n = seg is num ? seg.toInt() : int.tryParse('$seg');
    if (n == null) return null;
    return part[(n - 1).clamp(0, part.length - 1)];
  }

  List<Map> maps(Object? v) => [
    for (final x in (v is List ? v : const []))
      if (x is Map) x,
  ];
  String s(Object? v) => '${v ?? ''}'.trim();

  return LiveChunk(
    start: part.isEmpty ? 0 : part.first.start,
    end: part.isEmpty ? 0 : part.last.end,
    notes: s(res['notes']),
    terms: [
      for (final t in (res['terms'] is List ? res['terms'] as List : const []))
        if (s(t).isNotEmpty) s(t),
    ],
    fixes: [
      for (final c in maps(res['corrections']))
        if (at(c['seg']) != null && s(c['wrong']).isNotEmpty)
          LiveFix(
            time: at(c['seg'])!.start,
            wrong: '${c['wrong']}',
            right: '${c['right'] ?? ''}',
          ),
    ],
    names: [
      for (final g in maps(res['speakers']))
        if (at(g['seg']) != null && s(g['name']).isNotEmpty)
          LiveName(time: at(g['seg'])!.start, name: s(g['name'])),
    ],
    meanings: parseMeanings(res['meanings']),
    topics: [
      for (final t in maps(res['topics']))
        if (at(t['start_seg']) != null && s(t['topic']).isNotEmpty)
          LiveTopic(
            start: at(t['start_seg'])!.start,
            end: (at(t['end_seg']) ?? at(t['start_seg'])!).end,
            topic: s(t['topic']),
            summary: s(t['summary']),
          ),
    ],
  );
}

/// What the notes made while recording add to the final transcript:
/// mishearings fixed in the lines they were found in, terms, and speaker
/// names for the labels the final transcript has at those times.
/// [coveredUntil] is where the notes end: the term pass only needs the
/// lines after it.
({
  List<Segment> segments,
  List<String> terms,
  Map<String, String> guesses,
  Map<String, String> meanings,
  double coveredUntil,
})
mergeChunks(List<Segment> segments, List<LiveChunk> chunks) {
  int? nearest(double t) {
    int? best;
    var gap = double.infinity;
    for (final (i, x) in segments.indexed) {
      final d = (x.start - t).abs();
      if (d < gap) {
        gap = d;
        best = i;
      }
    }
    // A line more than 5 seconds away is not the one the note was about.
    return gap <= 5 ? best : null;
  }

  final corrections = [
    for (final c in chunks)
      for (final f in c.fixes)
        if (nearest(f.time) case final i?)
          {'seg': i + 1, 'wrong': f.wrong, 'right': f.right},
  ];
  final guesses = <String, String>{};
  for (final c in chunks) {
    for (final n in c.names) {
      final i = nearest(n.time);
      if (i == null) continue;
      final label = segments[i].speaker;
      if (label.trim().isNotEmpty) guesses.putIfAbsent(label, () => n.name);
    }
  }
  final terms = <String>[];
  for (final c in chunks) {
    for (final t in c.terms) {
      if (!terms.contains(t)) terms.add(t);
    }
  }
  return (
    segments: applyCorrections(segments, corrections).segments,
    terms: terms,
    guesses: guesses,
    meanings: {for (final c in chunks) ...c.meanings},
    coveredUntil: chunks.isEmpty
        ? 0
        : chunks.map((c) => c.end).reduce((a, b) => a > b ? a : b),
  );
}
