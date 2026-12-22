import 'dart:math' as math;

import '../models.dart';

/// Why a choice was suggested before recording.
enum HabitReason {
  /// Past meetings linked to the same calendar event used it.
  calendar,

  /// Meetings at about this time on this weekday used it.
  timeSlot,

  /// Used most, the latest meetings counting more.
  usual,

  /// No history yet: the value from Settings.
  setting,
}

/// One suggested value and why.
class Suggested<T> {
  const Suggested(this.value, this.reason);
  final T value;
  final HabitReason reason;
}

/// What a recording is set up with before it starts.
class RecordSetup {
  RecordSetup({
    this.title = '',
    required this.meetingType,
    required this.meetingLang,
    required this.outputLang,
    required this.source,
    this.projectId,
    this.calendarEvent,
    this.prep,
    this.prepId,
    this.consentAt,
    this.micMode,
  });

  /// Typed or suggested title; empty lets the app name the meeting.
  String title;
  String meetingType;
  String meetingLang;
  String outputLang;

  /// mic, system or both.
  String source;

  /// Project to file the meeting into (null: none).
  String? projectId;

  /// Calendar event the meeting is about to be recorded in, if known.
  String? calendarEvent;

  /// What the user prepared for the meeting (parties, agenda...), if any.
  MeetingPrep? prep;

  /// Saved preparation (scheduled meeting) this recording comes from;
  /// marked used once the recording starts.
  String? prepId;

  /// When the user confirmed that everyone agreed to be recorded.
  DateTime? consentAt;

  /// Microphone mode for this recording only (auto, room, far, near);
  /// null uses the one chosen in Settings.
  String? micMode;
}

/// A past meeting as far as habits go.
class PastRecording {
  const PastRecording({
    required this.at,
    this.title = '',
    this.meetingType,
    this.meetingLang,
    this.outputLang,
    this.source,
    this.projectId,
    this.calendarEvent,
  });

  factory PastRecording.of(Meeting m, {String? projectId}) => PastRecording(
    at: m.createdAt,
    title: m.title,
    meetingType: m.meetingType,
    meetingLang: m.meetingLang,
    outputLang: m.outputLang,
    source: m.soundSource,
    projectId: projectId,
    calendarEvent: m.calendarEvent,
  );

  final DateTime at;
  final String title;
  final String? meetingType;
  final String? meetingLang;
  final String? outputLang;
  final String? source;
  final String? projectId;
  final String? calendarEvent;
}

/// Suggestions for a new recording.
class RecordSuggestion {
  RecordSuggestion({
    required this.meetingType,
    required this.meetingLang,
    required this.outputLang,
    required this.source,
    required this.project,
    this.title,
  });

  final Suggested<String> meetingType;
  final Suggested<String> meetingLang;
  final Suggested<String> outputLang;
  final Suggested<String> source;

  /// Suggested project; its value is null for "no project".
  final Suggested<String?> project;

  /// A title worth filling in (calendar event or a recurring meeting).
  final Suggested<String>? title;

  RecordSetup toSetup({String? calendarEvent}) => RecordSetup(
    title: title?.value ?? '',
    meetingType: meetingType.value,
    meetingLang: meetingLang.value,
    outputLang: outputLang.value,
    source: source.value,
    projectId: project.value,
    calendarEvent: calendarEvent,
  );
}

/// Default values (from Settings) used for anything history cannot tell.
class RecordDefaults {
  const RecordDefaults({
    required this.meetingType,
    required this.meetingLang,
    required this.outputLang,
    required this.source,
    this.projectId,
    this.typeAt,
    this.langAt,
    this.outAt,
    this.sourceAt,
  });
  final String meetingType;
  final String meetingLang;
  final String outputLang;
  final String source;

  /// When each was picked in Settings, if known. Meetings recorded before
  /// that say nothing about it any more: the newer choice wins.
  final DateTime? typeAt, langAt, outAt, sourceAt;

  /// The project shown on the home screen.
  final String? projectId;
}

/// How much one past meeting counts: newer counts more (halves every
/// [halfLifeDays]), and a meeting at about the same time on the same weekday
/// or in the same calendar event counts several times more.
({double weight, bool slot, bool event}) _weigh(
  PastRecording p,
  DateTime now,
  String? event,
) {
  const halfLifeDays = 30.0;
  final ageDays = math.max(0, now.difference(p.at).inMinutes) / 1440;
  var w = math.pow(.5, ageDays / halfLifeDays).toDouble();
  final minutes = (p.at.hour * 60 + p.at.minute - now.hour * 60 - now.minute)
      .abs();
  final slot = p.at.weekday == now.weekday && minutes <= 75;
  if (slot) w *= 4;
  final ev =
      event != null &&
      event.isNotEmpty &&
      (_same(p.calendarEvent, event) || _same(p.title, event));
  if (ev) w *= 20;
  return (weight: w, slot: slot, event: ev);
}

