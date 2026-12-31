/// Sharing that makes the app better for everybody (commercial edition).
///
/// Only after the user turned it on: the words they corrected in a
/// transcript made on this device, and their rating of such a transcript.
/// Never audio, a whole sentence or a name the app knows. A correction waits
/// a day on the device, so the user can take it out, and turning sharing off
/// deletes what was sent. In return every install gets the corrections the
/// publisher accepted (server/src/improve.ts), shared or not.
///
/// Transcripts of online speech services and texts written by AI are left
/// out: their providers' terms forbid learning from what they produce.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../edition.dart';
import '../languages.dart';
import '../models.dart';
import '../settings.dart';
import 'account.dart';
import 'people.dart';

/// Version of the wording the user agrees to (improve_* strings and the
/// privacy policy). Raise it when more is shared: sharing then stops until
/// they agree again.
const improveTerms = 1;

/// What a suggestion is about, as the server knows it.
const ideaTopics = ['transcript', 'translation', 'report', 'other'];

/// A corrected word on its way to the server, or already there.
class SharedWord {
  const SharedWord(this.lang, this.wrong, this.right, this.at);
  final String lang;
  final String wrong;
  final String right;
  final DateTime at;

  Map<String, dynamic> toJson() => {
    'lang': lang,
    'wrong': wrong,
    'right': right,
    'at': at.toIso8601String(),
  };

  static SharedWord fromJson(Map j) => SharedWord(
    '${j['lang']}',
    '${j['wrong']}',
    '${j['right']}',
    DateTime.parse('${j['at']}'),
  );

  bool same(String w, String r) => wrong == w && right == r;
}

/// The language of [s] in [m]; null when it is not certain.
String? _langOf(Meeting m, Segment s) {
  final own = spokenParts(s.lang);
  if (own.length == 1) return own.single;
  final all = spokenParts(m.wholeLang ?? Settings.instance.meetingLang);
  return all.length == 1 ? all.single : null;
}

/// Whether anything about [m]'s transcript may be shared at all.
bool _shareable(Meeting m) =>
    m.sttProvider == 'local' && m.prep?.secrecy != 'confidential';

final _notWords = RegExp(r'[\p{N}@/\\\n]', unicode: true);

/// A word written like a name: a capital, then small letters. Words in
/// capitals only (KPI) are fine.
final _likeName = RegExp(r'\p{Lu}\p{M}*\p{Ll}', unicode: true);

/// Whether a corrected word may leave the device: short, no digits or
/// addresses, not written like a name and none of [names] in it.
bool mayShareWord(String wrong, String right, Iterable<String> names) {
  for (final x in [wrong, right]) {
    if (x.length < 2 || x.length > 50) return false;
    if (_notWords.hasMatch(x) || _likeName.hasMatch(x)) return false;
    if (x.split(RegExp(r'\s+')).length > 6) return false;
    final low = x.toLowerCase();
    for (final raw in names) {
      final n = raw.trim().toLowerCase();
      if (n.length < 2) continue;
      if (low.contains(n) || n.contains(low)) return false;
    }
  }
  return true;
}

/// Every name of a person, company or project the app knows about.
Future<List<String>> _knownNames(Meeting m) async {
  final s = Settings.instance;
  return [
    ...s.knownPeople,
    ...m.speakerNames.values,
    for (final p in m.prep?.parties ?? const []) ...[
      p.name,
      for (final x in p.people) x.name,
    ],
    for (final p in await PeopleStore.instance.load()) p.name,
    // The glossary and "My context": names, products, their own terms.
    ...s.hearingText.split(RegExp(r'[\n,;、，]')),
  ];
}

class Improve extends ChangeNotifier {
  Improve._();
  static final Improve instance = Improve._();

  /// How long a correction waits on the device.
  static const hold = Duration(days: 1);
  static const _maxWaiting = 200, _maxSent = 100, _batch = 50;

  SharedPreferences? _prefs;
  Future<void>? _sending;

