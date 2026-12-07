/// Data model for one recorded meeting.
library;

enum MeetingStatus { recorded, transcribing, analyzing, done, error, recording }

class Segment {
  Segment({
    required this.speaker,
    required this.text,
    required this.start,
    required this.end,
    this.original,
    this.confidence,
    this.unsure = const [],
  });

  /// Raw speaker label from the speech-to-text provider (A, B, C...).
  final String speaker;
  final String text;

  /// Seconds from the start of the recording.
  final double start;
  final double end;

  /// The text as speech recognition wrote it, when it was later changed by
  /// the user or by the term pass. Null if the text is unchanged.
  final String? original;

  /// How sure speech recognition was of this line (0-1), when it says.
  final double? confidence;

  /// Words speech recognition was unsure of.
  final List<String> unsure;

  /// A copy said by another speaker label.
  Segment withSpeaker(String label) => Segment(
    speaker: label,
    text: text,
    start: start,
    end: end,
    original: original,
    confidence: confidence,
    unsure: unsure,
  );

  /// A copy with new text that remembers the first recognised text.
  Segment withText(String newText) => Segment(
    speaker: speaker,
    text: newText,
    start: start,
    end: end,
    original: newText == (original ?? text) ? null : (original ?? text),
    confidence: confidence,
    unsure: [
      for (final w in unsure)
        if (newText.contains(w)) w,
    ],
  );

  Map<String, dynamic> toJson() => {
    'speaker': speaker,
    'text': text,
    'start': start,
    'end': end,
    if (original != null) 'original': original,
    if (confidence != null) 'conf': confidence,
    if (unsure.isNotEmpty) 'unsure': unsure,
  };

  factory Segment.fromJson(Map<String, dynamic> j) => Segment(
    speaker: '${j['speaker'] ?? '?'}',
    text: '${j['text'] ?? ''}',
    start: (j['start'] as num?)?.toDouble() ?? 0,
    end: (j['end'] as num?)?.toDouble() ?? 0,
    original: j['original'] as String?,
    confidence: (j['conf'] as num?)?.toDouble(),
    unsure: [for (final w in (j['unsure'] as List?) ?? const []) '$w'],
  );
}

/// A transcript line the app thinks may be misheard, and why.
class Doubt {
  Doubt({
    required this.line,
    required this.kind,
    required this.text,
    this.hint = '',
  });

  /// Index in Meeting.segments.
  final int line;

  /// sound: read like a known term (hint) but written differently;
  /// latin: Japanese written in Latin letters (hint: the Japanese word);
  /// unknown: kanji not in the dictionary; unsure: low recognition
  /// confidence (hint: percent).
  final String kind;
  final String text;
  final String hint;

  Map<String, dynamic> toJson() => {
    'line': line,
    'kind': kind,
    'text': text,
    if (hint.isNotEmpty) 'hint': hint,
  };

  factory Doubt.fromJson(Map<String, dynamic> j) => Doubt(
    line: (j['line'] as num?)?.toInt() ?? 0,
    kind: '${j['kind'] ?? ''}',
    text: '${j['text'] ?? ''}',
    hint: '${j['hint'] ?? ''}',
  );
}

/// A speaker label matched to a saved person by voice.
class VoiceMatch {
  VoiceMatch({required this.personId, required this.score});
  final String personId;

  /// Cosine similarity of the voices, 0-1.
  final double score;

  Map<String, dynamic> toJson() => {'person': personId, 'score': score};

  factory VoiceMatch.fromJson(Map<String, dynamic> j) => VoiceMatch(
    personId: '${j['person'] ?? ''}',
    score: (j['score'] as num?)?.toDouble() ?? 0,
  );
}

/// A stretch of a recording where the microphone delivered no sound, e.g.
/// because a phone call or another app took the microphone, or the
/// microphone privacy switch is off. Times are seconds in the audio file.
class MicGap {
  MicGap({required this.start, required this.end, required this.reason});

  final double start;
  final double end;

  /// call: a phone or VoIP call was active; silenced: Android silenced this
  /// app's recording (another app has the microphone); no_signal: the
  /// microphone delivered pure digital silence for another reason.
  final String reason;

  Map<String, dynamic> toJson() => {
    'start': start,
    'end': end,
    'reason': reason,
  };

