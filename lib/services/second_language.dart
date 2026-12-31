/// A report in two languages where the main model writes one and the light
/// model translates it into the other.
///
/// Writing every sentence twice with the main model costs about half as much
/// again. The commercial edition's server decides (`report_translate`, off
/// until the Owner has compared both ways); without it the main model writes
/// both, as in the full edition.
library;

import 'package:flutter/foundation.dart';

import '../edition.dart';
import '../languages.dart';
import '../models.dart';
import '../settings.dart';
import 'account.dart';
import 'llm.dart';
import 'translate.dart';
import 'usage.dart' show UsageLimitException;
import 'verify.dart';

/// The two languages of [m]'s report, the one to write first and the one to
/// translate it into, or null when the report is written in one go.
({String write, String add})? translatedPair(Meeting m, Settings s) {
  if (!isPlayEdition || !(Account.instance.state?.reportTranslate ?? false)) {
    return null;
  }
  final pair = reportLangs(
    reportLangFor(m.outputLang ?? s.outputLang, m.meetingLang),
  );
  if (pair.length != 2) return null;
  // Written in the language of the meeting where that is one of the two:
  // nothing is then translated twice.
  return m.meetingLang == pair[1]
      ? (write: pair[1], add: pair[0])
      : (write: pair[0], add: pair[1]);
}

/// The language the models are told to write [m]'s report in.
String writeLangFor(Meeting m, Settings s) =>
    translatedPair(m, s)?.write ??
    reportLangFor(m.outputLang ?? s.outputLang, m.meetingLang);

/// [report], written in the first language of [translatedPair], with the
/// second one added to every text, in the order of the pair. Texts in [keep]
/// have both already. Null when it could not be translated.
Future<Map<String, dynamic>?> addSecondLanguage(
  Meeting m,
  Settings s,
  Map<String, dynamic> report, {
  Set<String> keep = const {},
}) async {
  final pair = translatedPair(m, s);
  if (pair == null) return null;
  final texts = [
    for (final x in textsOf(report))
      if (!keep.contains(x)) x,
  ];
  if (texts.isEmpty) return report;
  Future<Map<String, String>> ask(List<String> part, {bool redo = false}) =>
      translateList(
        Analyzer.fromSettings(
          s,
          fast: !redo,
          meeting: m,
          part: 'second_language',
          redo: redo,
        ),
        part,
        pair.add,
      );

  var done = <String, String>{};
  try {
    done = await ask(texts);
  } catch (e) {
    if (isOffline(e) || e is UsageLimitException) return null;
    debugPrint('second language: the fast model failed: $e');
  }
  // A figure that changed on the way is the mistake that matters most.
  final wrong = [
    for (final x in texts)
      if (done[x] == null || !sameNumbers(x, done[x]!)) x,
  ];
  if (wrong.isNotEmpty) {
    try {
      done = {...done, ...await ask(wrong, redo: true)};
    } catch (e) {
      debugPrint('second language not written again: $e');
      return null;
    }
  }
  final writtenFirst =
      pair.write ==
      reportLangs(reportLangFor(m.outputLang ?? s.outputLang, m.meetingLang))
          .first;
  return replaceTexts(report, (x) {
    final other = done[x];
    if (other == null || other == x) return x;
    return writtenFirst ? '$x\n$other' : '$other\n$x';
  });
}
