/// What earlier meetings of the same project (or the same recurring meeting)
/// tell about the next one: who comes, which names and terms are used, what
/// was decided and what is still to do. Worked out from the saved meetings
/// each time, like the recording habits, so there is nothing to keep in step
/// and it reaches other devices with the meetings themselves.
library;

import 'dart:math' as math;

import '../languages.dart';
import '../models.dart';
import '../projects.dart';
import '../search.dart';
import '../settings.dart';
import '../storage.dart';
import 'people.dart';
import 'prompts.dart';
import 'term_pairs.dart';

/// Someone seen in earlier meetings.
class RememberedPerson {
  RememberedPerson(this.name);
  String name;
  int meetings = 0;
  double weight = 0;

  /// In at least half of the latest meetings: likely there next time too.
  bool usual = false;
}

/// A to-do or a decision of an earlier meeting to look back at.
class EarlierItem {
  const EarlierItem({
    required this.kind,
    required this.text,
    this.owner = '',
    this.due = '',
    required this.meetingId,
  });

  /// todo or decision.
  final String kind;
  final String text;
  final String owner;
  final String due;

  /// The meeting whose report lists it.
  final String meetingId;

  String get line =>
      [text, if (owner.isNotEmpty) owner, if (due.isNotEmpty) due].join(' · ');
}

String _s(Object? v) => v == null ? '' : '$v'.trim();
Iterable<Map> _maps(Object? v) => v is List ? v.whereType<Map>() : const [];
String _key(String s) => foldText(s.trim()).replaceAll(RegExp(r'\s+'), ' ');

class ProjectMemory {
  ProjectMemory._(this.meetings, this.people, this.terms);

  static final none = ProjectMemory._(const [], const [], const []);

  /// The meetings it comes from, newest first.
  final List<Meeting> meetings;

  /// Most likely to be there first.
  final List<RememberedPerson> people;

  /// Names and terms, most used and latest first, without people's names.
  final List<String> terms;

  bool get isEmpty => people.isEmpty && terms.isEmpty && openTodos.isEmpty;

  /// The latest meeting with a report.
  Meeting? get last => meetings.where((m) => m.analysis != null).firstOrNull;

  /// To-dos not known to be done, newest first.
  late final List<EarlierItem> openTodos = _openTodos();

