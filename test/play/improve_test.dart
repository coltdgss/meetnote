/// Sharing to improve the app: optional, off at first, and only single
/// words from transcripts made on the device. Run with:
/// flutter test --dart-define=MEETNOTE_PLAY=true test/play
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/edition.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/improve_screen.dart';
import 'package:meetnote/screens/legal_screen.dart';
import 'package:meetnote/services/account.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/improve.dart';
import 'package:meetnote/services/people.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  if (!isPlayEdition) {
    test('the commercial edition', () {}, skip: 'needs MEETNOTE_PLAY=true');
    return;
  }

  final asked = <(String, Map<String, dynamic>)>[];
  var status = 200;
  final improve = Improve.instance;

  Future<void> start([Map<String, Object> prefs = const {}]) async {
    SharedPreferences.setMockInitialValues({'uiLang': 'en', ...prefs});
    asked.clear();
    status = 200;
    Account.instance.reset();
    await Settings.instance.load();
    await Account.instance.load();
    await improve.load();
  }

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('improve');
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir.path,
    );
    m.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (c) async => c.method == 'read' ? 'key-1' : null,
    );
    httpClient = MockClient((r) async {
      asked.add((
        r.url.path,
        r.body.isEmpty ? {} : jsonDecode(r.body) as Map<String, dynamic>,
      ));
      final body = switch (r.url.path) {
        '/v1/words' => {
          'fixes': {
            'vi': {'hộp đồng': 'hợp đồng', 'báo giã': 'báo giá'},
          },
        },
        '/v1/ideas' => {'id': 'ab12cd34ef'},
        _ => {'ok': true},
      };
      return http.Response.bytes(utf8.encode(jsonEncode(body)), status);
    });
    await PeopleStore.instance.load();
  });

  Meeting meeting({String stt = 'local', String secrecy = ''}) =>
      Meeting(
          id: 'm1',
          title: 'Secret plan',
          createdAt: DateTime(2026, 12, 29),
          audioFile: '',
        )
        ..meetingLang = 'vi'
        ..sttProvider = stt
        ..prep = MeetingPrep(secrecy: secrecy)
        ..speakerNames = {'A': 'hương lan'}
        ..segments = [
          Segment(speaker: 'A', text: 'ký hộp đồng', start: 0, end: 1),
        ];

  Future<void> fix(Meeting m, [String w = 'hộp đồng', String r = 'hợp đồng']) =>
      improve.corrected(m, m.segments.first, w, r);

  /// As if everything waiting had waited its day.
  void age() => improve.waiting = [
    for (final w in improve.waiting)
      SharedWord(
        w.lang,
        w.wrong,
        w.right,
        w.at.subtract(const Duration(days: 2)),
      ),
  ];
  Iterable<Map<String, dynamic>> to(String path) =>
      asked.where((a) => a.$1 == path).map((a) => a.$2);

  test('nothing is kept or sent until the user turns it on', () async {
    await start();
    expect(improve.on, isFalse);
    await fix(meeting());
    await improve.rated(meeting(), good: true);
    await improve.sync();
    expect(improve.waiting, isEmpty);
    expect(asked.map((a) => a.$1), ['/v1/words']);
  });

  test('sends the word alone, after a day, with the consent', () async {
    await start();
    await improve.setOn(true);
    await improve.sync();
    await fix(meeting());
    await fix(meeting());
    await improve.sync();
    expect(to('/v1/improve'), isEmpty);
    expect(improve.waiting, hasLength(1));
    age();
    await improve.rated(meeting(), good: false, problem: 'words');
    await improve.sync();
    final sent = to('/v1/improve').single;
    expect(sent['words'], [
      {'lang': 'vi', 'wrong': 'hộp đồng', 'right': 'hợp đồng'},
    ]);
    expect(sent['ratings'], [
      {'lang': 'vi', 'result': 'words'},
    ]);
    expect(sent['terms'], improveTerms);
    expect(sent['agreed_on'], matches(r'^\d{4}-\d\d-\d\d$'));
    expect(sent['sharer'], matches(r'^[0-9a-f]{32}$'));
    expect(jsonEncode(sent), isNot(contains('Secret')));
    // Survives a restart, and is not sent twice.
    await improve.load();
    expect(improve.on, isTrue);
    expect(improve.waiting, isEmpty);
    expect(improve.sent, hasLength(1));
    await fix(meeting());
    expect(improve.waiting, isEmpty);
  });

  test('never from an online service or a confidential meeting', () async {
    await start();
    await improve.setOn(true);
    for (final m in [
      meeting(stt: 'soniox'),
      meeting(stt: 'assemblyai'),
      meeting(secrecy: 'confidential'),
    ]) {
      await fix(m);
      await improve.rated(m, good: true);
    }
    expect(improve.waiting, isEmpty);
    age();
    await improve.sync();
    expect(to('/v1/improve'), isEmpty);
  });

  test('leaves out names, numbers and addresses', () async {
    await start({
      'knownPeople': ['minh tuấn'],
      'glossary': 'dự án sao mai',
    });
    await improve.setOn(true);
    for (final (w, r) in const [
      ('hương lang', 'hương lan'), // a speaker of this meeting
      ('minh tuất', 'minh tuấn'), // a known person
      ('sao may', 'sao mai'), // in the glossary
      ('nguyên văn', 'Nguyễn Văn'), // written like a name
      ('phòng 12', 'phòng mười hai'),
      ('a còng', 'a@b'),
    ]) {
      await fix(meeting(), w, r);
    }
    expect(improve.waiting, isEmpty);
    expect(mayShareWord('kpi ai', 'KPI', const []), isTrue);
    expect(mayShareWord('会儀', '会議', const ['田中']), isTrue);
    expect(mayShareWord('他中さん', '田中さん', const ['田中']), isFalse);
  });

  test('turning it off takes everything back, also when offline', () async {
    await start();
    await improve.setOn(true);
    await improve.sync();
    await fix(meeting());
    age();
    await improve.sync();
    final sharer = to('/v1/improve').single['sharer'];
    await fix(meeting(), 'báo giã', 'báo giá');
    status = 500;
    await expectLater(improve.takeBack(), throwsA(isA<ApiException>()));
    expect(improve.on, isFalse);
    expect(improve.waiting, isEmpty);
    expect(improve.forgetting, isTrue);
    await improve.load();
    status = 200;
    asked.clear();
    await improve.sync();
    expect(to('/v1/improve/forget').single, {'sharer': sharer});
    expect(improve.forgetting, isFalse);
    expect(improve.sent, isEmpty);
    // Turned on again: another number.
    await improve.setOn(true);
    await improve.sync();
    await fix(meeting());
    age();
    await improve.sync();
    expect(to('/v1/improve').single['sharer'], isNot(sharer));
  });

  test("everybody gets the accepted words; the user's own win", () async {
    await start();
    await improve.sync();
    final s = Settings.instance;
    await s.setLearnedFixes({'báo giã': 'bảo giá'});
    expect(fixesFor(s, 'vi'), {'hộp đồng': 'hợp đồng', 'báo giã': 'bảo giá'});
    expect(fixesFor(s, 'ja'), s.learnedFixes);
    expect(fixesFor(s, 'auto'), s.learnedFixes);
    await s.setLearnedFixes({});
  });

  Future<void> show(WidgetTester tester, Widget w, {double scale = 1}) async {
    tester.view.physicalSize = const Size(960, 1920); // 320 dp wide
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: w,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String key) async {
    final f = find.byKey(ValueKey(key));
    if (f.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        f,
        200,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> acceptTerms(WidgetTester tester) async {
    for (var i = 0; i < legalCommitments; i++) {
      await tap(tester, 'legal_ok_$i');
    }
  }

  testWidgets('first run: accepting the terms shares nothing by itself', (
    tester,
  ) async {
    await tester.runAsync(start);
    await show(tester, const LegalAcceptScreen());
    await acceptTerms(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('improve_offer_counts')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    for (final s in tester.widgetList<SwitchListTile>(
      find.byType(SwitchListTile),
    )) {
      expect(s.value, isFalse);
    }
    await tester.runAsync(() => tap(tester, 'legal_accept'));
    expect(Settings.instance.legalAccepted, greaterThan(0));
    expect(improve.on, isFalse);
    expect(Account.instance.shareCounts, isFalse);
  });

  testWidgets('first run: what the user turned on is kept', (tester) async {
    await tester.runAsync(start);
    await show(tester, const LegalAcceptScreen());
    await tap(tester, 'improve_offer_words');
    await tap(tester, 'improve_offer_more');
    expect(find.text(t('improve_never')), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(improve.on, isFalse, reason: 'only with the terms accepted');
    await tester.drag(find.byType(ListView), const Offset(0, 2000));
    await tester.pumpAndSettle();
    await acceptTerms(tester);
    await tester.runAsync(() => tap(tester, 'legal_accept'));
    expect(improve.on, isTrue);
    expect(improve.agreedAt, isNotNull);
    expect(Account.instance.shareCounts, isFalse);
  });

  testWidgets('a waiting word can be taken out', (tester) async {
    await tester.runAsync(() async {
      await start();
      await improve.setOn(true);
      await fix(meeting());
    });
    await show(tester, const ImproveScreen());
    final word = find.text('hộp đồng → hợp đồng');
    await tester.scrollUntilVisible(
      word,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(word, findsNothing);
    expect(improve.waiting, isEmpty);
  });

  testWidgets('a suggestion is sent with its topic, and can be sent again '
      'when that failed', (tester) async {
    await tester.runAsync(start);
    await show(tester, const Scaffold(body: IdeaButton()));
    await tap(tester, 'send_idea');
    await tester.tap(find.text(t('idea_report')));
    await tester.enterText(find.byType(TextField), 'More templates');
    await tester.pumpAndSettle();
    status = 500;
    await tap(tester, 'idea_send');
    expect(find.text(t('air_failed')), findsOneWidget);
    status = 200;
    await tap(tester, 'idea_send');
    expect(to('/v1/ideas').last, {'topic': 'report', 'text': 'More templates'});
    expect(find.textContaining('ab12cd34ef'), findsOneWidget);
  });

  testWidgets('fits a narrow phone with large text in every language', (
    tester,
  ) async {
    for (final lang in const ['en', 'vi', 'ja', 'de', 'es', 'ko', 'pt', 'zh']) {
      await tester.runAsync(() => start({'uiLang': lang}));
      await show(tester, const LegalAcceptScreen(), scale: 1.3);
      await tap(tester, 'improve_offer_more');
      expect(tester.takeException(), isNull, reason: lang);
      await show(tester, const ImproveScreen(), scale: 1.3);
      expect(tester.takeException(), isNull, reason: lang);
      await show(tester, const Scaffold(body: IdeaButton()), scale: 1.3);
      await tap(tester, 'send_idea');
      expect(tester.takeException(), isNull, reason: lang);
    }
  });
}
