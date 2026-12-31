import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote_lite/i18n.dart';
import 'package:meetnote_lite/langs.dart';
import 'package:meetnote_lite/main.dart' show directional, materialLocale;
import 'package:meetnote_lite/packs.dart';
import 'package:meetnote_lite/screens/settings_screen.dart' show guideLanguages;

/// Every text the app shows must exist in every display language, with the
/// same {placeholders}, and every language needs a guide.
void main() {
  final codes = [for (final l in uiLanguages) l.code];
  Map<String, String> load(String c) =>
      (jsonDecode(File('assets/i18n/$c.json').readAsStringSync()) as Map)
          .cast<String, String>();

  test('all keys used in lib/ exist in every language', () {
    final used = <String>{};
    final re = RegExp(r"""\bt\('([a-z0-9_.]+)'""");
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      for (final m in re.allMatches(f.readAsStringSync())) {
        used.add(m.group(1)!);
      }
    }
    // Pack names are looked up by id.
    for (final id in ['speaker', 'vi', 'dolphin', 'qwen']) {
      used.addAll(['pack.$id.title', 'pack.$id.about']);
    }
    for (final c in codes) {
      final missing = used.difference(load(c).keys.toSet());
      expect(missing, isEmpty, reason: '$c.json is missing $missing');
    }
  });

  test('languages have the same keys and placeholders', () {
    final vi = load('vi');
    final ph = RegExp(r'\{[a-z]+\}');
    Set<String> holes(String s) => ph.allMatches(s).map((m) => m[0]!).toSet();
    for (final c in codes.skip(1)) {
      final other = load(c);
      expect(other.keys.toSet(), vi.keys.toSet(), reason: c);
      for (final k in vi.keys) {
        expect(holes(other[k]!), holes(vi[k]!), reason: '$c: $k');
      }
    }
  });

  test('the guide exists in its languages; the others fall back to English', () {
    for (final c in guideLanguages) {
      expect(File('assets/guide/$c.md').existsSync(), isTrue, reason: c);
    }
    for (final c in ['vi', 'en']) {
      expect(File('assets/legal/privacy_$c.md').existsSync(), isTrue);
      expect(File('assets/legal/terms_$c.md').existsSync(), isTrue);
    }
  });

  test('display languages are exactly the meeting languages, one file each', () {
    final files = {
      for (final f in Directory('assets/i18n').listSync())
        f.uri.pathSegments.last.replaceAll('.json', ''),
    };
    expect(files, {for (final l in langs) l.code});
    expect(langs.length, greaterThanOrEqualTo(50));
    expect({for (final l in langs) l.code}.length, langs.length);
  });

  test('every meeting language can be transcribed by at least one pack', () {
    final packed = {...packVi.languages, ...dolphinLangs, ...qwenLangs};
    for (final l in langs) {
      expect(packed.contains(l.code), isTrue, reason: l.code);
    }
    // And no pack language is missing from the list.
    expect(packed.difference({for (final l in langs) l.code}), isEmpty);
  });

  test('only Vietnamese, Japanese and English are marked reviewed', () {
    for (final l in uiLanguages) {
      expect(l.machineTranslated, !{'vi', 'ja', 'en'}.contains(l.code), reason: l.code);
    }
  });

  test('phone locales map to display languages', () {
    expect(uiLanguageFor('zh', countryCode: 'HK'), 'yue');
    expect(uiLanguageFor('zh', countryCode: 'CN'), 'zh');
    expect(uiLanguageFor('tl'), 'fil');
    expect(uiLanguageFor('in'), 'id');
    expect(uiLanguageFor('xx'), 'en');
  });

  test('Flutter has built-in texts for every display language it is given', () {
    for (final l in langs) {
      for (final d in GlobalMaterialLocalizations.delegates) {
        expect(d.isSupported(materialLocale(l.code)), isTrue, reason: l.code);
      }
    }
  });

  for (final code in ['ar', 'fa', 'ur', 'ps', 'ug', 'vi', 'ja']) {
    testWidgets('layout direction for $code', (tester) async {
      TextDirection? seen;
      await tester.pumpWidget(MaterialApp(
        locale: materialLocale(code),
        supportedLocales: [materialLocale(code)],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => directional(code, child),
        home: Builder(builder: (context) {
          seen = Directionality.of(context);
          return const Scaffold(body: Text('MeetNote Lite'));
        }),
      ));
      expect(
        seen,
        rtlLanguages.contains(code) ? TextDirection.rtl : TextDirection.ltr,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
