/// The quick questions after a meeting: who spoke, which word is right,
/// which project it belongs to. Every answer is a tap, and what is confirmed
/// is what the next meetings are recognised with.
library;

import '../brand.dart';
import '../models.dart';
import '../projects.dart';
import '../search.dart';
import '../settings.dart';
import 'learning.dart';
import 'people.dart';
import 'project_memory.dart';
import 'speaker_suggest.dart';
import 'voice_match.dart';

sealed class ConfirmQuestion {
  const ConfirmQuestion();

  /// Tells questions apart while going back and forth.
  String get id;
}

/// Which project is this meeting in? The memory of later meetings hangs on
/// it.
class ProjectQuestion extends ConfirmQuestion {
  const ProjectQuestion(this.options);

  /// Project ids, best guess first.
  final List<String> options;
  @override
  String get id => 'project';
}

/// Who is this voice?
class SpeakerQuestion extends ConfirmQuestion {
  const SpeakerQuestion(this.speaker, this.playAt, this.sample);
  final SpeakerInfo speaker;

  /// Where this person is heard best, in seconds, and what they say there.
  final double playAt;
  final String sample;
  @override
  String get id => 'speaker_${speaker.label}';
}

/// Was this word heard right?
class WordQuestion extends ConfirmQuestion {
  const WordQuestion({
    required this.line,
    required this.heard,
    required this.better,
  });
  final int line;
  final String heard;
  final String better;
  @override
  String get id => 'word_$heard';
}

/// Which of the new terms are spelled right?
class TermsQuestion extends ConfirmQuestion {
  const TermsQuestion(this.terms);
  final List<String> terms;
  @override
  String get id => 'terms';
}

/// What the user tapped. Applied once, when the questions are closed, so
/// going back changes an answer without undoing anything.
class ConfirmAnswers {
  String? projectId;

  /// Speaker label -> name.
  final names = <String, String>{};

  /// Misheard word -> right word; the same word when it was right.
  final words = <String, String>{};
  final wrongTerms = <String>{};

  /// Labels whose voice is kept; only with the people's agreement.
  final voices = <String>{};
}

/// At most this many of each, so it stays a matter of seconds.
const maxSpeakerQuestions = 6;
const maxWordQuestions = 4;

/// The questions about [m]. [others] are the other meetings.
List<ConfirmQuestion> confirmQuestions(
  Meeting m, {
  required Iterable<Meeting> others,
  required ProjectTree tree,
}) {
  final out = <ConfirmQuestion>[];
  if (tree.projectOf(m.id) == null) {
    final p = guessProjects(m, others, tree);
    if (p.isNotEmpty) out.add(ProjectQuestion(p.take(5).toList()));
  }
  final unnamed = [
    for (final s in meetingSpeakers(m))
      // A word or two says nothing about who it was.
      if ((s.name ?? '').trim().isEmpty && s.seconds >= 5) s,
  ]..sort((a, b) => b.seconds.compareTo(a.seconds));
  for (final s in unnamed.take(maxSpeakerQuestions)) {
    final best = m.segments
        .where((x) => x.speaker == s.label)
        .reduce((a, b) => b.end - b.start > a.end - a.start ? b : a);
    out.add(SpeakerQuestion(s, best.start, best.text));
  }
  final seen = <String>{};
  for (final d in m.doubts) {
    if (seen.length >= maxWordQuestions) break;
    if (d.kind != 'sound' && d.kind != 'latin') continue;
    // A term may be several words; the dictionary's hint adds a reading.
    final better = d.kind == 'latin' ? d.hint.split(' ').first : d.hint.trim();
    if (better.isEmpty ||
        d.text.isEmpty ||
        d.line >= m.segments.length ||
        !m.segments[d.line].text.contains(d.text) ||
        !seen.add(d.text)) {
      continue;
    }
    out.add(WordQuestion(line: d.line, heard: d.text, better: better));
  }
  final known = {
    for (final x in others) ...x.terms.map(foldText),
    for (final x in others) ...x.speakerNames.values.map(foldText),
  };
  final fresh = [
    for (final x in m.terms)
      if (!known.contains(foldText(x))) x,
  ].take(12).toList();
  if (fresh.isNotEmpty) out.add(TermsQuestion(fresh));
  return out;
}

