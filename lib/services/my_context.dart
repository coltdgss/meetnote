/// "My context": what the user confirmed about themselves and their work, so
/// speech recognition and the report understand their meetings better, and
/// the suggestions that keep it up to date.
///
/// Suggestions are worked out on the device from the saved meetings: nothing
/// is sent anywhere and no AI request is used. Nothing enters the context
/// until the user agrees to it.
library;

import 'dart:math' as math;

import '../models.dart';
import '../projects.dart';

/// What an entry is about.
enum ContextKind {
  /// Picked from a fixed list; the text is a code.
  role(choices: contextRoles),
  field(choices: contextFields),
  meetings(choices: contextMeetings),
  report(choices: contextReports),

  /// Names and words; the text is shown as it is.
  name,
  company,
  partner,
  project,
  person,
  term;

  const ContextKind({this.choices = const []});
  final List<String> choices;

  bool get isChoice => choices.isNotEmpty;
}

const contextRoles = [
  'director',
  'manager',
  'pm',
  'sales',
  'engineer',
  'interpreter',
  'office',
  'teacher',
];

const contextFields = [
  'it',
  'manufacturing',
  'trade',
  'construction',
  'education',
  'finance',
  'health',
  'staffing',
];

/// The meeting types (see meetingTypes) that say something about the user's
/// work.
const contextMeetings = [
  'standup',
  'project',
  'one_on_one',
  'sales',
  'interview',
  'brainstorm',
  'training',
  'negotiation',
];

const contextReports = [
  'conclusion',
  'numbers',
  'tasks',
  'risks',
  'customer',
  'plain',
];

/// One thing the user confirmed.
class ContextItem {
  ContextItem(this.kind, String text, {DateTime? at, this.learned = false})
    : text = text.trim().replaceAll(RegExp(r'\s+'), ' '),
      at = at ?? DateTime.now();

  final ContextKind kind;
  final String text;

  /// When it was added, or last kept when asked about.
  final DateTime at;

  /// It came from a suggestion, so the app may also suggest removing it.
  final bool learned;

  /// The same thing whatever the case. Accents count: Lan and Lân are two
  /// people.
  String get key => '${kind.name}|${text.toLowerCase()}';

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'text': text,
    'at': at.toIso8601String(),
    if (learned) 'learned': true,
  };

  /// Null for something this version of the app does not know.
  static ContextItem? fromJson(Object? j) {
    if (j is! Map) return null;
    final kind = ContextKind.values.asNameMap()['${j['kind']}'];
    final text = '${j['text'] ?? ''}'.trim();
    if (kind == null || text.isEmpty) return null;
    if (kind.isChoice && !kind.choices.contains(text)) return null;
    return ContextItem(
      kind,
      text,
      at: DateTime.tryParse('${j['at']}') ?? DateTime(2026),
      learned: j['learned'] == true,
    );
  }
}

/// The user's context. Immutable: every change gives a new one, so undo is
/// putting the old one back.
class MyContext {
  const MyContext({this.items = const [], this.refused = const {}, this.since});

  final List<ContextItem> items;

  /// Keys of what the user turned down or removed: not suggested again.
  final Set<String> refused;

  /// First use of the app with this feature; the weekly suggestions are on
  /// by themselves for [trialMonths] from here.
  final DateTime? since;

  static const trialMonths = 3;
  static const maxPerKind = 30;

  /// Turned-down suggestions kept, the latest ones.
  static const maxRefused = 500;

  DateTime? get trialEnd => since == null
      ? null
      : DateTime(since!.year, since!.month + trialMonths, since!.day);

  bool get isEmpty => items.isEmpty;

  Iterable<ContextItem> of(ContextKind k) => items.where((x) => x.kind == k);

  bool has(ContextKind k, String text) {
    final key = ContextItem(k, text).key;
    return items.any((x) => x.key == key);
  }

  MyContext withSince(DateTime at) =>
      MyContext(items: items, refused: refused, since: at);

  /// Adds [more], replacing entries that are there already.
  MyContext add(Iterable<ContextItem> more) {
    final byKey = {for (final x in items) x.key: x};
    for (final x in more) {
      if (x.text.isEmpty) continue;
      if (!byKey.containsKey(x.key) &&
          byKey.values.where((y) => y.kind == x.kind).length >= maxPerKind) {
        continue;
      }
      byKey[x.key] = x;
    }
    return MyContext(
      items: byKey.values.toList(),
      refused: refused.difference(byKey.keys.toSet()),
      since: since,
    );
  }