  bool _on = false;
  DateTime? agreedAt;
  List<SharedWord> waiting = [];
  List<SharedWord> sent = [];
  List<Map<String, dynamic>> _ratings = [];

  /// The random number this install shares under, made when first needed.
  String? _sharer;

  /// Sharing was turned off, but the server could not be told yet.
  bool _forget = false;

  /// Accepted corrections for everybody, by language.
  Map<String, Map<String, String>> _fixes = {};

  /// Whether the user lets the app share corrections and ratings. Off until
  /// they turn it on.
  bool get on => isPlayEdition && _on;

  /// Turned off, and the server still holds what was sent.
  bool get forgetting => _forget;

  Future<void> load() async {
    final p = _prefs = await SharedPreferences.getInstance();
    _on = (p.getInt('improveTerms') ?? 0) == improveTerms;
    agreedAt = DateTime.tryParse(p.getString('improveAt') ?? '');
    _sharer = p.getString('improveSharer');
    _forget = p.getBool('improveForget') ?? false;
    List<T> list<T>(String key, T Function(Map) make) {
      try {
        return [
          for (final j in jsonDecode(p.getString(key) ?? '[]') as List)
            make(j as Map),
        ];
      } catch (_) {
        return [];
      }
    }

    waiting = list('improveWaiting', SharedWord.fromJson);
    sent = list('improveSent', SharedWord.fromJson);
    _ratings = list('improveRatings', Map<String, dynamic>.from);
    try {
      _fixes = _parseFixes(jsonDecode(p.getString('commonFixes') ?? '{}'));
    } catch (_) {
      _fixes = {};
    }
  }

  static Map<String, Map<String, String>> _parseFixes(Object? j) => {
    for (final e in (j as Map).entries)
      '${e.key}': Map<String, String>.from(e.value as Map),
  };

  Future<void> _save() async {
    final p = _prefs!;
    String list(List<SharedWord> l) =>
        jsonEncode([for (final w in l) w.toJson()]);
    await p.setInt('improveTerms', _on ? improveTerms : 0);
    if (agreedAt case final at?) {
      await p.setString('improveAt', at.toIso8601String());
    } else {
      await p.remove('improveAt');
    }
    if (_sharer case final s?) {
      await p.setString('improveSharer', s);
    } else {
      await p.remove('improveSharer');
    }
    await p.setBool('improveForget', _forget);
    await p.setString('improveWaiting', list(waiting));
    await p.setString('improveSent', list(sent));
    await p.setString('improveRatings', jsonEncode(_ratings));
    notifyListeners();
  }

  /// Turns sharing on, or off and takes back what was sent.
  Future<void> setOn(bool v) async {
    if (!isPlayEdition || v == _on) return;
    _on = v;
    if (v) {
      agreedAt = DateTime.now();
    } else {
      agreedAt = null;
      waiting = [];
      _ratings = [];
      _forget = _sharer != null;
    }
    await _save();
    unawaited(sync());
  }

  /// The user changed [wrong] to [right] in line [s] of [m].
  Future<void> corrected(
    Meeting m,
    Segment s,
    String wrong,
    String right,
  ) async {
    if (!on || !_shareable(m)) return;
    final lang = _langOf(m, s);
    if (lang == null) return;
    if (!mayShareWord(wrong, right, await _knownNames(m))) return;
    if (!on) return;
    if ([...waiting, ...sent].any((w) => w.same(wrong, right))) return;
    waiting = [...waiting, SharedWord(lang, wrong, right, DateTime.now())];
    if (waiting.length > _maxWaiting) {
      waiting = waiting.sublist(waiting.length - _maxWaiting);
    }
    await _save();
  }

  /// Takes a waiting correction out: undone, or the user does not want it
  /// sent.
  Future<void> drop(String wrong, String right) async {
    final n = waiting.length;
    waiting = [
      for (final w in waiting)
        if (!w.same(wrong, right)) w,
    ];
    if (waiting.length != n) await _save();
  }

