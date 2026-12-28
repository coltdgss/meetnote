/// What is set up before a meeting (会議の事前準備): purpose and goal, the
/// parties (companies or departments) and their people, the agenda, the
/// materials and terms, and the to-dos left from the previous meeting.
/// Every part is optional; whatever is filled in helps name speakers and
/// shapes the report.
library;

import 'models.dart';

String _s(Object? v) => v == null ? '' : '$v'.trim();
List _l(Object? v) => v is List ? v : const [];

/// Why the meeting is held.
const prepPurposes = ['share', 'decide', 'align', 'ideas', 'negotiate'];

/// What a person does in the meeting.
const prepRoles = [
  'chair',
  'decider',
  'presenter',
  'secretary',
  'member',
  'observer',
];

/// Which side a party is on.
const prepSides = ['ours', 'theirs', 'other'];

/// What an agenda item is for.
const agendaKinds = ['report', 'discuss', 'decide'];

/// How widely the meeting's content may be shared.
const prepSecrecy = ['', 'internal', 'confidential'];

class PrepPerson {
  PrepPerson({
    this.name = '',
    this.title = '',
    this.role = 'member',
    this.lang = '',
  });

  String name;

  /// Job title (役職), e.g. 部長, Giám đốc.
  String title;

  /// One of [prepRoles].
  String role;

  /// Language the person speaks in the meeting ('' when not known).
  String lang;

  bool get isEmpty => name.trim().isEmpty && title.trim().isEmpty;

  Map<String, dynamic> toJson() => {
    if (name.isNotEmpty) 'name': name,
    if (title.isNotEmpty) 'title': title,
    if (role != 'member') 'role': role,
    if (lang.isNotEmpty) 'lang': lang,
  };

  factory PrepPerson.fromJson(Map j) => PrepPerson(
    name: _s(j['name']),
    title: _s(j['title']),
    role: prepRoles.contains(j['role']) ? j['role'] as String : 'member',
    lang: _s(j['lang']),
  );

  PrepPerson copy() => PrepPerson.fromJson(toJson());
}

/// A company, department or team taking part.
class PrepParty {
  PrepParty({this.name = '', this.side = 'ours', List<PrepPerson>? people})
    : people = people ?? [];

  String name;

  /// One of [prepSides].
  String side;
  List<PrepPerson> people;

  Map<String, dynamic> toJson() => {
    'name': name,
    'side': side,
    if (people.isNotEmpty) 'people': [for (final p in people) p.toJson()],
  };

  factory PrepParty.fromJson(Map j) => PrepParty(
    name: _s(j['name']),
    side: prepSides.contains(j['side']) ? j['side'] as String : 'other',
    people: [
      for (final p in _l(j['people']))
        if (p is Map) PrepPerson.fromJson(p),
    ],
  );
}

class AgendaItem {
  AgendaItem({
    this.title = '',
    this.kind = 'discuss',
    this.owner = '',
    this.minutes = 0,
  });

  String title;

  /// One of [agendaKinds].
  String kind;

  /// Who presents or leads the item.
  String owner;

  /// Planned time; 0 when not set.
  int minutes;

  Map<String, dynamic> toJson() => {
    'title': title,
    'kind': kind,
    if (owner.isNotEmpty) 'owner': owner,
    if (minutes > 0) 'minutes': minutes,
  };

  factory AgendaItem.fromJson(Map j) => AgendaItem(
    title: _s(j['title']),
    kind: agendaKinds.contains(j['kind']) ? j['kind'] as String : 'discuss',
    owner: _s(j['owner']),
    minutes: j['minutes'] is num ? (j['minutes'] as num).toInt() : 0,
  );
}

/// The text of a document uploaded, or pasted, for the meeting (資料).
class PrepDoc {
  PrepDoc({required this.name, required this.text, this.pasted = false});

  /// File name, e.g. "Bao gia.pdf".
  final String name;
  final String text;

  /// Pasted from an email, a chat or notes rather than read from a file.
  final bool pasted;

  Map<String, dynamic> toJson() => {
    'name': name,
    'text': text,
    if (pasted) 'pasted': true,
  };

  factory PrepDoc.fromJson(Map j) => PrepDoc(
    name: _s(j['name']),
    text: _s(j['text']),
    pasted: j['pasted'] == true,
  );
}