  factory ProjectMemory.of(Iterable<Meeting> from, {DateTime? now}) {
    now ??= DateTime.now();
    final list = [
      for (final m in from)
        if (m.status != MeetingStatus.recording) m,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (list.isEmpty) return none;
    final people = <String, RememberedPerson>{};
    final terms = <String, (String, double)>{};
    // Meetings where someone was named: the others say nothing about who
    // usually comes.
    final named = <Set<String>>[];
    for (final m in list) {
      final days = math.max(0, now.difference(m.createdAt).inDays);
      final w = math.pow(.5, days / 45).toDouble();
      final here = <String>{};
      for (final n in [
        ...m.speakerNames.values,
        ...?m.prep?.people.map((p) => p.name),
      ]) {
        final k = _key(n);
        if (k.isEmpty || !here.add(k)) continue;
        people.putIfAbsent(k, () => RememberedPerson(n.trim()))
          ..meetings += 1
          ..weight += w;
      }
      if (here.isNotEmpty) named.add(here);
      for (final x in {...m.terms, ...?m.prep?.terms}) {
        final k = _key(x);
        if (k.isEmpty) continue;
        final had = terms[k];
        terms[k] = (had?.$1 ?? x.trim(), (had?.$2 ?? 0) + w);
      }
    }
    final recent = named.take(4).toList();
    for (final e in people.entries) {
      final n = recent.where((s) => s.contains(e.key)).length;
      e.value.usual = recent.isNotEmpty && n * 2 >= recent.length;
    }
    final byWeight =
        terms.entries.where((e) => !people.containsKey(e.key)).toList()
          ..sort((a, b) => b.value.$2.compareTo(a.value.$2));
    return ProjectMemory._(
      list,
      people.values.toList()..sort((a, b) => b.weight.compareTo(a.weight)),
      [for (final e in byWeight) e.value.$1],
    );
  }

  List<EarlierItem> _openTodos() {
    // The latest word on each to-do, by its text. A tick by the user holds
    // wherever it was made.
    final out = <String, EarlierItem>{};
    final settled = <String>{};
    // Given again in a later meeting: an older tick says nothing about it.
    final fresh = <String>{};
    for (final m in meetings) {
      final a = m.analysis;
      if (a == null) continue;
      for (final e in _maps(a['follow_up'])) {
        if (e['kind'] == 'decision') continue;
        final k = _key(_s(e['text']));
        if (k.isEmpty || out.containsKey(k)) continue;
        if (e['status'] == 'done') settled.add(k);
        if (settled.contains(k)) continue;
        out[k] = _todo(m, _s(e['text']), e);
      }
      for (final e in _maps(a['action_items'])) {
        final k = _key(_s(e['task']));
        if (k.isEmpty) continue;
        if (e['done'] == true && !fresh.contains(k)) {
          settled.add(k);
          out.remove(k);
        }
        if (settled.contains(k)) continue;
        fresh.add(k);
        if (out.containsKey(k)) continue;
        out[k] = _todo(m, _s(e['task']), e);
      }
    }
    return out.values.take(maxOpen).toList();
  }

  static const maxOpen = 12;

  static EarlierItem _todo(Meeting m, String text, Map e) => EarlierItem(
    kind: 'todo',
    text: text,
    owner: _s(e['owner']),
    due: _s(e['due']),
    meetingId: m.id,
  );

  /// Decisions of the latest meetings that still stood when they ended.
  List<EarlierItem> get decisions => [
    for (final m in meetings.where((m) => m.analysis != null).take(3))
      for (final d in _maps(m.analysis!['decisions']))
        if (_s(d['text']).isNotEmpty && d['status'] != 'changed')
          EarlierItem(kind: 'decision', text: _s(d['text']), meetingId: m.id),
  ].take(10).toList();

  /// What the next report should look back at.
  List<EarlierItem> get toFollow => [...openTodos, ...decisions];

  /// Subjects of the latest meeting, for the report's background.
  List<String> get lastTopics => [
    for (final e in _maps(last?.analysis?['topics']))
      if (_s(e['title']).isNotEmpty) _s(e['title']),
  ].take(8).toList();

  /// Background for the report; '' without an earlier report.
  String promptNote() {
    final l = last;
    if (l == null) return '';
    final b =
        StringBuffer(
          'EARLIER MEETING of the same series (background only: it helps to '
          'understand names and references. Never report it as said in this '
          'meeting):\n',
        )..writeln(
          '- "${l.title.replaceFirst('#', '').trim()}", '
          '${l.createdAt.toIso8601String().substring(0, 10)}',
        );
    if (lastTopics.isNotEmpty) {
      b.writeln('- Subjects: ${lastTopics.join('; ')}');
    }
    if (terms.isNotEmpty) {
      b.writeln('- Names and terms used: ${terms.take(40).join(', ')}');
    }
    return b.toString();
  }
}

/// The earlier meetings [m] continues: those of its project, or else those
/// recorded in the same calendar event or under the same name. A meeting that
/// belongs to nothing continues nothing: unrelated work must not mix.
List<Meeting> earlierInSeries(
  Meeting m,
  Iterable<Meeting> all,
  ProjectTree tree,
) {
  final project = tree.projectOf(m.id);
  final before = all.where(
    (x) => x.id != m.id && x.createdAt.isBefore(m.createdAt),
  );
  if (project != null) {
    return [
      for (final x in before)
        if (tree.projectOf(x.id) == project) x,
    ];
  }
  final event = _key(m.calendarEvent ?? '');
  final title = m.title.startsWith('#') ? '' : _key(m.title);
  return [
    for (final x in before)
      if ((event.isNotEmpty && _key(x.calendarEvent ?? '') == event) ||
          (title.isNotEmpty && _key(x.title) == title))
        x,
  ];
}

/// Memory for [m]; empty when nothing can be read or learning is off. Never
/// stops a recording or a report.
Future<ProjectMemory> memoryFor(Meeting m) async {
  if (!Settings.instance.autoGlossary) return ProjectMemory.none;
  try {
    await ProjectStore.instance.load();
    final all = await MeetingStore.instance.list();
    return ProjectMemory.of(
      earlierInSeries(m, all, ProjectStore.instance.tree),
      now: m.createdAt,
    );
  } catch (_) {
    return ProjectMemory.none;
  }
}

/// Names and terms to listen for in [m]: the user's own list and what was
/// prepared first, then what this project uses, then everything learned.
/// Services take about 100, so people and terms take turns: a long list of
/// names must not push out the terms.
List<String> hearingTerms(
  Settings s,
  Meeting m,
  ProjectMemory memory, {
  Iterable<String> savedPeople = const [],
}) {
  List<String> turns(List<String> a, List<String> b) => [
    for (var i = 0; i < math.max(a.length, b.length); i++) ...[
      if (i < a.length) a[i],
      if (i < b.length) b[i],
    ],
  ];
  return sttKeyterms(s.hearingText, [
    ...?m.prep?.listenFor,
    for (final a in m.attendees)
      if (a.name.isNotEmpty) a.name,
    ...glossaryWords(s, m).take(60),
    ...turns([for (final p in memory.people) p.name], memory.terms),
    if (s.autoGlossary)
      ...turns(
        [...s.knownPeople, ...savedPeople],
        [...s.learnedFixes.values, ...s.learnedTerms],
      ),
  ]);
}

/// The glossary's words in the languages spoken in [m], its project's first:
/// what must be translated right must first be heard right.
Iterable<String> glossaryWords(Settings s, Meeting m) sync* {
  if (s.termPairs.isEmpty) return;
  final spoken = spokenParts(m.wholeLang ?? m.meetingLang ?? s.meetingLang);
  final langs = spoken.isEmpty ? mixParts(s.mixLang) : spoken;
  for (final p in pairsFor(ProjectStore.instance.tree.projectOf(m.id))) {
    for (final l in langs) {
      if (p[l] case final word?) yield word;
    }
  }
}

/// Role and company the user noted for the people of [m], for the report.
String peopleNote(Meeting m, Iterable<Person> people) {
  final here = {
    for (final n in m.speakerNames.values) _key(n),
    for (final a in m.attendees) _key(a.label),
  };
  final notes = [
    for (final p in people)
      if (p.note.trim().isNotEmpty && here.contains(_key(p.name)))
        '${p.name.trim()} (${p.note.trim()})',
  ];
  return notes.isEmpty
      ? ''
      : 'Who they are, noted by the user: ${notes.join('; ')}\n';
}

/// Puts the user's ticks of the report [before] on the same to-dos of the
/// new report in [m].
void keepTicks(Object? before, Meeting m) {
  final done = {
    for (final e in _maps(before))
      if (e['done'] == true) _key(_s(e['task'])),
  };
  for (final e in _maps(m.analysis?['action_items'])) {
    if (done.contains(_key(_s(e['task'])))) e['done'] = true;
  }
}

/// Marks the to-do [item] done (or open again) in the meeting that lists it.
Future<void> setTodoDone(EarlierItem item, bool done) async {
  final m = await MeetingStore.instance.load(item.meetingId);
  if (m == null || !markTodo(m, item.text, done)) return;
  await MeetingStore.instance.save(m);
}

/// The same in [m] itself; false when it does not list the to-do.
bool markTodo(Meeting m, String text, bool done) {
  final k = _key(text);
  var hit = false;
  for (final e in _maps(m.analysis?['action_items'])) {
    if (_key(_s(e['task'])) != k) continue;
    done ? e['done'] = true : e.remove('done');
    hit = true;
  }
  for (final e in _maps(m.analysis?['follow_up'])) {
    if (e['kind'] == 'decision' || _key(_s(e['text'])) != k) continue;
    e['status'] = done ? 'done' : 'open';
    e['by'] = 'user';
    hit = true;
  }
  return hit;
}
