import 'record_habits.dart';

/// A recording setup the user saved under a name, shown as a card before
/// recording: one tap brings every choice back.
class RecordPreset {
  const RecordPreset({
    required this.id,
    required this.name,
    required this.meetingType,
    required this.meetingLang,
    required this.outputLang,
    required this.source,
    required this.micMode,
    this.projectId,
  });

  /// [setup] saved as [name]. [micMode] is the microphone mode shown, so
  /// the set stays as saved when Settings change later.
  factory RecordPreset.of(
    RecordSetup setup, {
    required String id,
    required String name,
    required String micMode,
  }) => RecordPreset(
    id: id,
    name: name,
    meetingType: setup.meetingType,
    meetingLang: setup.meetingLang,
    outputLang: setup.outputLang,
    source: setup.source,
    micMode: micMode,
    projectId: setup.projectId,
  );

  factory RecordPreset.fromJson(Map<String, dynamic> j) => RecordPreset(
    id: j['id'] as String,
    name: j['name'] as String,
    meetingType: j['type'] as String,
    meetingLang: j['lang'] as String,
    outputLang: j['out'] as String,
    source: j['source'] as String,
    micMode: j['mic'] as String,
    projectId: j['project'] as String?,
  );

  final String id;
  final String name;
  final String meetingType;
  final String meetingLang;
  final String outputLang;
  final String source;
  final String micMode;

  /// Null when the set does not say; the meeting then goes where it would
  /// have gone without it.
  final String? projectId;

  RecordPreset renamed(String name) => RecordPreset(
    id: id,
    name: name,
    meetingType: meetingType,
    meetingLang: meetingLang,
    outputLang: outputLang,
    source: source,
    micMode: micMode,
    projectId: projectId,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'type': meetingType,
    'lang': meetingLang,
    'out': outputLang,
    'source': source,
    'mic': micMode,
    if (projectId != null) 'project': projectId,
  };

  /// Puts every choice into [setup]. A sound source this device cannot
  /// record or a deleted project is left as it was.
  void applyTo(
    RecordSetup setup, {
    required Set<String> sources,
    required Set<String> projects,
  }) {
    setup
      ..meetingType = meetingType
      ..meetingLang = meetingLang
      ..outputLang = outputLang
      ..micMode = micMode;
    if (sources.contains(source)) setup.source = source;
    if (projects.contains(projectId)) setup.projectId = projectId;
  }

  /// Whether [setup] is what [applyTo] gives. [micMode] is the mode
  /// [setup] records with.
  bool matches(
    RecordSetup setup, {
    required String micMode,
    required Set<String> sources,
    required Set<String> projects,
  }) =>
      setup.meetingType == meetingType &&
      setup.meetingLang == meetingLang &&
      setup.outputLang == outputLang &&
      micMode == this.micMode &&
      (setup.source == source || !sources.contains(source)) &&
      (setup.projectId == projectId || !projects.contains(projectId));
}

/// The language to record in when [preset] is filled in without a tap: the
/// home screen's quick switch ([quick], between [a] and [b]) wins when the
/// user turned it to its other language; it cannot show any third one.
String presetLang(RecordPreset preset, String quick, String a, String b) =>
    preset.meetingLang == a || preset.meetingLang == b
    ? quick
    : preset.meetingLang;