class MeetingPrep {
  MeetingPrep({
    this.id = '',
    this.name = '',
    this.purpose = '',
    this.goal = '',
    this.location = '',
    this.secrecy = '',
    List<PrepParty>? parties,
    List<AgendaItem>? agenda,
    this.materials = '',
    List<PrepDoc>? docs,
    List<String>? terms,
    List<String>? carryOver,
    this.consent = false,
    this.updatedAt,
    this.startAt,
    this.minutes = 0,
    this.remind = defaultRemind,
    this.meetingLang = '',
    this.outputLang = '',
    this.meetingType = '',
    this.source = '',
    this.projectId = '',
    this.calendarEvent = '',
    this.usedAt,
  }) : parties = parties ?? [],
       agenda = agenda ?? [],
       docs = docs ?? [],
       terms = terms ?? [],
       carryOver = carryOver ?? [];

  /// Id when saved for later use (a draft or template); '' otherwise.
  String id;

  /// Name of the saved preparation, e.g. "Họp định kỳ với đối tác A".
  String name;

  /// One of [prepPurposes], or '' when not set.
  String purpose;

  /// What must be settled for the meeting to count as a success.
  String goal;
  String location;

  /// One of [prepSecrecy].
  String secrecy;
  List<PrepParty> parties;
  List<AgendaItem> agenda;

  /// Background or pasted materials (資料).
  String materials;

  /// Documents uploaded for the meeting.
  List<PrepDoc> docs;

  /// Names and terms to listen for, e.g. "山田 (やまだ)".
  List<String> terms;

  /// Open to-dos from the previous meeting (前回の宿題).
  List<String> carryOver;

  /// Everyone agreed to the recording (録音の同意).
  bool consent;
  DateTime? updatedAt;

  // ── Set up ahead for one meeting (lịch họp) ───────────────────────────
  // Filled in when the user prepares a meeting for a set time, so at that
  // time one tap on Start records with these choices. '' / null = not set:
  // the usual suggestion from habits is used instead.

  /// When the meeting starts.
  DateTime? startAt;

  /// Planned length in minutes; 0 when not set.
  int minutes;

  /// Minutes before [startAt] that the user is told about the meeting;
  /// 0 at the start, [noRemind] not at all.
  int remind;
  static const defaultRemind = 10;
  static const noRemind = -1;

  /// Spoken language (a code or a mix such as vi+en).
  String meetingLang;

  /// Report language (see reportLangs).
  String outputLang;

  /// Summary template (Meeting.meetingType).
  String meetingType;

  /// The one sound source picked for this meeting (mic or system); empty
  /// records both, like every recording.
  String source;

  /// Project to file the meeting into.
  String projectId;

  /// Name of the calendar event it was made from.
  String calendarEvent;

  /// When a recording was started with it.
  DateTime? usedAt;

  /// Has a time set for one meeting.
  bool get scheduled => startAt != null;

  /// When the meeting should be over: the planned length (or the agenda's,
  /// or an hour).
  DateTime? get endAt {
    final s = startAt;
    if (s == null) return null;
    final m = minutes > 0
        ? minutes
        : plannedMinutes > 0
        ? plannedMinutes
        : 60;
    return s.add(Duration(minutes: m));
  }

  /// Whether a recording already used it for the meeting at [startAt].
  bool get used =>
      usedAt != null &&
      (startAt == null ||
          usedAt!.isAfter(startAt!.subtract(const Duration(hours: 3))));

  /// The preparation without its schedule and recording choices: what a
  /// meeting keeps of it.
  MeetingPrep contentOnly() => copy()
    ..startAt = null
    ..minutes = 0
    ..remind = defaultRemind
    ..meetingLang = ''
    ..outputLang = ''
    ..meetingType = ''
    ..source = ''
    ..projectId = ''
    ..calendarEvent = ''
    ..usedAt = null
    ..id = ''
    ..updatedAt = null;

  Iterable<PrepPerson> get people =>
      parties.expand((p) => p.people).where((p) => !p.isEmpty);

  int get peopleCount => people.length;

  int get partyCount => parties.where((p) => p.name.trim().isNotEmpty).length;

  List<AgendaItem> get agendaItems =>
      agenda.where((a) => a.title.trim().isNotEmpty).toList();

  int get plannedMinutes => agendaItems.fold(0, (s, a) => s + a.minutes);