  /// The user rated [m]'s transcript.
  Future<void> rated(Meeting m, {required bool good, String? problem}) async {
    if (!on || !_shareable(m) || m.segments.isEmpty) return;
    final lang = _langOf(m, m.segments.first);
    if (lang == null) return;
    _ratings = [
      ..._ratings,
      {'lang': lang, 'result': good ? 'good' : problem ?? 'bad'},
    ];
    if (_ratings.length > _batch) {
      _ratings = _ratings.sublist(_ratings.length - _batch);
    }
    await _save();
  }

  /// Sends what is due and fetches the common corrections. Never fails:
  /// what could not be sent waits for the next start.
  Future<void> sync() => _sending ??= _sync().whenComplete(() {
    _sending = null;
    // Turned off while something was on its way.
    if (_forget && _forgetError == null) unawaited(sync());
  });

  Object? _forgetError;

  /// Turns sharing off and waits until the server has deleted everything.
  /// Throws when it cannot be reached; it is then tried again later.
  Future<void> takeBack() async {
    await setOn(false);
    await sync();
    if (_forget) await sync();
    if (_forget) throw _forgetError ?? StateError('not deleted');
  }

  Future<void> _sync() async {
    if (!isPlayEdition || _prefs == null) return;
    _forgetError = null;
    try {
      if (_forget) {
        try {
          await Account.instance.postJson('improve/forget', {
            'sharer': _sharer,
          });
        } catch (e) {
          _forgetError = e;
          rethrow;
        }
        _forget = false;
        _sharer = null;
        sent = [];
        await _save();
      }
      await _send();
    } catch (e) {
      debugPrint('improve not sent: $e');
    }
    await _fetchFixes();
  }

  Future<void> _send() async {
    if (!on) return;
    final due = DateTime.now().subtract(hold);
    final words = [
      for (final w in waiting)
        if (!w.at.isAfter(due)) w,
    ].take(_batch).toList();
    final ratings = _ratings;
    if (words.isEmpty && ratings.isEmpty) return;
    final sharer = _sharer ??= [
      for (var i = 0; i < 16; i++)
        Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    // Kept first: without it nothing could be taken back.
    await _save();
    await Account.instance.postJson('improve', {
      'sharer': sharer,
      'agreed_on': (agreedAt ?? DateTime.now())
          .toUtc()
          .toIso8601String()
          .substring(0, 10),
      'terms': improveTerms,
      'words': [
        for (final w in words)
          {'lang': w.lang, 'wrong': w.wrong, 'right': w.right},
      ],
      'ratings': ratings,
    });
    if (!on) return;
    waiting = [
      for (final w in waiting)
        if (!words.contains(w)) w,
    ];
    _ratings = [
      for (final r in _ratings)
        if (!ratings.contains(r)) r,
    ];
    sent = [...sent, ...words];
    if (sent.length > _maxSent) sent = sent.sublist(sent.length - _maxSent);
    await _save();
  }

  /// Once a day.
  Future<void> _fetchFixes() async {
    final p = _prefs!;
    final today = DateTime.now().toIso8601String().substring(0, 10);
    if (p.getString('commonFixesDay') == today) return;
    try {
      final j = await Account.instance.getJson('words');
      _fixes = _parseFixes(j['fixes']);
      await p.setString('commonFixes', jsonEncode(j['fixes']));
      await p.setString('commonFixesDay', today);
    } catch (e) {
      debugPrint('common fixes not fetched: $e');
    }
  }

  /// The accepted corrections for a meeting spoken in [lang]. The user's own
  /// come after them and win.
  Map<String, String> commonFixes(String? lang) => isPlayEdition
      ? {for (final l in spokenParts(lang)) ...?_fixes[l]}
      : const {};
}

/// What is put right in a fresh transcript: the common corrections, then
/// what this user taught the app.
Map<String, String> fixesFor(Settings s, String? lang) {
  final common = Improve.instance.commonFixes(lang);
  if (common.isEmpty) return s.learnedFixes;
  return {
    for (final e in common.entries)
      if (!s.learnedFixes.containsKey(e.key)) e.key: e.value,
    ...s.learnedFixes,
  };
}