  /// Removes entries, and does not suggest them again.
  MyContext remove(Iterable<ContextItem> gone) =>
      refuse(gone.map((x) => x.key));

  MyContext refuse(Iterable<String> keys) {
    final all = {...refused.difference(keys.toSet()), ...keys};
    return MyContext(
      items: [
        for (final x in items)
          if (!all.contains(x.key)) x,
      ],
      refused: all.skip(math.max(0, all.length - maxRefused)).toSet(),
      since: since,
    );
  }

  Map<String, dynamic> toJson() => {
    'items': [for (final x in items) x.toJson()],
    'refused': refused.toList(),
    if (since != null) 'since': since!.toIso8601String(),
  };

  factory MyContext.fromJson(Object? j) {
    if (j is! Map) return const MyContext();
    final seen = <String>{};
    return MyContext(
      items: [
        if (j['items'] case final List l)
          for (final x in l)
            if (ContextItem.fromJson(x) case final i? when seen.add(i.key)) i,
      ],
      refused: {
        if (j['refused'] case final List l)
          for (final x in l) '$x',
      },
      since: DateTime.tryParse('${j['since'] ?? ''}'),
    );
  }

  /// Names and words worth listening for in a recording, one per line.
  String get hearing => [
    for (final x in items)
      if (!x.kind.isChoice) x.text,
  ].join('\n');

  /// Background for the AI; '' when there is nothing. With [maxChars] the
  /// names and words confirmed longest ago are left out until it fits.
  String promptNote({int? maxChars}) {
    final note = _promptNote();
    if (maxChars == null || note.length <= maxChars) return note;
    final names = [
      for (final x in items)
        if (!x.kind.isChoice && x.kind != ContextKind.name) x,
    ]..sort((a, b) => a.at.compareTo(b.at));
    final left = [...items];
    var over = note.length - maxChars;
    for (final x in names) {
      if (over <= 0) break;
      left.remove(x);
      // The entry and the comma before it.
      over -= x.text.length + 2;
    }
    return MyContext(items: left)._promptNote();
  }

  String _promptNote() {
    String list(ContextKind k) =>
        of(k)
            .map((x) => k.isChoice ? _english[x.text] ?? x.text : x.text)
            .join(', ');
    final lines = [
      for (final (k, label) in const [
        (ContextKind.name, 'Name'),
        (ContextKind.role, 'Role'),
        (ContextKind.field, 'Field of work'),
        (ContextKind.company, 'Own company or team'),
        (ContextKind.partner, 'Customers and partners'),
        (ContextKind.project, 'Projects'),
        (ContextKind.meetings, 'Usual meetings'),
        (ContextKind.person, 'People they often meet'),
        (ContextKind.term, 'Names and terms they use'),
      ])
        if (list(k) case final l when l.isNotEmpty) '- $label: $l',
    ];
    if (lines.isEmpty) return '';
    return 'About the user, confirmed by them (background only: it helps to '
        'understand names and references. Never report it as said in this '
        'meeting, and do not assume these people or companies took part):\n'
        '${lines.join('\n')}';
  }

  /// How the user likes reports, added to the analysis instructions.
  String reportRule() {
    final l = [
      for (final x in of(ContextKind.report)) '- ${_reportRules[x.text]}',
    ];
    return l.isEmpty
        ? ''
        : '\n\nHOW THIS USER LIKES REPORTS (within the fields and rules above; '
              'never invent content for it):\n${l.join('\n')}';
  }
}

const _english = {
  'director': 'director or business owner',
  'manager': 'department manager',
  'pm': 'project manager',
  'sales': 'sales',
  'engineer': 'engineer',
  'interpreter': 'interpreter or bridge engineer',
  'office': 'assistant, HR or office staff',
  'teacher': 'teacher or trainer',
  'it': 'software and IT',
  'manufacturing': 'manufacturing',
  'trade': 'trade and services',
  'construction': 'construction and real estate',
  'education': 'education and training',
  'finance': 'finance and accounting',
  'health': 'healthcare',
  'staffing': 'recruitment and staffing',
  'standup': 'short team updates',
  'project': 'project meetings',
  'one_on_one': 'one-on-one talks',
  'interview': 'interviews',
  'brainstorm': 'brainstorming',
  'training': 'training sessions',
  'negotiation': 'negotiations',
};