  /// Nothing that would change the analysis is filled in.
  bool get isEmpty =>
      purpose.isEmpty &&
      goal.trim().isEmpty &&
      location.trim().isEmpty &&
      secrecy.isEmpty &&
      partyCount == 0 &&
      peopleCount == 0 &&
      agendaItems.isEmpty &&
      materials.trim().isEmpty &&
      docs.isEmpty &&
      terms.isEmpty &&
      carryOver.isEmpty;

  /// Names and terms for speech recognition to prefer: people's names and
  /// the terms, with any reading in brackets left off.
  List<String> get listenFor => [
    for (final p in people)
      if (p.name.trim().isNotEmpty) p.name.trim(),
    ...parties.map((p) => p.name.trim()).where((n) => n.isNotEmpty),
    for (final t in terms)
      t.replaceAll(RegExp(r'\s*[(（][^)）]*[)）]'), '').trim(),
  ].where((x) => x.isNotEmpty).toList();

  /// People with a name, as calendar-style attendees, so speaker naming and
  /// exports use them.
  List<Attendee> get attendees => [
    for (final p in people)
      if (p.name.trim().isNotEmpty) Attendee(name: p.name.trim()),
  ];

  Map<String, dynamic> toJson() => {
    if (id.isNotEmpty) 'id': id,
    if (name.isNotEmpty) 'name': name,
    if (purpose.isNotEmpty) 'purpose': purpose,
    if (goal.isNotEmpty) 'goal': goal,
    if (location.isNotEmpty) 'location': location,
    if (secrecy.isNotEmpty) 'secrecy': secrecy,
    if (parties.isNotEmpty) 'parties': [for (final p in parties) p.toJson()],
    if (agenda.isNotEmpty) 'agenda': [for (final a in agenda) a.toJson()],
    if (materials.isNotEmpty) 'materials': materials,
    if (docs.isNotEmpty) 'docs': [for (final d in docs) d.toJson()],
    if (terms.isNotEmpty) 'terms': terms,
    if (carryOver.isNotEmpty) 'carryOver': carryOver,
    if (consent) 'consent': true,
    if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
    if (startAt != null) 'startAt': startAt!.toIso8601String(),
    if (minutes > 0) 'minutes': minutes,
    if (remind != defaultRemind) 'remind': remind,
    if (meetingLang.isNotEmpty) 'meetingLang': meetingLang,
    if (outputLang.isNotEmpty) 'outputLang': outputLang,
    if (meetingType.isNotEmpty) 'meetingType': meetingType,
    if (source.isNotEmpty) 'onlySource': source,
    if (projectId.isNotEmpty) 'projectId': projectId,
    if (calendarEvent.isNotEmpty) 'calendarEvent': calendarEvent,
    if (usedAt != null) 'usedAt': usedAt!.toIso8601String(),
  };

  factory MeetingPrep.fromJson(Map j) => MeetingPrep(
    id: _s(j['id']),
    name: _s(j['name']),
    purpose: prepPurposes.contains(j['purpose']) ? j['purpose'] as String : '',
    goal: _s(j['goal']),
    location: _s(j['location']),
    secrecy: prepSecrecy.contains(j['secrecy']) ? j['secrecy'] as String : '',
    parties: [
      for (final p in _l(j['parties']))
        if (p is Map) PrepParty.fromJson(p),
    ],
    agenda: [
      for (final a in _l(j['agenda']))
        if (a is Map) AgendaItem.fromJson(a),
    ],
    materials: _s(j['materials']),
    docs: [
      for (final d in _l(j['docs']))
        if (d is Map && _s(d['text']).isNotEmpty) PrepDoc.fromJson(d),
    ],
    terms: [
      for (final x in _l(j['terms']))
        if (_s(x).isNotEmpty) _s(x),
    ],
    carryOver: [
      for (final x in _l(j['carryOver']))
        if (_s(x).isNotEmpty) _s(x),
    ],
    consent: j['consent'] == true,
    updatedAt: DateTime.tryParse(_s(j['updatedAt'])),
    startAt: DateTime.tryParse(_s(j['startAt'])),
    minutes: j['minutes'] is num ? (j['minutes'] as num).toInt() : 0,
    remind: j['remind'] is num ? (j['remind'] as num).toInt() : defaultRemind,
    meetingLang: _s(j['meetingLang']),
    outputLang: _s(j['outputLang']),
    meetingType: _s(j['meetingType']),
    // Older versions filled 'source' in from habits, so it says nothing
    // about what the user wants: not read.
    source: _s(j['onlySource']),
    projectId: _s(j['projectId']),
    calendarEvent: _s(j['calendarEvent']),
    usedAt: DateTime.tryParse(_s(j['usedAt'])),
  );

