import 'dart:convert';
import 'i18n.dart';

/// One line of transcript: who spoke, when, and what was said.
class Segment {
  Segment({
    required this.start,
    required this.end,
    required this.text,
    this.speaker = 0,
  });

  /// Seconds from the start of the meeting.
  double start;
  double end;
  String text;

  /// 0 when speakers were not told apart, otherwise 1, 2, 3...
  int speaker;

  Map<String, dynamic> toJson() => {
        'start': start,
        'end': end,
        'text': text,
        'speaker': speaker,
      };

  factory Segment.fromJson(Map<String, dynamic> j) => Segment(
        start: (j['start'] as num).toDouble(),
        end: (j['end'] as num).toDouble(),
        text: j['text'] as String? ?? '',
        speaker: j['speaker'] as int? ?? 0,
      );

  Segment copy() =>
      Segment(start: start, end: end, text: text, speaker: speaker);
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
  }) : speakerNames = speakerNames ?? {};

  final String id;

  /// Absolute path of the meeting's folder.
  String folder;
  String name;
  String project;
  final DateTime created;

  /// Main language code of the meeting, e.g. vi, ja, en.
  String language;
  double durationSec;

  /// Which engine made the transcript, shown to the user.
  String engine;
  Map<int, String> speakerNames;
  int speakerCount;
  String firstLine;

  /// recorded, transcribing, done, failed.
  String status;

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
      );

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());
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