const _reportRules = {
  'conclusion': 'Put the conclusion and what was decided first.',
  'numbers': 'Keep every figure, amount and date that was said.',
  'tasks': 'Make to-dos clear: who does what by when, or that it was not said.',
  'risks': 'Point out risks and what is still unclear.',
  'customer': 'Bring out what the customer or partner wants and worries about.',
  'plain': 'Use short, plain sentences and explain specialist words.',
};

/// The user's context as [a] and [b] (two devices, as JSON) have it.
/// [base] is what both held after the last sync: something in it that one
/// side no longer has was removed there. A side without the field comes from
/// an app that does not know it yet and says nothing.
Map<String, dynamic> mergeContext(Object? a, Object? b, {Object? base}) {
  if (b is! Map) return MyContext.fromJson(a).toJson();
  if (a is! Map) return MyContext.fromJson(b).toJson();
  final x = MyContext.fromJson(a), y = MyContext.fromJson(b);
  final was = base is Map ? MyContext.fromJson(base) : const MyContext();
  bool keep(String k, Set<String> mine, Set<String> theirs, Set<String> old) =>
      !old.contains(k) || (mine.contains(k) && theirs.contains(k));
  Set<String> keys(MyContext c) => {for (final i in c.items) i.key};
  final kx = keys(x), ky = keys(y), kw = keys(was);
  final items = <String, ContextItem>{};
  for (final i in [...x.items, ...y.items]) {
    if (!keep(i.key, kx, ky, kw)) continue;
    final had = items[i.key];
    if (had == null || i.at.isAfter(had.at)) items[i.key] = i;
  }
  final starts = [?x.since, ?y.since]..sort();
  return MyContext(
    items: items.values.toList(),
    refused: {
      for (final k in {...x.refused, ...y.refused})
        if (!items.containsKey(k) && keep(k, x.refused, y.refused, was.refused))
          k,
    },
    since: starts.firstOrNull,
  ).toJson();
}

/// Something the app proposes to change in the context.
class ContextSuggestion {
  const ContextSuggestion(this.item, this.meetings, {this.remove = false});
  final ContextItem item;

  /// How many meetings of the last [suggestDays] days it was seen in.
  final int meetings;

  /// Proposes to take it out: not seen in that time.
  final bool remove;
}

/// Meetings this recent count.
const suggestDays = 90;

/// At most this many at once: a glance, not a form.
const maxSuggestions = 6;

/// Days between two rounds of suggestions.
const suggestEveryDays = 7;

/// Whether a new round is due.
bool suggestionsDue(DateTime? last, DateTime now) =>
    last == null ||
    last.isAfter(now) ||
    now.difference(last).inHours >= suggestEveryDays * 24;