  /// A separate copy that can be edited without touching this one.
  MeetingPrep copy() => MeetingPrep.fromJson(toJson());

  /// Context for the AI, in English like the rest of the prompts. Empty when
  /// nothing is filled in.
  String promptNote({int maxMaterials = 15000}) {
    if (isEmpty) return '';
    const purposeText = {
      'share': 'share information',
      'decide': 'make decisions',
      'align': 'reach agreement between the parties',
      'ideas': 'gather ideas',
      'negotiate': 'negotiate terms',
    };
    const sideText = {
      'ours': "the user's side",
      'theirs': 'the other side',
      'other': 'third party',
    };
    final b = StringBuffer('Meeting preparation by the user (planned, ')
      ..writeln('may differ from what happened):');
    if (purpose.isNotEmpty) b.writeln('- Purpose: ${purposeText[purpose]}.');
    if (goal.trim().isNotEmpty) {
      b.writeln('- Goal (success means): ${goal.trim()}');
    }
    if (location.trim().isNotEmpty) b.writeln('- Place: ${location.trim()}');
    if (secrecy == 'confidential') b.writeln('- Confidential meeting.');
    final named = parties.where(
      (p) => p.name.trim().isNotEmpty || p.people.any((x) => !x.isEmpty),
    );
    if (named.isNotEmpty) {
      b.writeln(
        '- Participants: $partyCount parties, $peopleCount people expected.',
      );
      for (final p in named) {
        final who = [
          for (final x in p.people)
            if (!x.isEmpty)
              [
                if (x.name.trim().isNotEmpty) x.name.trim(),
                if (x.title.trim().isNotEmpty) x.title.trim(),
                if (x.role != 'member') x.role,
                if (x.lang.isNotEmpty) 'speaks ${x.lang}',
              ].join(', '),
        ];
        final label = p.name.trim().isEmpty ? '(unnamed party)' : p.name.trim();
        b.writeln(
          '  * $label (${sideText[p.side]})'
          '${who.isEmpty ? '' : ': ${who.join('; ')}'}',
        );
      }
    }
    final items = agendaItems;
    if (items.isNotEmpty) {
      b.writeln('- Agenda:');
      for (final (i, a) in items.indexed) {
        b.writeln(
          '  ${i + 1}. ${a.title.trim()} [${a.kind}]'
          '${a.owner.trim().isEmpty ? '' : ', led by ${a.owner.trim()}'}'
          '${a.minutes > 0 ? ', ${a.minutes} min' : ''}',
        );
      }
    }
    if (carryOver.isNotEmpty) {
      b.writeln('- Open to-dos from the previous meeting:');
      for (final c in carryOver) {
        b.writeln('  * $c');
      }
    }
    if (terms.isNotEmpty) b.writeln('- Names and terms: ${terms.join(', ')}');
    // What was typed and each document share the room fairly, so one long
    // file does not push out the others.
    final mat = materials.trim();
    final room = shareRoom([
      mat.length,
      for (final d in docs) d.text.length,
    ], maxMaterials);
    String cut(String s, int n) =>
        s.length > n ? '${s.substring(0, n)}… (cut)' : s;
    if (mat.isNotEmpty) b.writeln('- Materials:\n${cut(mat, room.first)}');
    for (final (i, d) in docs.indexed) {
      b.writeln('- Document "${d.name}":\n${cut(d.text, room[i + 1])}');
    }
    b.writeln(
      'Use this to name speakers and their sides, and to follow the agenda. '
      'In the report, say which agenda items were not discussed or left '
      'without a conclusion, whether the goal was reached, and what happened '
      'to the open to-dos. Never treat the plan as something that was said.',
    );
    return b.toString();
  }
}

