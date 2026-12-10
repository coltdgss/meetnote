/// Suggests saved people when the user names a speaker: the best match
/// first, by voice, the AI's guess, the meeting's calendar invitees, how
/// often and how lately the person was in meetings, and the typed text.
library;

import '../models.dart';
import '../search.dart';
import 'people.dart';
import 'voice_match.dart';

/// How often and when a name was last given to a speaker.
class NameUse {
  NameUse(this.count, this.last);
  int count;
  DateTime last;
}

/// Counts the speaker names used in [meetings], skipping [exceptId].
Map<String, NameUse> nameUses(Iterable<Meeting> meetings, {String? exceptId}) {
  final out = <String, NameUse>{};
  for (final m in meetings) {
    if (m.id == exceptId) continue;
    for (final n in {...m.speakerNames.values.map((x) => x.trim())}) {
      if (n.isEmpty) continue;
      final u = out[foldText(n)];
      if (u == null) {
        out[foldText(n)] = NameUse(1, m.createdAt);
      } else {
        u.count++;
        if (m.createdAt.isAfter(u.last)) u.last = m.createdAt;
      }
    }
  }
  return out;
}

/// Names of the people invited to [m], from its calendar event, if any.
List<String> invitedNames(Meeting m) {
  final list = m.toJson()['attendees'];
  if (list is! List) return const [];
  return [
    for (final a in list)
      if (a is Map)
        for (final x in [a['name'], '${a['email'] ?? ''}'.split('@').first])
          if (x is String && x.trim().isNotEmpty) x.trim(),
  ];
}

/// A voice this close is worth showing as a hint, below the sure match.
const voiceSuggestFloor = voiceThreshold - .1;

class SpeakerSuggestion {
  SpeakerSuggestion(this.name, {this.person});
  final String name;
  final Person? person;

  /// Cosine similarity of the speaker's voice with the person's samples.
  double? voice;
  bool aiGuess = false;
  bool invited = false;
  bool usedHere = false;
  NameUse? use;
  double score = 0;

  /// Has a reason to be suggested beyond being saved.
  bool get strong =>
      (voice != null && voice! >= voiceThreshold) || aiGuess || invited;
}

/// Ranks saved names for speaker [label] of [m], best first. [query] is
/// what the user typed (case and Vietnamese accents ignored): names that do
/// not contain it are left out. [taken] are names already given to other
/// speakers of this meeting.
List<SpeakerSuggestion> suggestSpeakers({
  required Meeting m,
  required String label,
  required List<Person> people,
  List<String> knownNames = const [],
  Map<String, NameUse> uses = const {},
  List<String> invited = const [],
  Set<String> taken = const {},
  String query = '',
  DateTime? now,
}) {
  now ??= DateTime.now();
  final q = foldText(query.trim());
  final byKey = <String, SpeakerSuggestion>{};
  for (final p in people) {
    if (p.name.trim().isEmpty) continue;
    byKey.putIfAbsent(
      foldText(p.name.trim()),
      () => SpeakerSuggestion(p.name.trim(), person: p),
    );
  }
  // Names known from earlier meetings or the glossary, newest first.
  for (final n in knownNames) {
    if (n.trim().isEmpty) continue;
    byKey.putIfAbsent(foldText(n.trim()), () => SpeakerSuggestion(n.trim()));
  }
  final print = m.speakerPrints[label];
  final guess = foldText(m.speakerGuesses[label] ?? '');
  final invitedKeys = {for (final n in invited) foldText(n)};
  final takenKeys = {for (final n in taken) foldText(n.trim())};
  final recentRank = {
    for (var i = 0; i < knownNames.length; i++) foldText(knownNames[i]): i,
  };

  final out = <SpeakerSuggestion>[];
  for (final e in byKey.entries) {
    final key = e.key;
    final s = e.value;
    var score = 0.0;
    if (q.isNotEmpty) {
      if (!key.contains(q)) continue;
      // Typed the start of the name or of one of its words.
      final words = key.split(RegExp(r'\s+'));
      score += key.startsWith(q)
          ? 30
          : words.any((w) => w.startsWith(q))
          ? 20
          : 5;
    }
    final embs = s.person?.embeddings ?? const <List<double>>[];
    if (print != null && embs.isNotEmpty) {
      s.voice = cosine(print, meanEmbedding(embs));
      // A close voice outweighs everything else.
      if (s.voice! >= voiceSuggestFloor) score += s.voice! * 120;
    }
    if (guess.isNotEmpty &&
        (guess == key || guess.contains(key) || key.contains(guess))) {
      s.aiGuess = true;
      score += 45;
    }
    if (invitedKeys.any(
      (i) => i == key || i.contains(key) || key.contains(i),
    )) {
      s.invited = true;
      score += 35;
    }
    final u = uses[key];
    if (u != null) {
      s.use = u;
      score += (u.count > 10 ? 10 : u.count) * 2;
      final days = now.difference(u.last).inDays;
      if (days <= 30) score += 10 - days / 3;
    }
    final r = recentRank[key];
    if (r != null) score += r < 10 ? 10 - r.toDouble() : 0;
    if (s.person != null) score += 3;
    if (takenKeys.contains(key)) {
      s.usedHere = true;
    }
    s.score = score;
    out.add(s);
  }
  out.sort((a, b) {
    // Names already given to another speaker go last.
    if (a.usedHere != b.usedHere) return a.usedHere ? 1 : -1;
    final c = b.score.compareTo(a.score);
    return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return out;
}
