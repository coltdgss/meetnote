import '../settings.dart';
import 'record_habits.dart';

/// A recording setup the user saved under a name, shown as a card before
/// recording: one tap brings every choice back. The sound source is not part
/// of it: every recording starts with both (see startSource).
class RecordPreset {
  const RecordPreset({
    required this.id,
    required this.name,
    required this.meetingType,
    required this.meetingLang,
    required this.outputLang,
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
    micMode: micMode,
    projectId: setup.projectId,
  );

  factory RecordPreset.fromJson(Map<String, dynamic> j) => RecordPreset(
    id: j['id'] as String,
    name: j['name'] as String,
    meetingType: j['type'] as String,
    meetingLang: j['lang'] as String,
    outputLang: j['out'] as String,
    micMode: savedMicMode(j['mic'] as String),
    projectId: j['project'] as String?,
  );

  final String id;
  final String name;
  final String meetingType;
  final String meetingLang;
  final String outputLang;
  final String micMode;

  /// Null when the set does not say; the meeting then goes where it would
  /// have gone without it.
  final String? projectId;

  RecordPreset copyWith({
    String? name,
    String? meetingType,
    String? meetingLang,
    String? outputLang,
    String? micMode,
  }) => RecordPreset(
    id: id,
    name: name ?? this.name,
    meetingType: meetingType ?? this.meetingType,
    meetingLang: meetingLang ?? this.meetingLang,
    outputLang: outputLang ?? this.outputLang,
    micMode: micMode ?? this.micMode,
    projectId: projectId,
  );

  /// This set with [projectId], or with none.
  RecordPreset inProject(String? projectId) => RecordPreset(
    id: id,
    name: name,
    meetingType: meetingType,
    meetingLang: meetingLang,
    outputLang: outputLang,
    micMode: micMode,
    projectId: projectId,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'type': meetingType,
    'lang': meetingLang,
    'out': outputLang,
    'mic': micMode,
    if (projectId != null) 'project': projectId,
  };

  /// Puts every choice into [setup]. A deleted project is left as it was.
  void applyTo(RecordSetup setup, {required Set<String> projects}) {
    setup
      ..meetingType = meetingType
      ..meetingLang = meetingLang
      ..outputLang = outputLang
      ..micMode = micMode;
    if (projects.contains(projectId)) setup.projectId = projectId;
  }

  /// Whether [setup] is what [applyTo] gives. [micMode] is the mode
  /// [setup] records with.
  bool matches(
    RecordSetup setup, {
    required String micMode,
    required Set<String> projects,
  }) =>
      setup.meetingType == meetingType &&
      setup.meetingLang == meetingLang &&
      setup.outputLang == outputLang &&
      micMode == this.micMode &&
      (setup.projectId == projectId || !projects.contains(projectId));
}
