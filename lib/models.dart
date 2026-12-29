/// Data model for one recorded meeting.
library;

import 'languages.dart';
import 'prep.dart';

export 'prep.dart';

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
    this.translation,
    this.lang,
    this.translationDoubt = false,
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

  /// The line in another language, from live translation. Null when there
  /// is none.
  final String? translation;

  /// Language this line was spoken in, when known.
  final String? lang;

  /// Whether [translation] may have drifted from what was said: a number or
  /// term is missing, or translating it back gives something else.
  final bool translationDoubt;

  /// A copy with some fields changed.
  Segment copyWith({String? speaker, String? text}) => Segment(
    speaker: speaker ?? this.speaker,
    text: text ?? this.text,
    start: start,
    end: end,
    original: original,
    confidence: confidence,
    unsure: unsure,
    translation: translation,
    lang: lang,
    translationDoubt: translationDoubt,
  );

  /// A copy said by another speaker label.
  Segment withSpeaker(String label) => copyWith(speaker: label);

  /// A copy with its translation; null takes the translation away.
  Segment withTranslation(String? text, {String? lang, bool doubt = false}) =>
      Segment(
        speaker: speaker,
        text: this.text,
        start: start,
        end: end,
        original: original,
        confidence: confidence,
        unsure: unsure,
        translation: text,
        lang: lang ?? this.lang,
        translationDoubt: text != null && doubt,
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
    translation: translation,
    lang: lang,
    // Translated from the old text.
    translationDoubt: translation != null,
  );

  Map<String, dynamic> toJson() => {
    'speaker': speaker,
    'text': text,
    'start': start,
    'end': end,
    if (original != null) 'original': original,
    if (confidence != null) 'conf': confidence,
    if (unsure.isNotEmpty) 'unsure': unsure,
    if (translation != null) 'tr': translation,
    if (lang != null) 'lang': lang,
    if (translationDoubt) 'trDoubt': true,
  };

  factory Segment.fromJson(Map<String, dynamic> j) => Segment(
    speaker: '${j['speaker'] ?? '?'}',
    text: '${j['text'] ?? ''}',
    start: (j['start'] as num?)?.toDouble() ?? 0,
    end: (j['end'] as num?)?.toDouble() ?? 0,
    original: j['original'] as String?,
    confidence: (j['conf'] as num?)?.toDouble(),
    unsure: [for (final w in (j['unsure'] as List?) ?? const []) '$w'],
    translation: j['tr'] as String?,
    lang: j['lang'] as String?,
    translationDoubt: j['trDoubt'] == true,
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
/// What the app learned from one stretch of a meeting while it was still
/// being recorded: terms, likely mishearings, names and short notes. Times
/// are seconds in the recording, so they survive later changes to the line
/// order or speaker labels.
class LiveChunk {
  LiveChunk({
    required this.start,
    required this.end,
    this.notes = '',
    List<LiveTopic>? topics,
    List<String>? terms,
    List<LiveFix>? fixes,
    List<LiveName>? names,
    Map<String, String>? meanings,
  }) : topics = topics ?? [],
       terms = terms ?? [],
       fixes = fixes ?? [],
       names = names ?? [],
       meanings = meanings ?? {};

  final double start;
  final double end;

  /// 2-4 sentences on what this stretch discussed.
  final String notes;
  final List<LiveTopic> topics;
  final List<String> terms;
  final List<LiveFix> fixes;
  final List<LiveName> names;

  /// Term -> "【reading】 meaning", as the term pass gives them.
  final Map<String, String> meanings;

  Map<String, dynamic> toJson() => {
    'start': start,
    'end': end,
    if (notes.isNotEmpty) 'notes': notes,
    if (topics.isNotEmpty) 'topics': [for (final x in topics) x.toJson()],
    if (terms.isNotEmpty) 'terms': terms,
    if (fixes.isNotEmpty) 'fixes': [for (final x in fixes) x.toJson()],
    if (names.isNotEmpty) 'names': [for (final x in names) x.toJson()],
    if (meanings.isNotEmpty) 'meanings': meanings,
  };

  factory LiveChunk.fromJson(Map<String, dynamic> j) {
    List<Map<String, dynamic>> maps(Object? v) => [
      for (final x in (v is List ? v : const []))
        if (x is Map) Map<String, dynamic>.from(x),
    ];
    double n(Object? v) => (v as num?)?.toDouble() ?? 0;
    return LiveChunk(
      start: n(j['start']),
      end: n(j['end']),
      notes: '${j['notes'] ?? ''}',
      topics: [for (final x in maps(j['topics'])) LiveTopic.fromJson(x)],
      terms: [for (final x in (j['terms'] as List?) ?? const []) '$x'],
      fixes: [for (final x in maps(j['fixes'])) LiveFix.fromJson(x)],
      names: [for (final x in maps(j['names'])) LiveName.fromJson(x)],
      meanings: {
        for (final e in ((j['meanings'] as Map?) ?? const {}).entries)
          '${e.key}': '${e.value}',
      },
    );
  }
}

/// One topic of a stretch of a meeting, with its time in the recording.
class LiveTopic {
  LiveTopic({
    required this.start,
    required this.end,
    required this.topic,
    this.summary = '',
  });
  final double start;
  final double end;
  final String topic;
  final String summary;

  Map<String, dynamic> toJson() => {
    'start': start,
    'end': end,
    'topic': topic,
    if (summary.isNotEmpty) 'summary': summary,
  };

  factory LiveTopic.fromJson(Map<String, dynamic> j) => LiveTopic(
    start: (j['start'] as num?)?.toDouble() ?? 0,
    end: (j['end'] as num?)?.toDouble() ?? 0,
    topic: '${j['topic'] ?? ''}',
    summary: '${j['summary'] ?? ''}',
  );
}

/// A likely mishearing in the line spoken at [time].
class LiveFix {
  LiveFix({required this.time, required this.wrong, required this.right});
  final double time;
  final String wrong;
  final String right;

  Map<String, dynamic> toJson() => {
    'time': time,
    'wrong': wrong,
    'right': right,
  };

  factory LiveFix.fromJson(Map<String, dynamic> j) => LiveFix(
    time: (j['time'] as num?)?.toDouble() ?? 0,
    wrong: '${j['wrong'] ?? ''}',
    right: '${j['right'] ?? ''}',
  );
}

/// The name of whoever spoke the line at [time].
class LiveName {
  LiveName({required this.time, required this.name});
  final double time;
  final String name;

  Map<String, dynamic> toJson() => {'time': time, 'name': name};

  factory LiveName.fromJson(Map<String, dynamic> j) => LiveName(
    time: (j['time'] as num?)?.toDouble() ?? 0,
    name: '${j['name'] ?? ''}',
  );
}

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

/// The spoken language was switched while recording: from [at] seconds
/// on, people spoke [lang].
class LangSwitch {
  const LangSwitch({required this.at, required this.lang});

  final double at;
  final String lang;

  Map<String, dynamic> toJson() => {'at': at, 'lang': lang};

  factory LangSwitch.fromJson(Map j) => LangSwitch(
    at: (j['at'] as num?)?.toDouble() ?? 0,
    lang: '${j['lang'] ?? 'auto'}',
  );
}

/// Someone invited to the meeting, from its calendar event.
class Attendee {
  const Attendee({this.name = '', this.email = ''});
  final String name;
  final String email;

  /// The name, or the part of the address before @.
  String get label => name.isNotEmpty ? name : email.split('@').first;

  Map<String, dynamic> toJson() => {
    if (name.isNotEmpty) 'name': name,
    if (email.isNotEmpty) 'email': email,
  };

  factory Attendee.fromJson(Map j) =>
      Attendee(name: '${j['name'] ?? ''}', email: '${j['email'] ?? ''}');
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
    Map<String, String>? speakerSide,
    List<Doubt>? doubts,
    Map<String, VoiceMatch>? speakerVoice,
    Map<String, List<double>>? speakerPrints,
    List<MicGap>? micGaps,
    List<MicGap>? liveGaps,
    List<MicGap>? deviceSpans,
    List<LiveChunk>? liveChunks,
    this.liveStt,
    this.livePending = false,
    this.heardAgain = false,
    this.translatedOnPc = false,
    this.translatedByAi = false,
    this.translatedLive = false,
    this.translatedOffline = false,
    this.analysis,
    this.sttProvider,
    this.llmProvider,
    List<String>? llmSkipped,
    this.analysisMode,
    this.meetingType,
    this.outputLang,
    this.meetingLang,
    List<LangSwitch>? langSwitches,
    this.soundSource,
    List<Attendee>? attendees,
    this.calendarEvent,
    this.prep,
    this.consentAt,
    this.analysisStale = false,
    Map<String, int>? timings,
    this.sttJob,
    this.transcriptPending = false,
    this.toConfirm = false,
    this.otherLangDismissed = false,
    this.voiced,
    this.autoTitle,
  }) : attendees = attendees ?? [],
       timings = timings ?? {},
       llmSkipped = llmSkipped ?? [],
       segments = segments ?? [],
       speakerNames = speakerNames ?? {},
       terms = terms ?? [],
       speakerGuesses = speakerGuesses ?? {},
       speakerSide = speakerSide ?? {},
       doubts = doubts ?? [],
       speakerVoice = speakerVoice ?? {},
       speakerPrints = speakerPrints ?? {},
       micGaps = micGaps ?? [],
       liveGaps = liveGaps ?? [],
       deviceSpans = deviceSpans ?? [],
       liveChunks = liveChunks ?? [],
       langSwitches = langSwitches ?? [];

  final String id;
  String title;

  /// The last name the app made by itself (see auto_name.dart); [title] is
  /// still that name when it is this with '# ' in front.
  String? autoTitle;
  final DateTime createdAt;

  /// File name of the audio inside the meeting folder.
  String audioFile;
  int durationSec;
  MeetingStatus status;
  String? error;
  List<Segment> segments;

  /// Processed, and the quick questions about it (who spoke, which word is
  /// right) were not gone through yet. See confirmQuestions.
  bool toConfirm;

  /// The user put away the hint that another language was spoken (see
  /// otherSpeech); a new transcript asks again.
  bool otherLangDismissed;

  /// Maps raw speaker labels to names the user typed.
  Map<String, String> speakerNames;

  /// Names and terms the term pass found in this meeting.
  List<String> terms;

  /// Names the app guessed for speaker labels; shown as suggestions only.
  Map<String, String> speakerGuesses;

  /// Where each speaker label was heard when the microphone and the device's
  /// sound were both recorded: me (the one person at the microphone), room
  /// (one of several there) or remote (in the call). See labelBySide.
  Map<String, String> speakerSide;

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

  /// A better pack was given its try at the whole recording after live
  /// transcription. Set before it starts, so that a phone that runs out of
  /// memory over it does not try again and again.
  bool heardAgain;

  /// Whether the translations were made by the model on a PC, not Google.
  bool translatedOnPc;

  /// Whether they were made by an online AI.
  bool translatedByAi;

  /// Whether live transcription translated as it heard, which costs more.
  bool translatedLive;

  /// Whether the device translated some lines while there was no network.
  bool translatedOffline;

  /// Parts of the recording live transcription did not cover.
  List<MicGap> liveGaps;

  /// Parts heard on the device while the live service could not be reached.
  /// Their lines are used as they are, unless the user asks otherwise.
  List<MicGap> deviceSpans;

  /// Notes the app made while the meeting was recorded, oldest first.
  List<LiveChunk> liveChunks;

  /// Stretches of the recording (seconds) loud enough to hold speech,
  /// measured while recording. Null when not known (imported files and
  /// meetings recorded before this was kept); empty when all was silent.
  List<(double, double)>? voiced;

  /// Structured analysis returned by the language model (see prompts.dart).
  Map<String, dynamic>? analysis;
  String? sttProvider;
  String? llmProvider;

  /// Analysis providers that failed before [llmProvider] wrote the report.
  List<String> llmSkipped;

  /// quick, deep or expert: the mode of the latest analysis.
  String? analysisMode;

  /// Kind of meeting (summary template, see meetingTypes in prompts.dart)
  /// chosen for this meeting; null uses the default from Settings.
  String? meetingType;

  /// Language of this meeting's report, chosen when analysing it again;
  /// null uses the setting.
  String? outputLang;

  /// Spoken language of this meeting, chosen before recording; null uses
  /// the setting.
  String? meetingLang;

  /// Switches of the spoken language made while recording, in time order;
  /// [meetingLang] is the language the recording started in.
  List<LangSwitch> langSwitches;

  /// Spoken language at [sec] seconds into the recording.
  String? langAt(double sec) {
    var lang = meetingLang;
    for (final s in langSwitches) {
      if (s.at > sec) break;
      lang = s.lang;
    }
    return lang;
  }

  /// Language for transcribing the whole recording at once: with more than
  /// one language spoken, the mix of all of them (auto when one is auto).
  String? get wholeLang {
    final all = {meetingLang, for (final s in langSwitches) s.lang};
    if (all.length <= 1) return meetingLang;
    if (all.any((l) => spokenParts(l).isEmpty)) return 'auto';
    return mixCode([for (final l in all) ...spokenParts(l)]);
  }

  /// Sets one spoken language for the whole meeting.
  void setMeetingLang(String lang) {
    meetingLang = lang;
    langSwitches = [];
  }

  /// Sound recorded (mic, system or both), kept so the next recording can
  /// suggest the same; null for imported files and older meetings.
  String? soundSource;

  /// People invited to the meeting, from its calendar event.
  List<Attendee> attendees;

  /// Name of the calendar event the meeting was linked to: null when the
  /// calendar was not looked at yet, '' when no event matched.
  String? calendarEvent;

  /// What the user set up before the meeting (parties, agenda, goal...).
  MeetingPrep? prep;

  /// When the user confirmed, before recording, that everyone agreed to be
  /// recorded. Null for imported files and older meetings.
  DateTime? consentAt;

  /// The transcript was changed after the latest analysis, so the report may
  /// not match it until the analysis is run again.
  bool analysisStale;

  /// How long each processing step took the last time, in milliseconds
  /// (upload/transcribe, voices, terms, summary, logic, timeline, total).
  Map<String, int> timings;

  /// A transcription job still running at the provider, saved as soon as it
  /// is submitted ({provider, id, lang}), so a run cut off by the app being closed
  /// picks up the same job instead of uploading and paying again.
  Map<String, String>? sttJob;

  /// Transcribing (again) was asked for and has not finished yet, so
  /// [segments] may still hold the transcript it was to replace.
  bool transcriptPending;

  /// Whether trying again after a failure starts with the transcript.
  bool get needsTranscript => transcriptPending || segments.isEmpty;

  /// Takes every changeable field of [o] (a copy of this meeting), so an
  /// object others hold (see MeetingStore.hold) changes in place.
  void assignFrom(Meeting o) {
    title = o.title;
    autoTitle = o.autoTitle;
    audioFile = o.audioFile;
    durationSec = o.durationSec;
    status = o.status;
    error = o.error;
    segments = o.segments;
    speakerNames = o.speakerNames;
    terms = o.terms;
    speakerGuesses = o.speakerGuesses;
    speakerSide = o.speakerSide;
    doubts = o.doubts;
    speakerVoice = o.speakerVoice;
    speakerPrints = o.speakerPrints;
    micGaps = o.micGaps;
    liveStt = o.liveStt;
    livePending = o.livePending;
    heardAgain = o.heardAgain;
    translatedOnPc = o.translatedOnPc;
    translatedByAi = o.translatedByAi;
    translatedLive = o.translatedLive;
    translatedOffline = o.translatedOffline;
    deviceSpans = o.deviceSpans;
    liveGaps = o.liveGaps;
    liveChunks = o.liveChunks;
    voiced = o.voiced;
    analysis = o.analysis;
    sttProvider = o.sttProvider;
    llmProvider = o.llmProvider;
    llmSkipped = o.llmSkipped;
    analysisMode = o.analysisMode;
    meetingType = o.meetingType;
    outputLang = o.outputLang;
    meetingLang = o.meetingLang;
    langSwitches = o.langSwitches;
    soundSource = o.soundSource;
    attendees = o.attendees;
    calendarEvent = o.calendarEvent;
    prep = o.prep;
    consentAt = o.consentAt;
    analysisStale = o.analysisStale;
    timings = o.timings;
    sttJob = o.sttJob;
    transcriptPending = o.transcriptPending;
    toConfirm = o.toConfirm;
    otherLangDismissed = o.otherLangDismissed;
  }

  String speakerName(String raw) => speakerNames[raw] ?? raw;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    if (autoTitle != null) 'autoTitle': autoTitle,
    'createdAt': createdAt.toIso8601String(),
    'audioFile': audioFile,
    'durationSec': durationSec,
    'status': status.name,
    'error': error,
    'segments': segments.map((s) => s.toJson()).toList(),
    'speakerNames': speakerNames,
    'terms': terms,
    'speakerGuesses': speakerGuesses,
    if (speakerSide.isNotEmpty) 'speakerSide': speakerSide,
    'doubts': doubts.map((d) => d.toJson()).toList(),
    if (speakerVoice.isNotEmpty)
      'speakerVoice': speakerVoice.map((k, v) => MapEntry(k, v.toJson())),
    if (speakerPrints.isNotEmpty) 'speakerPrints': speakerPrints,
    if (micGaps.isNotEmpty) 'micGaps': micGaps.map((g) => g.toJson()).toList(),
    if (liveStt != null) 'liveStt': liveStt,
    if (livePending) 'livePending': true,
    if (heardAgain) 'heardAgain': true,
    if (translatedOnPc) 'translatedOnPc': true,
    if (translatedByAi) 'translatedByAi': true,
    if (translatedLive) 'translatedLive': true,
    if (translatedOffline) 'translatedOffline': true,
    if (deviceSpans.isNotEmpty)
      'deviceSpans': deviceSpans.map((g) => g.toJson()).toList(),
    if (liveGaps.isNotEmpty)
      'liveGaps': liveGaps.map((g) => g.toJson()).toList(),
    if (liveChunks.isNotEmpty)
      'liveChunks': [for (final c in liveChunks) c.toJson()],
    'analysis': analysis,
    'sttProvider': sttProvider,
    'llmProvider': llmProvider,
    if (llmSkipped.isNotEmpty) 'llmSkipped': llmSkipped,
    'analysisMode': analysisMode,
    if (meetingType != null) 'meetingType': meetingType,
    if (outputLang != null) 'outputLang': outputLang,
    if (meetingLang != null) 'meetingLang': meetingLang,
    if (langSwitches.isNotEmpty)
      'langSwitches': [for (final l in langSwitches) l.toJson()],
    if (soundSource != null) 'soundSource': soundSource,
    if (attendees.isNotEmpty)
      'attendees': [for (final a in attendees) a.toJson()],
    if (calendarEvent != null) 'calendarEvent': calendarEvent,
    if (prep case final p? when !p.isEmpty) 'prep': p.toJson(),
    if (consentAt != null) 'consentAt': consentAt!.toIso8601String(),
    if (analysisStale) 'stale': true,
    if (timings.isNotEmpty) 'timings': timings,
    if (sttJob != null) 'sttJob': sttJob,
    if (transcriptPending) 'transcriptPending': true,
    if (toConfirm) 'toConfirm': true,
    if (otherLangDismissed) 'otherLangDismissed': true,
    if (voiced != null)
      'voiced': [
        for (final v in voiced!) [v.$1, v.$2],
      ],
  };

  factory Meeting.fromJson(Map<String, dynamic> j) => Meeting(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    autoTitle: j['autoTitle'] as String?,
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
    speakerSide: Map<String, String>.from(
      (j['speakerSide'] as Map?)?.map((k, v) => MapEntry('$k', '$v')) ?? {},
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
    heardAgain: j['heardAgain'] == true,
    translatedOnPc: j['translatedOnPc'] == true,
    translatedByAi: j['translatedByAi'] == true,
    translatedLive: j['translatedLive'] == true,
    translatedOffline: j['translatedOffline'] == true,
    deviceSpans: [
      for (final g in (j['deviceSpans'] as List?) ?? const [])
        if (g is Map) MicGap.fromJson(Map<String, dynamic>.from(g)),
    ],
    liveGaps: [
      for (final g in (j['liveGaps'] as List?) ?? const [])
        if (g is Map) MicGap.fromJson(Map<String, dynamic>.from(g)),
    ],
    liveChunks: [
      for (final c in (j['liveChunks'] as List?) ?? const [])
        if (c is Map) LiveChunk.fromJson(Map<String, dynamic>.from(c)),
    ],
    analysis: j['analysis'] == null
        ? null
        : Map<String, dynamic>.from(j['analysis'] as Map),
    sttProvider: j['sttProvider'] as String?,
    llmProvider: j['llmProvider'] as String?,
    llmSkipped: (j['llmSkipped'] as List?)?.cast<String>(),
    analysisMode: j['analysisMode'] as String?,
    meetingType: j['meetingType'] as String?,
    outputLang: j['outputLang'] as String?,
    meetingLang: j['meetingLang'] as String?,
    langSwitches: [
      for (final l in (j['langSwitches'] as List?) ?? const [])
        if (l is Map) LangSwitch.fromJson(l),
    ],
    soundSource: j['soundSource'] as String?,
    attendees: [
      for (final a in (j['attendees'] as List?) ?? const [])
        if (a is Map) Attendee.fromJson(a),
    ],
    calendarEvent: j['calendarEvent'] as String?,
    prep: j['prep'] is Map ? MeetingPrep.fromJson(j['prep'] as Map) : null,
    consentAt: DateTime.tryParse('${j['consentAt'] ?? ''}'),
    analysisStale: j['stale'] == true,
    timings: {
      for (final e in ((j['timings'] as Map?) ?? const {}).entries)
        if (e.value is num) '${e.key}': (e.value as num).toInt(),
    },
    transcriptPending: j['transcriptPending'] == true,
    toConfirm: j['toConfirm'] == true,
    otherLangDismissed: j['otherLangDismissed'] == true,
    sttJob: j['sttJob'] is Map
        ? (j['sttJob'] as Map).map((k, v) => MapEntry('$k', '$v'))
        : null,
    voiced: j['voiced'] is List
        ? [
            for (final e in j['voiced'] as List)
              if (e is List && e.length == 2 && e[0] is num && e[1] is num)
                ((e[0] as num).toDouble(), (e[1] as num).toDouble()),
          ]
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