bool _same(String? a, String b) =>
    a != null && a.trim().toLowerCase() == b.trim().toLowerCase();

/// The value with the most weight among [history], or [fallback].
Suggested<T> _pick<T>(
  List<PastRecording> history,
  DateTime now,
  String? event,
  T? Function(PastRecording) field,
  T fallback, {
  bool Function(T)? valid,
  DateTime? since,
}) {
  final total = <T, double>{}, bySlot = <T, double>{}, byEvent = <T, double>{};
  for (final p in history) {
    if (since != null && p.at.isBefore(since)) continue;
    final v = field(p);
    if (v == null || (valid != null && !valid(v))) continue;
    final w = _weigh(p, now, event);
    total[v] = (total[v] ?? 0) + w.weight;
    if (w.slot) bySlot[v] = (bySlot[v] ?? 0) + w.weight;
    if (w.event) byEvent[v] = (byEvent[v] ?? 0) + w.weight;
  }
  if (total.isEmpty) return Suggested(fallback, HabitReason.setting);
  final best = total.entries.reduce((a, b) => b.value > a.value ? b : a);
  final v = best.key;
  final reason = (byEvent[v] ?? 0) * 2 > best.value
      ? HabitReason.calendar
      : (bySlot[v] ?? 0) * 2 > best.value
      ? HabitReason.timeSlot
      : HabitReason.usual;
  return Suggested(v, reason);
}

/// Suggests how to set up a recording starting at [now], from the meetings
/// recorded before ([history]) and the calendar event going on now, if any.
RecordSuggestion suggestRecordSetup({
  required DateTime now,
  required List<PastRecording> history,
  required RecordDefaults defaults,
  String? calendarEvent,
  Set<String>? meetingTypes,
  Set<String>? meetingLangs,
  Set<String>? outputLangs,
  Set<String>? sources,
  Set<String>? projects,
}) {
  final ev = calendarEvent?.trim();
  bool Function(String) within(Set<String>? ok) =>
      (v) => ok == null || ok.contains(v);

  // A project is a choice too when meetings were left out of any project,
  // so "none" is counted with an empty id.
  final project = _pick<String>(
    history,
    now,
    ev,
    (p) => p.projectId ?? '',
    defaults.projectId ?? '',
    valid: (v) => v.isEmpty || projects == null || projects.contains(v),
  );
  // The project picked on the home screen wins over a habit: the user is
  // looking at it, so the new meeting most likely belongs there.
  final projectPick = defaults.projectId != null
      ? Suggested<String?>(defaults.projectId, HabitReason.setting)
      : Suggested<String?>(
          project.value.isEmpty ? null : project.value,
          project.reason,
        );

  return RecordSuggestion(
    meetingType: _pick(
      history,
      now,
      ev,
      (p) => p.meetingType,
      defaults.meetingType,
      valid: within(meetingTypes),
      since: defaults.typeAt,
    ),
    meetingLang: _pick(
      history,
      now,
      ev,
      (p) => p.meetingLang,
      defaults.meetingLang,
      valid: within(meetingLangs),
      since: defaults.langAt,
    ),
    outputLang: _pick(
      history,
      now,
      ev,
      (p) => p.outputLang,
      defaults.outputLang,
      valid: within(outputLangs),
      since: defaults.outAt,
    ),
    source: _pick(
      history,
      now,
      ev,
      (p) => p.source,
      defaults.source,
      valid: within(sources),
      since: defaults.sourceAt,
    ),
    project: projectPick,
    title: _title(history, now, ev),
  );
}

/// The calendar event's name, or the name the user gave a meeting that
/// recurs at this time of the week (typed at least twice in this slot).
Suggested<String>? _title(
  List<PastRecording> history,
  DateTime now,
  String? event,
) {
  if (event != null && event.isNotEmpty) {
    return Suggested(event, HabitReason.calendar);
  }
  final count = <String, int>{};
  for (final p in history) {
    final title = p.title.trim();
    // Titles starting with '#' were made up by the app.
    if (title.isEmpty || title.startsWith('#')) continue;
    if (!_weigh(p, now, null).slot) continue;
    if (now.difference(p.at).inDays > 120) continue;
    count[title] = (count[title] ?? 0) + 1;
  }
  if (count.isEmpty) return null;
  final best = count.entries.reduce((a, b) => b.value > a.value ? b : a);
  return best.value >= 2 ? Suggested(best.key, HabitReason.timeSlot) : null;
}