/// Projects [m] may belong to: those sharing people and terms with it first,
/// then the ones used last.
List<String> guessProjects(
  Meeting m,
  Iterable<Meeting> others,
  ProjectTree tree,
) {
  final mine = {
    for (final x in [
      ...m.terms,
      ...m.speakerNames.values,
      ...m.speakerGuesses.values,
      for (final a in m.attendees) a.label,
    ])
      if (x.trim().isNotEmpty) foldText(x.trim()),
  };
  final shared = <String, Set<String>>{};
  final last = <String, DateTime>{};
  for (final o in others) {
    final p = tree.projectOf(o.id);
    if (p == null) continue;
    (shared[p] ??= {}).addAll(
      mine.intersection({
        for (final x in [...o.terms, ...o.speakerNames.values]) foldText(x),
      }),
    );
    if (last[p]?.isAfter(o.createdAt) != true) last[p] = o.createdAt;
  }
  final old = DateTime(2000);
  final order = tree.ordered();
  final ids = [...order];
  ids.sort((a, b) {
    final c = (shared[b]?.length ?? 0).compareTo(shared[a]?.length ?? 0);
    if (c != 0) return c;
    final d = (last[b] ?? old).compareTo(last[a] ?? old);
    return d != 0 ? d : order.indexOf(a).compareTo(order.indexOf(b));
  });
  return ids;
}

/// The name last given to the one person at the microphone: the user.
String? myName(Iterable<Meeting> meetings) {
  final list = [...meetings]
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  for (final m in list) {
    for (final e in m.speakerSide.entries) {
      final n = m.speakerNames[e.key]?.trim() ?? '';
      if (e.value == 'me' && n.isNotEmpty) return n;
    }
  }
  return null;
}

/// Names to offer for speaker [label], best first: the voice, then the AI's
/// guess, who is usual in this project, and everyone else by habit.
List<SpeakerSuggestion> namesFor(
  Meeting m,
  String label, {
  required List<Person> people,
  required Iterable<Meeting> others,
  required ProjectMemory memory,
  Map<String, String> given = const {},
}) {
  final guess = m.speakerGuesses[label]?.trim() ?? '';
  final me = m.speakerSide[label] == 'me' ? myName(others) : null;
  final list = suggestSpeakers(
    m: m,
    label: label,
    people: people,
    knownNames: [
      ?me,
      if (guess.isNotEmpty) guess,
      for (final p in memory.people) p.name,
      ...Settings.instance.knownPeople,
    ],
    uses: nameUses(others, exceptId: m.id),
    invited: invitedNames(m),
    taken: {
      for (final e in given.entries)
        if (e.key != label) e.value,
    },
  );
  if (me != null) {
    final i = list.indexWhere((s) => foldText(s.name) == foldText(me));
    // Another voice that surely matches still wins.
    if (i > 0 && (list.first.voice ?? 0) < voiceThreshold) {
      list.insert(0, list.removeAt(i));
    }
  }
  return [
    for (final s in list)
      if (!s.usedHere) s,
  ];
}

/// Labels whose voice can be kept once [answers] are applied: named here,
/// with a voice print, and not recognised by voice already.
List<String> voicesToOffer(Meeting m, ConfirmAnswers answers) => [
  for (final e in {...m.speakerNames, ...answers.names}.entries)
    if (e.value.trim().isNotEmpty &&
        m.speakerPrints.containsKey(e.key) &&
        !m.speakerVoice.containsKey(e.key))
      e.key,
];