/// Shares [total] characters between texts of these [lengths]: short ones
/// are kept whole, and the room they leave goes to the longer ones.
List<int> shareRoom(List<int> lengths, int total) {
  final out = List.filled(lengths.length, 0);
  final order = [for (var i = 0; i < lengths.length; i++) i]
    ..sort((a, b) => lengths[a].compareTo(lengths[b]));
  var left = total;
  for (final (done, i) in order.indexed) {
    final fair = left ~/ (order.length - done);
    out[i] = lengths[i] < fair ? lengths[i] : fair;
    left -= out[i];
  }
  return out;
}

/// Splits a text box into list items (one per line, or separated by
/// commas or Japanese commas), dropping blanks and repeats.
List<String> splitItems(String text, {bool commas = true}) {
  final seen = <String>{};
  return [
    for (final raw in text.split(commas ? RegExp(r'[\n,;、，；]') : '\n'))
      if (raw.trim().isNotEmpty && seen.add(raw.trim().toLowerCase()))
        raw.trim(),
  ];
}

/// Reads a pasted list of parties and people, one per line:
///
///     Công ty A:
///     Nguyễn An, Giám đốc
///     Lê Hoa - Thư ký
///     株式会社B：
///     山田 太郎　部長
///
/// A line ending with ':' starts a party; any other line is a person, with
/// the job title after a comma, tab, ' - ', '|' or '/'. A Japanese name and
/// title split by a full-width space work too. People before the first
/// party go into [into] (or a new unnamed party on [side]). Bullets and
/// numbering are dropped.
List<PrepParty> parseRoster(
  String text, {
  String side = 'ours',
  PrepParty? into,
}) {
  final out = <PrepParty>[];
  PrepParty? current = into;
  for (var line in text.split('\n')) {
    line = line.replaceFirst(RegExp(r'^\s*(?:[-*•・●]|\d+[.)、])\s*'), '').trim();
    if (line.isEmpty) continue;
    if (line.endsWith(':') || line.endsWith('：')) {
      current = PrepParty(
        name: line.substring(0, line.length - 1).trim(),
        side: out.isEmpty && into == null ? side : 'theirs',
      );
      out.add(current);
      continue;
    }
    var parts = line.split(RegExp(r'\s*(?:[,，、\t|/]| - | – )\s*'));
    if (parts.length == 1 && line.contains('　')) {
      // 山田 太郎　部長: the last full-width space separates the title.
      final at = line.lastIndexOf('　');
      parts = [line.substring(0, at), line.substring(at + 1)];
    }
    final person = PrepPerson(
      name: parts.first.trim(),
      title: parts
          .skip(1)
          .map((x) => x.trim())
          .where((x) => x.isNotEmpty)
          .join(', '),
    );
    if (person.isEmpty) continue;
    if (current == null) {
      current = PrepParty(side: side);
      out.add(current);
    }
    current.people.add(person);
  }
  return out;
}

/// [old] with the people list typed over as [text] (see [rosterText]):
/// parties and people still in it keep their side, role and language.
List<PrepParty> retypeRoster(List<PrepParty> old, String text) {
  String key(String s) => s.trim().toLowerCase();
  final parties = parseRoster(text);
  for (final p in parties) {
    final was = old.where((x) => key(x.name) == key(p.name)).firstOrNull;
    if (was != null) p.side = was.side;
    for (final x in p.people) {
      final had =
          was?.people.where((o) => key(o.name) == key(x.name)).firstOrNull ??
          old
              .expand((o) => o.people)
              .where((o) => key(o.name) == key(x.name))
              .firstOrNull;
      if (had == null) continue;
      x
        ..role = had.role
        ..lang = had.lang;
    }
  }
  return parties;
}

/// [parties] as text that [parseRoster] reads back: "Party:" then one
/// person per line, "Name, Title".
String rosterText(List<PrepParty> parties) {
  final b = StringBuffer();
  // Without a name to head them, people must come before any named party.
  bool named(PrepParty p) => p.name.trim().isNotEmpty;
  for (final p in [
    ...parties.where((p) => !named(p)),
    ...parties.where(named),
  ]) {
    final people = p.people.where((x) => !x.isEmpty).toList();
    if (p.name.trim().isEmpty && people.isEmpty) continue;
    if (b.isNotEmpty) b.writeln();
    if (p.name.trim().isNotEmpty) b.writeln('${p.name.trim()}:');
    for (final x in people) {
      b.writeln(
        [
          x.name.trim(),
          if (x.title.trim().isNotEmpty) x.title.trim(),
        ].join(', '),
      );
    }
  }
  return b.toString().trimRight();
}
