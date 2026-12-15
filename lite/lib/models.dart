import 'dart:convert';
import 'i18n.dart';

/// One line of transcript: who spoke, when, and what was said.
class Segment {
  Segment({
    required this.start,
    required this.end,
    required this.text,
    this.speaker = 0,
    this.lang = '',
  });

  /// Seconds from the start of the meeting.
  double start;
  double end;
  String text;

  /// 0 when speakers were not told apart, otherwise 1, 2, 3...
  int speaker;

  /// Language this line was transcribed in; empty means the meeting's
  /// language (older transcripts have none).
  String lang;

  Map<String, dynamic> toJson() => {
        'start': start,
        'end': end,
        'text': text,
        'speaker': speaker,
        if (lang.isNotEmpty) 'lang': lang,
      };

  factory Segment.fromJson(Map<String, dynamic> j) => Segment(
        start: (j['start'] as num).toDouble(),
        end: (j['end'] as num).toDouble(),
        text: j['text'] as String? ?? '',
        speaker: j['speaker'] as int? ?? 0,
        lang: j['lang'] as String? ?? '',
      );

  Segment copy() => Segment(
        start: start,
        end: end,
        text: text,
        speaker: speaker,
        lang: lang,
      );
}

/// The language was changed during recording at [at] seconds of audio.
class LangSwitch {
  const LangSwitch(this.at, this.lang);
  final double at;
  final String lang;

  Map<String, dynamic> toJson() => {'at': at, 'lang': lang};
  factory LangSwitch.fromJson(Map<String, dynamic> j) =>
      LangSwitch((j['at'] as num).toDouble(), j['lang'] as String);
}

/// What a meeting folder holds besides its audio and transcript.
class Meeting {
  Meeting({
    required this.id,
    required this.folder,
    required this.name,
    required this.created,
    this.project = '',
    this.language = 'vi',
    this.durationSec = 0,
    this.engine = '',
    Map<int, String>? speakerNames,
    this.speakerCount = 0,
    this.firstLine = '',
    this.status = 'recorded',
    List<LangSwitch>? langSwitches,
    List<String>? extraLanguages,
    this.micMode = '',
    this.micSource = '',
    this.cleanAudio = true,
  })  : speakerNames = speakerNames ?? {},
        langSwitches = langSwitches ?? [],
        extraLanguages = extraLanguages ?? [];

  final String id;

  /// Absolute path of the meeting's folder.
  String folder;
  String name;
  String project;
  final DateTime created;

  /// Language the meeting started in, e.g. vi, ja, en.
  String language;

  /// Changes of language pressed during recording, in time order. Empty for
  /// one-language meetings and for meetings from before this existed.
  List<LangSwitch> langSwitches;

  /// Languages given to single lines afterwards, so file names and exports
  /// list them too.
  List<String> extraLanguages;

  /// Language spoken at [sec] seconds into the meeting.
  String languageAt(double sec) {
    var l = language;
    for (final s in langSwitches) {
      if (s.at <= sec + 0.001) {
        l = s.lang;
      } else {
        break;
      }
    }
    return l;
  }

  /// Every language of the meeting, first one first.
  List<String> get languagesUsed {
    final out = <String>[language];
    for (final l in [for (final s in langSwitches) s.lang, ...extraLanguages]) {
      if (!out.contains(l)) out.add(l);
    }
    return out;
  }

  bool get multiLanguage => languagesUsed.length > 1;

  /// Adds a switch at [sec] unless the language is already [lang] there.
  void switchLanguage(double sec, String lang) {
    if (languageAt(sec) == lang) return;
    langSwitches
      ..removeWhere((s) => s.at >= sec)
      ..add(LangSwitch(sec, lang));
  }

  /// The language of [s], falling back to the meeting's.
  String segLang(Segment s) => s.lang.isNotEmpty ? s.lang : languageAt(s.start);
  double durationSec;

  /// Which engine made the transcript, shown to the user.
  String engine;
  Map<int, String> speakerNames;
  int speakerCount;
  String firstLine;

  /// recorded, transcribing, done, failed.
  String status;

  /// How it was recorded: "near" or "far" ('' for meetings from before),
  /// and the Android source the phone used.
  String micMode;
  String micSource;

  /// Transcribe from a cleaned copy of the sound (noise removed, level
  /// evened). Off: from the sound exactly as recorded. The recording
  /// itself is kept as it was either way.
  bool cleanAudio;

  String speakerLabel(int s) =>
      s == 0 ? '' : (speakerNames[s] ?? t('speaker.n', {'n': s}));

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'project': project,
        'created': created.toIso8601String(),
        'language': language,
        'durationSec': durationSec,
        'engine': engine,
        'speakerNames': {
          for (final e in speakerNames.entries) '${e.key}': e.value,
        },
        'speakerCount': speakerCount,
        'firstLine': firstLine,
        'status': status,
        if (langSwitches.isNotEmpty)
          'langSwitches': [for (final s in langSwitches) s.toJson()],
        if (extraLanguages.isNotEmpty) 'extraLanguages': extraLanguages,
        if (micMode.isNotEmpty) 'micMode': micMode,
        if (micSource.isNotEmpty) 'micSource': micSource,
        'cleanAudio': cleanAudio,
      };

  factory Meeting.fromJson(String folder, Map<String, dynamic> j) => Meeting(
        id: j['id'] as String,
        folder: folder,
        name: j['name'] as String? ?? '',
        project: j['project'] as String? ?? '',
        created: DateTime.parse(j['created'] as String),
        language: j['language'] as String? ?? 'vi',
        durationSec: (j['durationSec'] as num?)?.toDouble() ?? 0,
        engine: j['engine'] as String? ?? '',
        speakerNames: {
          for (final e in ((j['speakerNames'] as Map?) ?? {}).entries)
            int.parse(e.key as String): e.value as String,
        },
        speakerCount: j['speakerCount'] as int? ?? 0,
        firstLine: j['firstLine'] as String? ?? '',
        status: j['status'] as String? ?? 'recorded',
        langSwitches: [
          for (final s in (j['langSwitches'] as List?) ?? const [])
            LangSwitch.fromJson((s as Map).cast<String, dynamic>()),
        ],
        extraLanguages: [
          for (final l in (j['extraLanguages'] as List?) ?? const []) l as String,
        ],
        micMode: j['micMode'] as String? ?? '',
        micSource: j['micSource'] as String? ?? '',
        // Meetings from before cleaning existed keep the old behaviour.
        cleanAudio: j['cleanAudio'] as bool? ?? false,
      );

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());
}

/// For each line, the language to label it with when it differs from the
/// line before; null otherwise. One-language meetings get no labels.
List<String?> langMarks(Meeting m, List<Segment> segs) {
  final used = {m.language, for (final s in segs) m.segLang(s), ...m.languagesUsed};
  if (used.length < 2) return List.filled(segs.length, null);
  String? prev;
  return [
    for (final s in segs)
      () {
        final l = m.segLang(s);
        final mark = l == prev ? null : l;
        prev = l;
        return mark;
      }(),
  ];
}

/// mm:ss or h:mm:ss.
String clock(double sec, {bool millis = false}) {
  final total = sec.isFinite && sec > 0 ? sec : 0.0;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total.toInt() % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  final base = h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  if (!millis) return base;
  final ms = ((total - total.floor()) * 1000).round().clamp(0, 999);
  return '$base.${ms.toString().padLeft(3, '0')}';
}

String sizeLabel(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }
  return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
}

/// Day and time as 15/12/2026 09:30.
String dateLabel(DateTime d) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}
