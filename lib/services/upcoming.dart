/// Meetings prepared ahead for a set time (lịch họp đã chuẩn bị): which
/// one is due now, which come next, and the recording choices they carry,
/// so at meeting time the user only opens the app and taps Start.
library;

import '../models.dart';
import 'record_habits.dart';

/// How early before its start a prepared meeting counts as "now".
const dueEarly = Duration(minutes: 30);

/// How long after its planned end it still counts as "now" (it ran late,
/// or the user forgot to start on time).
const dueLate = Duration(minutes: 30);

/// Prepared meetings with a time that are not over and not recorded yet,
/// soonest first, up to [ahead] from [now].
List<MeetingPrep> upcomingPreps(
  Iterable<MeetingPrep> preps,
  DateTime now, {
  Duration ahead = const Duration(days: 14),
}) {
  final out = [
    for (final p in preps)
      if (p.scheduled &&
          !p.used &&
          p.endAt!.add(dueLate).isAfter(now) &&
          p.startAt!.isBefore(now.add(ahead)))
        p,
  ]..sort((a, b) => a.startAt!.compareTo(b.startAt!));
  return out;
}

/// Whether [p] is the meeting to record at [now].
bool isDue(MeetingPrep p, DateTime now) =>
    p.scheduled &&
    !p.used &&
    !now.isBefore(p.startAt!.subtract(dueEarly)) &&
    now.isBefore(p.endAt!.add(dueLate));

/// The prepared meeting to record at [now]: of those due, the one whose
/// start is nearest.
MeetingPrep? duePrep(Iterable<MeetingPrep> preps, DateTime now) {
  MeetingPrep? best;
  for (final p in preps) {
    if (!isDue(p, now)) continue;
    if (best == null ||
        p.startAt!.difference(now).abs() <
            best.startAt!.difference(now).abs()) {
      best = p;
    }
  }
  return best;
}

/// Spoken languages of the meetings prepared for the next [within], so
/// their language packs can be downloaded before they start.
List<String> langsAhead(
  Iterable<MeetingPrep> preps,
  DateTime now, {
  Duration within = const Duration(days: 2),
}) => {
  for (final p in upcomingPreps(preps, now, ahead: within))
    if (p.meetingLang.isNotEmpty) p.meetingLang,
}.toList();

/// [setup] with every choice [p] sets: its name as title, language,
/// report language, template, sound source, project and its content. A
/// sound source this device cannot record ([sources]) is left as it was.
RecordSetup applyPrep(
  RecordSetup setup,
  MeetingPrep p, {
  Set<String>? sources,
  Set<String>? projects,
}) {
  if (p.name.trim().isNotEmpty) setup.title = p.name.trim();
  if (p.meetingLang.isNotEmpty) setup.meetingLang = p.meetingLang;
  if (p.outputLang.isNotEmpty) setup.outputLang = p.outputLang;
  if (p.meetingType.isNotEmpty) setup.meetingType = p.meetingType;
  if (p.source.isNotEmpty && (sources == null || sources.contains(p.source))) {
    setup.source = p.source;
  }
  if (p.projectId.isNotEmpty &&
      (projects == null || projects.contains(p.projectId))) {
    setup.projectId = p.projectId;
  }
  if (p.calendarEvent.isNotEmpty) setup.calendarEvent = p.calendarEvent;
  if (p.purpose == 'negotiate' && p.meetingType.isEmpty) {
    setup.meetingType = 'negotiation';
  }
  final content = p.contentOnly();
  setup.prep = content.isEmpty ? null : content;
  setup.prepId = p.id.isEmpty ? null : p.id;
  return setup;
}

/// A list of people from an earlier meeting or a saved preparation, to
/// use again.
class PastRoster {
  const PastRoster({
    required this.label,
    required this.at,
    required this.parties,
  });

  /// The meeting's or preparation's name.
  final String label;
  final DateTime at;
  final List<PrepParty> parties;

  int get count =>
      parties.expand((p) => p.people).where((x) => !x.isEmpty).length;

  /// Names, for a short preview.
  List<String> get names => [
    for (final x in parties.expand((p) => p.people))
      if (x.name.trim().isNotEmpty) x.name.trim(),
  ];
}

/// People lists kept from every earlier meeting (its preparation, or else
/// the calendar's invited people) and every saved preparation, newest
/// first. The same group of people shows once, under its latest name.
List<PastRoster> pastRosters(
  Iterable<Meeting> meetings,
  Iterable<MeetingPrep> preps, {
  int max = 20,
  String unnamedParty = '',
}) {
  final all = <PastRoster>[
    for (final p in preps)
      if (p.peopleCount > 0)
        PastRoster(
          label: p.name,
          at: p.updatedAt ?? p.startAt ?? DateTime(2000),
          parties: [for (final x in p.parties) PrepParty.fromJson(x.toJson())],
        ),
    for (final m in meetings)
      if ((m.prep?.peopleCount ?? 0) > 0)
        PastRoster(
          label: m.title,
          at: m.createdAt,
          parties: [
            for (final x in m.prep!.parties) PrepParty.fromJson(x.toJson()),
          ],
        )
      else if (m.attendees.any((a) => a.label.isNotEmpty))
        PastRoster(
          label: m.title,
          at: m.createdAt,
          parties: [
            PrepParty(
              name: unnamedParty,
              people: [
                for (final a in m.attendees)
                  if (a.label.isNotEmpty) PrepPerson(name: a.label),
              ],
            ),
          ],
        ),
  ]..sort((a, b) => b.at.compareTo(a.at));
  final seen = <String>{};
  final out = <PastRoster>[];
  for (final r in all) {
    final key = (r.names.map((n) => n.toLowerCase()).toList()..sort()).join(
      '|',
    );
    if (key.isEmpty || !seen.add(key)) continue;
    out.add(r);
    if (out.length >= max) break;
  }
  return out;
}
