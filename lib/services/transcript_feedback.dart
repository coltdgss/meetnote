/// Ratings and problem reports on one meeting's transcript. Ratings stay in
/// a small file on the device (and add to anonymous totals when the user
/// shares them, see improve.dart); a report is a text file the user saves
/// and shares where they like.
library;

import 'dart:convert';
import 'dart:io';

import '../brand.dart';
import '../models.dart';
import '../platform.dart';
import 'app_log.dart';
import 'bug_report.dart';
import 'improve.dart';
import 'speech_gate.dart';

/// What can be wrong with a transcript.
const transcriptProblems = ['invented', 'missed', 'words', 'speaker', 'other'];

/// Keeps a rating ([good] or not) of [m]'s transcript in
/// transcript_feedback.jsonl, one JSON object a line.
Future<void> saveTranscriptRating(
  Meeting m, {
  required bool good,
  String? problem,
}) async {
  await Improve.instance.rated(m, good: good, problem: problem);
  try {
    final dir = await appDocumentsDir();
    final f = File(
      '${dir.path}${Platform.pathSeparator}transcript_feedback.jsonl',
    );
    await f.writeAsString(
      '${jsonEncode({'at': DateTime.now().toIso8601String(), 'meeting': m.id, 'good': good, 'problem': ?problem, 'stt': m.sttProvider, 'live': m.liveStt, 'lines': m.segments.length})}\n',
      mode: FileMode.append,
      flush: true,
    );
  } catch (_) {}
}

/// What the app knows about how [m]'s audio sounded: length, how much of it
/// was loud enough to be speech, and lines that sit in silence. Times and
/// counts only, no words.
String audioFacts(Meeting m) {
  final voiced = m.voiced;
  final b = StringBuffer()
    ..writeln('duration: ${fmtTime(m.durationSec)}')
    ..writeln('lines: ${m.segments.length}')
    ..writeln('stt: ${m.sttProvider ?? '-'}, live: ${m.liveStt ?? '-'}')
    ..writeln('mic gaps: ${m.micGaps.length}');
  if (voiced == null) {
    b.writeln('voice levels: not recorded');
  } else {
    final map = SpeechMap(List.of(voiced));
    b.writeln(
      'voice: ${map.seconds.toStringAsFixed(1)} s in '
      '${voiced.length} stretches (threshold $voiceDb dBFS)',
    );
    final silent = [
      for (final (i, s) in m.segments.indexed)
        if (!map.heard(s.start, s.end, pad: 4)) i,
    ];
    if (silent.isNotEmpty) {
      b.writeln(
        'lines in silence: ${silent.length} '
        '(${silent.take(20).map((i) => '#${i + 1} ${fmtTime(m.segments[i].start)}').join(', ')})',
      );
    }
    if (voiced.isNotEmpty) {
      b.writeln(
        'voiced: ${voiced.take(30).map((v) => '${v.$1.toStringAsFixed(1)}-${v.$2.toStringAsFixed(1)}').join(' ')}'
        '${voiced.length > 30 ? ' …' : ''}',
      );
    }
  }
  return b.toString();
}

/// The text of a transcript problem report: the problem, the user's note,
/// the audio facts, the transcript only when [withText], then the usual bug
/// report (settings without keys, steps, log).
Future<String> buildTranscriptReport(
  Meeting m, {
  required String problem,
  String note = '',
  bool withText = false,
}) async {
  final b = StringBuffer()
    ..writeln('${Brand.name} transcript report')
    ..writeln('meeting: ${m.id} ${m.createdAt.toIso8601String()}')
    ..writeln('problem: $problem')
    ..writeln('note: ${note.trim().isEmpty ? '-' : redactSecrets(note.trim())}')
    ..writeln()
    ..writeln('## Audio')
    ..write(audioFacts(m));
  if (withText) {
    b
      ..writeln()
      ..writeln('## Transcript');
    for (final (i, s) in m.segments.indexed) {
      b.writeln('#${i + 1} ${fmtTime(s.start)} ${s.speaker}: ${s.text}');
    }
  }
  b
    ..writeln()
    ..writeln(await buildBugReport(meetings: [m]));
  return b.toString();
}