  factory MicGap.fromJson(Map<String, dynamic> j) => MicGap(
    start: (j['start'] as num?)?.toDouble() ?? 0,
    end: (j['end'] as num?)?.toDouble() ?? 0,
    reason: '${j['reason'] ?? 'no_signal'}',
  );
}

class Meeting {
  Meeting({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.audioFile,
    this.durationSec = 0,
    this.status = MeetingStatus.recorded,
    this.error,
    List<Segment>? segments,
    Map<String, String>? speakerNames,
    List<String>? terms,
    Map<String, String>? speakerGuesses,
    List<Doubt>? doubts,
    Map<String, VoiceMatch>? speakerVoice,
    Map<String, List<double>>? speakerPrints,
    List<MicGap>? micGaps,
    List<MicGap>? liveGaps,
    this.liveStt,
    this.livePending = false,
    this.analysis,
    this.sttProvider,
    this.llmProvider,
    List<String>? llmSkipped,
    this.analysisMode,
    this.analysisStale = false,
    Map<String, int>? timings,
    this.sttJob,
  }) : timings = timings ?? {},
       llmSkipped = llmSkipped ?? [],
       segments = segments ?? [],
       speakerNames = speakerNames ?? {},
       terms = terms ?? [],
       speakerGuesses = speakerGuesses ?? {},
       doubts = doubts ?? [],
       speakerVoice = speakerVoice ?? {},
       speakerPrints = speakerPrints ?? {},
       micGaps = micGaps ?? [],
       liveGaps = liveGaps ?? [];

  final String id;
  String title;
  final DateTime createdAt;

  /// File name of the audio inside the meeting folder.
  final String audioFile;
  int durationSec;
  MeetingStatus status;
  String? error;
  List<Segment> segments;

  /// Maps raw speaker labels to names the user typed.
  Map<String, String> speakerNames;

  /// Names and terms the term pass found in this meeting.
  List<String> terms;

  /// Names the app guessed for speaker labels; shown as suggestions only.
  Map<String, String> speakerGuesses;

  /// Lines that may be misheard, found after transcription.
  List<Doubt> doubts;

  /// Speaker labels the app recognised by voice: label -> saved person.
  Map<String, VoiceMatch> speakerVoice;

  /// Voice print of each speaker label in this meeting, kept so a speaker
  /// can be saved to a person's profile without decoding the audio again.
  Map<String, List<double>> speakerPrints;

  /// Stretches where the microphone delivered no sound while recording.
  List<MicGap> micGaps;

  /// Provider that transcribed this meeting live while it was recorded.
  String? liveStt;

  /// The live transcript still needs its finishing pass: the parts live
  /// transcription missed ([liveGaps]) and, without live speaker labels,
  /// grouping the lines by voice.
  bool livePending;

  /// Parts of the recording live transcription did not cover.
  List<MicGap> liveGaps;

  /// Structured analysis returned by the language model (see prompts.dart).
  Map<String, dynamic>? analysis;
  String? sttProvider;
  String? llmProvider;

  /// Analysis providers that failed before [llmProvider] wrote the report.
  List<String> llmSkipped;

  /// quick, deep or expert: the mode of the latest analysis.
  String? analysisMode;

  /// The transcript was changed after the latest analysis, so the report may
  /// not match it until the analysis is run again.
  bool analysisStale;

  /// How long each processing step took the last time, in milliseconds
  /// (upload/transcribe, voices, terms, summary, logic, timeline, total).
  Map<String, int> timings;

  /// A transcription job still running at the provider, saved as soon as it
  /// is submitted ({provider, id}), so a run cut off by the app being closed
  /// picks up the same job instead of uploading and paying again.
  Map<String, String>? sttJob;

