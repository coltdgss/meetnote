/// Undo for the user's edits to a meeting: a copy of the meeting is kept
/// before each change, so the latest changes can be taken back one by one.
library;

import 'dart:convert';

import '../models.dart';
import 'verify.dart';

class EditHistory {
  EditHistory({this.limit = 30});

  /// How many steps are kept; older ones are dropped.
  final int limit;

  final List<({String label, String json, int report, int transcript})> _steps =
      [];

  bool get canUndo => _steps.isNotEmpty;

  /// What the next undo takes back, e.g. "Delete line".
  String? get lastLabel => _steps.isEmpty ? null : _steps.last.label;

  int get length => _steps.length;

  /// Which report the next undo's copy was made with (see [record]).
  int? get lastReport => _steps.isEmpty ? null : _steps.last.report;

  /// Which transcript the next undo's copy was made with (see [record]).
  int? get lastTranscript => _steps.isEmpty ? null : _steps.last.transcript;

  /// Keeps a copy of [m] as it is now, before a change called [label].
  /// [report] counts the reports written so far, so an undo can tell that
  /// a new one arrived since; [transcript] does the same for transcripts.
  void record(Meeting m, String label, {int report = 0, int transcript = 0}) {
    _steps.add((
      label: label,
      json: jsonEncode(m.toJson()),
      report: report,
      transcript: transcript,
    ));
    if (_steps.length > limit) _steps.removeAt(0);
  }

  /// Drops the latest copy, for a change that was cancelled after all.
  void discardLast() {
    if (_steps.isNotEmpty) _steps.removeLast();
  }

  /// The meeting as it was before the latest change, or null.
  Meeting? undo() {
    if (_steps.isEmpty) return null;
    final s = _steps.removeLast();
    return Meeting.fromJson(jsonDecode(s.json) as Map<String, dynamic>);
  }

  void clear() => _steps.clear();
}

/// Puts [before] (from [EditHistory.undo]) back into [cur], in place, but
/// keeps what processing wrote since: its status and timings always, and
/// the report when a new one arrived after the edit ([reportChanged]). Undo
/// of a rename must not bring back last hour's report.
///
/// The recording and what is known about it (its file, which compressing
/// replaces, and the parts still to transcribe) are never an edit, so they
/// stay too. With [transcriptChanged] the meeting was transcribed again
/// after the edit: its new lines and speakers stay.
void applyUndo(
  Meeting cur,
  Meeting before, {
  required bool reportChanged,
  bool transcriptChanged = false,
}) {
  final now = Meeting.fromJson(cur.toJson());
  final status = cur.status, error = cur.error, timings = cur.timings;
  final sttJob = cur.sttJob, sttProvider = cur.sttProvider;
  final analysis = cur.analysis, mode = cur.analysisMode;
  final llm = cur.llmProvider, skipped = cur.llmSkipped;
  final stale = cur.analysisStale;
  String lines(Meeting m) => jsonEncode(m.toJson()['segments']);
  final sameLines = transcriptChanged || lines(cur) == lines(before);
  cur.assignFrom(before);
  cur
    ..status = status
    ..error = error
    ..timings = timings
    ..sttJob = sttJob
    ..sttProvider = sttProvider
    ..transcriptPending = now.transcriptPending
    ..audioFile = now.audioFile
    ..durationSec = now.durationSec
    ..micGaps = now.micGaps
    ..voiced = now.voiced
    ..liveStt = now.liveStt
    ..livePending = now.livePending
    ..heardAgain = now.heardAgain
    ..translatedOnPc = now.translatedOnPc
    ..translatedByAi = now.translatedByAi
    ..translatedLive = now.translatedLive
    ..translatedOffline = now.translatedOffline
    ..liveGaps = now.liveGaps
    ..liveChunks = now.liveChunks;
  if (transcriptChanged) {
    cur
      ..segments = now.segments
      ..speakerNames = now.speakerNames
      ..speakerGuesses = now.speakerGuesses
      ..speakerSide = now.speakerSide
      ..speakerVoice = now.speakerVoice
      ..speakerPrints = now.speakerPrints
      ..terms = now.terms
      ..doubts = now.doubts
      ..deviceSpans = now.deviceSpans
      ..analysisStale = stale;
  }
  if (reportChanged) {
    cur
      ..analysisMode = mode
      ..llmProvider = llm
      ..llmSkipped = skipped;
    if (sameLines) {
      cur
        ..analysis = analysis
        ..analysisStale = stale;
    } else {
      // The new report was written from the edited lines.
      cur
        ..analysis = analysis == null
            ? null
            : verifyAnalysis(analysis, cur.segments)
        ..analysisStale = analysis != null;
    }
  }
}