/// Sets the speaker names of [m]. Two labels with the same name are one
/// person split by mistake: the first label keeps all the lines. Returns
/// label -> the label it was merged into.
Map<String, String> applySpeakerNames(Meeting m, Map<String, String> given) {
  final names = {...given};
  final keep = <String, String>{};
  final merged = <String, String>{};
  for (final s in meetingSpeakers(m)) {
    final n = names[s.label]?.toLowerCase();
    if (n == null) continue;
    final first = keep.putIfAbsent(n, () => s.label);
    if (first == s.label) continue;
    m.segments = [
      for (final x in m.segments)
        x.speaker == s.label ? x.withSpeaker(first) : x,
    ];
    names.remove(s.label);
    m.speakerVoice.remove(s.label);
    m.speakerGuesses.remove(s.label);
    // A missing print of the kept label can come from the merged one.
    final print = m.speakerPrints.remove(s.label);
    if (print != null) m.speakerPrints.putIfAbsent(first, () => print);
    merged[s.label] = first;
  }
  m.speakerNames = names;
  return merged;
}

/// Keeps the voices of [labels] with the people named; the caller has asked
/// for their agreement. Returns how many were kept.
Future<int> keepVoices(
  Meeting m,
  Iterable<String> labels, {
  required String note,
}) async {
  final store = PeopleStore.instance;
  await store.load();
  var n = 0;
  for (final label in {...labels}) {
    final name = m.speakerNames[label];
    final print = m.speakerPrints[label];
    if (name == null || print == null) continue;
    final p = await store.findOrAdd(name);
    await store.addPrint(
      p,
      VoicePrint(
        embedding: print,
        source: 'meeting',
        createdAt: DateTime.now(),
        note: note,
      ),
    );
    n++;
  }
  return n;
}

/// What [applyAnswers] did, for the message and its Undo.
class ConfirmResult {
  int names = 0, words = 0, voices = 0;
  bool project = false;
  List<String> fixes = [];
  bool get any => names + words + voices > 0 || project;
}

/// Puts the answers into [m] (the caller saves it) and into what the app has
/// learned.
Future<ConfirmResult> applyAnswers(
  Meeting m,
  ConfirmAnswers a, {
  required String note,
}) async {
  final s = Settings.instance;
  final r = ConfirmResult();
  if (a.projectId case final p?) {
    await ProjectStore.instance.assign([m.id], p);
    r.project = true;
  }
  if (a.names.isNotEmpty) {
    final merged = applySpeakerNames(m, {...m.speakerNames, ...a.names});
    r.names = a.names.length;
    // A name tapped by the user is no longer a match by voice.
    m.speakerVoice.removeWhere(
      (l, v) =>
          a.names.containsKey(l) &&
          PeopleStore.instance.byId(v.personId)?.name != a.names[l],
    );
    r.voices = await keepVoices(m, [
      for (final l in a.voices) merged[l] ?? l,
    ], note: note);
    if (s.autoGlossary) await s.learnPeople(a.names.values);
  } else if (a.voices.isNotEmpty) {
    r.voices = await keepVoices(m, a.voices, note: note);
  }
  final fixes = {
    for (final e in a.words.entries)
      if (e.key != e.value) e.key: e.value,
  };
  if (fixes.isNotEmpty) {
    m.segments = applyLearnedFixes(m.segments, fixes).segments;
    r.words = fixes.length;
    if (s.autoGlossary) {
      for (final e in fixes.entries) {
        await s.learnFix(e.key, e.value);
        r.fixes.add(e.key);
      }
    }
  }
  m.doubts = [
    for (final d in m.doubts)
      if (!a.words.containsKey(d.text)) d,
  ];
  if (a.wrongTerms.isNotEmpty) {
    final wrong = a.wrongTerms.map((x) => x.toLowerCase()).toSet();
    m.terms = [
      for (final x in m.terms)
        if (!wrong.contains(x.toLowerCase())) x,
    ];
    await s.setLearnedTerms([
      for (final x in s.learnedTerms)
        if (!wrong.contains(x.toLowerCase())) x,
    ]);
  }
  return r;
}