/// What the last meetings say about the user that [current] does not have
/// yet, and what it has that is no longer used. [known] is the user's own
/// note: what it mentions is not proposed again.
List<ContextSuggestion> suggestContext(
  Iterable<Meeting> all,
  ProjectTree tree,
  MyContext current, {
  String known = '',
  required DateTime now,
}) {
  final from = now.subtract(const Duration(days: suggestDays));
  final recent = [
    for (final m in all)
      if (m.status != MeetingStatus.recording &&
          m.createdAt.isAfter(from) &&
          !m.createdAt.isAfter(now))
        m,
  ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  // Each thing once per meeting, as the latest meeting writes it.
  final seen = <String, (ContextItem, int)>{};
  for (final m in recent) {
    final here = <String, ContextItem>{};
    void see(ContextKind k, String? text) {
      if (text == null) return;
      // Readings in brackets are for the ear, not part of the name.
      final x = ContextItem(
        k,
        text.replaceAll(RegExp(r'\s*[(（][^)）]*[)）]'), ''),
        at: now,
        learned: true,
      );
      if (x.text.length < 2 || x.text.length > 50) return;
      here.putIfAbsent(x.key, () => x);
    }

    see(ContextKind.project, tree.get(tree.projectOf(m.id))?.name);
    if (contextMeetings.contains(m.meetingType)) {
      see(ContextKind.meetings, m.meetingType);
    }
    for (final p in m.prep?.parties ?? const <PrepParty>[]) {
      if (p.side == 'ours') see(ContextKind.company, p.name);
      if (p.side == 'theirs') see(ContextKind.partner, p.name);
    }
    for (final e in m.speakerNames.entries) {
      // The one person at the microphone is the user.
      final me = m.speakerSide[e.key] == 'me';
      see(me ? ContextKind.name : ContextKind.person, e.value);
    }
    for (final p in m.prep?.people ?? const <PrepPerson>[]) {
      see(ContextKind.person, p.name);
    }
    for (final x in m.terms) {
      see(ContextKind.term, x);
    }
    for (final e in here.entries) {
      seen[e.key] = (seen[e.key]?.$1 ?? e.value, (seen[e.key]?.$2 ?? 0) + 1);
    }
  }

  // One name for the user: the one seen most, and never also a colleague.
  final names = [
    for (final e in seen.values)
      if (e.$1.kind == ContextKind.name) e,
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  final own = {
    for (final x in current.of(ContextKind.name)) x.text.toLowerCase(),
    if (names.isNotEmpty && names.first.$2 >= 2)
      names.first.$1.text.toLowerCase(),
  };
  // A word already known as something else is not also a term.
  final other = {
    ...own,
    for (final x in current.items)
      if (x.kind != ContextKind.term) x.text.toLowerCase(),
    for (final (x, _) in seen.values)
      if (x.kind != ContextKind.term) x.text.toLowerCase(),
  };
  final note = known.toLowerCase();

  bool enough(ContextItem x, int n) => switch (x.kind) {
    ContextKind.name =>
      current.of(ContextKind.name).isEmpty && n >= 2 && x == names.first.$1,
    ContextKind.company || ContextKind.partner || ContextKind.project => n >= 2,
    ContextKind.meetings => n >= 4 && n * 3 >= recent.length,
    ContextKind.person => n >= 3 && !own.contains(x.text.toLowerCase()),
    ContextKind.term => n >= 3 && !other.contains(x.text.toLowerCase()),
    _ => false,
  };

  const order = [
    ContextKind.name,
    ContextKind.company,
    ContextKind.partner,
    ContextKind.project,
    ContextKind.meetings,
    ContextKind.person,
    ContextKind.term,
  ];
  final byKind = <ContextKind, List<ContextSuggestion>>{};
  for (final (x, n) in seen.values) {
    if (!enough(x, n) ||
        current.has(x.kind, x.text) ||
        current.refused.contains(x.key) ||
        current.of(x.kind).length >= MyContext.maxPerKind ||
        (!x.kind.isChoice && note.contains(x.text.toLowerCase()))) {
      continue;
    }
    (byKind[x.kind] ??= []).add(ContextSuggestion(x, n));
  }
  for (final l in byKind.values) {
    l.sort((a, b) => b.meetings.compareTo(a.meetings));
  }

  final gone = [
    // Few meetings say nothing about what is no longer used.
    if (recent.length >= 5)
      for (final x in current.items)
        if (x.learned &&
            !x.kind.isChoice &&
            x.kind != ContextKind.name &&
            x.at.isBefore(from) &&
            !seen.containsKey(x.key))
          ContextSuggestion(x, 0, remove: true),
  ].take(2).toList();

  // A few of each kind first, so many terms do not hide a new customer.
  final out = <ContextSuggestion>[];
  final room = maxSuggestions - gone.length;
  for (var i = 0; out.length < room; i++) {
    final row = [
      for (final k in order)
        if ((byKind[k]?.length ?? 0) > i) byKind[k]![i],
    ];
    if (row.isEmpty) break;
    out.addAll(row.take(room - out.length));
  }
  return [...out, ...gone];
}

/// The context after the user went through [offered] and kept the ticks on
/// [yes]. What was not ticked is not offered again; an old entry the user
/// wants to keep is left alone for another [suggestDays] days.
MyContext answerSuggestions(
  MyContext c,
  List<ContextSuggestion> offered,
  Set<ContextSuggestion> yes, {
  required DateTime now,
}) => c
    .add([
      for (final s in offered)
        if (!s.remove && yes.contains(s))
          s.item
        else if (s.remove && !yes.contains(s))
          ContextItem(s.item.kind, s.item.text, at: now, learned: true),
    ])
    .refuse([
      for (final s in offered)
        if (!s.remove && !yes.contains(s)) s.item.key,
    ])
    .without([
      for (final s in offered)
        if (s.remove && yes.contains(s)) s.item.key,
    ]);

extension on MyContext {
  /// Takes entries out without holding it against them: one that is used
  /// again later may be suggested again.
  MyContext without(List<String> keys) => MyContext(
    items: [
      for (final x in items)
        if (!keys.contains(x.key)) x,
    ],
    refused: refused,
    since: since,
  );
}
