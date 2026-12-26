import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/legal.dart';
import 'package:meetnote/screens/legal_screen.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _load(Map<String, Object> prefs) async {
  SharedPreferences.setMockInitialValues({'uiLang': 'vi', ...prefs});
  await Settings.instance.load();
}

/// The first-run screen, shown the way main.dart shows it.
Widget _app() => ListenableBuilder(
  listenable: Settings.instance,
  builder: (_, _) => MaterialApp(
    home: legalAccepted()
        ? const Scaffold(body: Text('HOME'))
        : const LegalAcceptScreen(),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every legal text exists in vi, ja and en with the current version', () {
    for (final doc in LegalDoc.values) {
      final counts = <int>{};
      for (final lang in ['vi', 'ja', 'en']) {
        final f = File(doc.asset(lang));
        expect(f.existsSync(), isTrue, reason: f.path);
        final md = f.readAsStringSync();
        final blocks = parseLegal(md);
        expect(blocks.first, isA<LegalTitle>(), reason: f.path);
        // Same sections in every language.
        counts.add(blocks.whereType<LegalHeading>().length);
        // The version line at the top matches legalVersion.
        final versionLine = md.split('\n')[2];
        expect(
          versionLine.contains('$legalVersion'),
          isTrue,
          reason: '${f.path}: $versionLine',
        );
        // Never the old AdMob text: the app shows no ads.
        expect(md.contains('AdMob'), isFalse, reason: f.path);
        // Published by the company, with its address.
        expect(md.contains('G-SS CO.,LTD'), isTrue, reason: f.path);
        expect(md.contains('CEO Tower'), isTrue, reason: f.path);
        // Foreign customers: company details in English, English prevails.
        expect(
          md.contains('GLOBAL SOLUTION SERVICE COMPANY LIMITED'),
          isTrue,
          reason: f.path,
        );
        expect(md.contains('Tầng 18'), isFalse, reason: f.path);
        expect(md.contains('support@wtemple.app'), isTrue, reason: f.path);
      }
      expect(counts.length, 1, reason: '${doc.name} sections differ');
    }
    expect(LegalDoc.terms.asset('ko'), 'assets/legal/terms_en.md');
    expect(LegalDoc.privacy.asset('both'), 'assets/legal/privacy_vi.md');
    // Same page names as tool/legal_pages.py publishes.
    expect(LegalDoc.privacy.url('vi'), '$legalSite/privacy-vi.html');
    expect(LegalDoc.terms.url('ja'), '$legalSite/terms-ja.html');
    expect(LegalDoc.privacy.url('ko'), '$legalSite/privacy.html');
    final pages = File('tool/legal_pages.py').readAsStringSync();
    expect(pages.contains("f'{doc}.html' if lang == 'en'"), isTrue);
  });

  test('the privacy policy names what the features send', () {
    for (final lang in ['vi', 'ja', 'en']) {
      final md = File(LegalDoc.privacy.asset(lang)).readAsStringSync();
      for (final x in [
        'Google ML Kit',
        'android-data-disclosure',
        '25 MB',
        'PDF',
      ]) {
        expect(md, contains(x), reason: '$lang: $x');
      }
    }
  });

  test('parseLegal reads headings, bullets and paragraphs', () {
    final b = parseLegal(
      '# T\n\nVersion 1\n\n## H\n\n- a\n- b\nline one\nline two\n',
    );
    expect(b.map((e) => e.runtimeType.toString()).toList(), [
      'LegalTitle',
      'LegalParagraph',
      'LegalHeading',
      'LegalBullet',
      'LegalBullet',
      'LegalParagraph',
    ]);
    expect(b.last.text, 'line one line two');
  });

  testWidgets('the app waits until every commitment is ticked', (tester) async {
    await tester.runAsync(() => _load({}));
    expect(legalAccepted(), isFalse);
    await tester.pumpWidget(_app());
    expect(find.text('Chào mừng bạn đến với MeetNote'), findsOneWidget);

    FilledButton accept() =>
        tester.widget(find.byKey(const ValueKey('legal_accept')));
    expect(accept().onPressed, isNull);
    for (var i = 0; i < legalCommitments - 1; i++) {
      await tester.ensureVisible(find.byKey(ValueKey('legal_ok_$i')));
      await tester.tap(find.byKey(ValueKey('legal_ok_$i')));
      await tester.pump();
    }
    expect(accept().onPressed, isNull, reason: 'one still unticked');
    final last = find.byKey(ValueKey('legal_ok_${legalCommitments - 1}'));
    await tester.ensureVisible(last);
    await tester.tap(last);
    await tester.pump();
    expect(accept().onPressed, isNotNull);

    final before = DateTime.now();
    await tester.tap(find.byKey(const ValueKey('legal_accept')));
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    expect(find.text('HOME'), findsOneWidget);
    final s = Settings.instance;
    expect(s.legalAccepted, legalVersion);
    expect(s.legalAcceptedAt!.isBefore(before), isFalse);

    // Kept across restarts, with a history line.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('legalAccepted'), legalVersion);
    expect(prefs.getStringList('legalHistory'), hasLength(1));
    await tester.runAsync(Settings.instance.load);
    expect(legalAccepted(), isTrue);
  });

  test('an older accepted version is not enough', () async {
    await _load({'legalAccepted': legalVersion - 1});
    expect(legalAccepted(), isFalse);
    await _load({'legalAccepted': legalVersion});
    expect(legalAccepted(), isTrue);
  });

  testWidgets('the terms open in the interface language', (tester) async {
    await tester.runAsync(() => _load({'uiLang': 'ja'}));
    await tester.pumpWidget(
      const MaterialApp(home: LegalDocScreen(doc: LegalDoc.terms)),
    );
    await tester.runAsync(() async {
      await rootBundle.loadString(LegalDoc.terms.asset('ja'));
    });
    await tester.pump();
    await tester.pump();
    expect(find.text('MeetNote 利用規約'), findsOneWidget);
  });
}