  String speakerName(String raw) => speakerNames[raw] ?? raw;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'createdAt': createdAt.toIso8601String(),
    'audioFile': audioFile,
    'durationSec': durationSec,
    'status': status.name,
    'error': error,
    'segments': segments.map((s) => s.toJson()).toList(),
    'speakerNames': speakerNames,
    'terms': terms,
    'speakerGuesses': speakerGuesses,
    'doubts': doubts.map((d) => d.toJson()).toList(),
    if (speakerVoice.isNotEmpty)
      'speakerVoice': speakerVoice.map((k, v) => MapEntry(k, v.toJson())),
    if (speakerPrints.isNotEmpty) 'speakerPrints': speakerPrints,
    if (micGaps.isNotEmpty) 'micGaps': micGaps.map((g) => g.toJson()).toList(),
    if (liveStt != null) 'liveStt': liveStt,
    if (livePending) 'livePending': true,
    if (liveGaps.isNotEmpty)
      'liveGaps': liveGaps.map((g) => g.toJson()).toList(),
    'analysis': analysis,
    'sttProvider': sttProvider,
    'llmProvider': llmProvider,
    if (llmSkipped.isNotEmpty) 'llmSkipped': llmSkipped,
    'analysisMode': analysisMode,
    if (analysisStale) 'stale': true,
    if (timings.isNotEmpty) 'timings': timings,
    if (sttJob != null) 'sttJob': sttJob,
  };

  factory Meeting.fromJson(Map<String, dynamic> j) => Meeting(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    createdAt: DateTime.parse(j['createdAt'] as String),
    audioFile: j['audioFile'] as String? ?? 'audio.m4a',
    durationSec: (j['durationSec'] as num?)?.toInt() ?? 0,
    status: MeetingStatus.values.firstWhere(
      (s) => s.name == j['status'],
      orElse: () => MeetingStatus.recorded,
    ),
    error: j['error'] as String?,
    segments: ((j['segments'] as List?) ?? [])
        .map((e) => Segment.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
    speakerNames: Map<String, String>.from(
      (j['speakerNames'] as Map?)?.map((k, v) => MapEntry('$k', '$v')) ?? {},
    ),
    terms: ((j['terms'] as List?) ?? []).map((e) => '$e').toList(),
    speakerGuesses: Map<String, String>.from(
      (j['speakerGuesses'] as Map?)?.map((k, v) => MapEntry('$k', '$v')) ?? {},
    ),
    doubts: [
      for (final d in (j['doubts'] as List?) ?? const [])
        if (d is Map) Doubt.fromJson(Map<String, dynamic>.from(d)),
    ],
    speakerVoice: {
      for (final e in ((j['speakerVoice'] as Map?) ?? const {}).entries)
        if (e.value is Map)
          '${e.key}': VoiceMatch.fromJson(Map<String, dynamic>.from(e.value)),
    },
    speakerPrints: {
      for (final e in ((j['speakerPrints'] as Map?) ?? const {}).entries)
        if (e.value is List)
          '${e.key}': [for (final x in e.value as List) (x as num).toDouble()],
    },
    micGaps: [
      for (final g in (j['micGaps'] as List?) ?? const [])
        if (g is Map) MicGap.fromJson(Map<String, dynamic>.from(g)),
    ],
    liveStt: j['liveStt'] as String?,
    livePending: j['livePending'] == true,
    liveGaps: [
      for (final g in (j['liveGaps'] as List?) ?? const [])
        if (g is Map) MicGap.fromJson(Map<String, dynamic>.from(g)),
    ],
    analysis: j['analysis'] == null
        ? null
        : Map<String, dynamic>.from(j['analysis'] as Map),
    sttProvider: j['sttProvider'] as String?,
    llmProvider: j['llmProvider'] as String?,
    llmSkipped: (j['llmSkipped'] as List?)?.cast<String>(),
    analysisMode: j['analysisMode'] as String?,
    analysisStale: j['stale'] == true,
    timings: {
      for (final e in ((j['timings'] as Map?) ?? const {}).entries)
        if (e.value is num) '${e.key}': (e.value as num).toInt(),
    },
    sttJob: j['sttJob'] is Map
        ? (j['sttJob'] as Map).map((k, v) => MapEntry('$k', '$v'))
        : null,
  );
}

/// Formats seconds as M:SS or H:MM:SS.
String fmtTime(num seconds) {
  final s = seconds.round();
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '$m:${two(sec)}';
}

/// Parses "H:MM:SS", "MM:SS", "SS" or a number into seconds.
double? parseTime(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  final str = '$v'.trim();
  if (str.isEmpty) return null;
  final asNum = double.tryParse(str);
  if (asNum != null) return asNum;
  final parts = str.split(':').map((p) => double.tryParse(p.trim())).toList();
  if (parts.any((p) => p == null)) return null;
  double total = 0;
  for (final p in parts) {
    total = total * 60 + p!;
  }
  return total;
}
