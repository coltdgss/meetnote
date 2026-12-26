import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/projects.dart';
import 'package:meetnote/screens/my_context_screen.dart';
import 'package:meetnote/services/my_context.dart';
import 'package:meetnote/services/prompts.dart';
import 'package:meetnote/services/sync.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

final now = DateTime(2026, 12, 26, 10);

Meeting mt(
  int daysAgo, {
  Map<String, String> names = const {},
  Map<String, String> side = const {},
  List<String> terms = const [],
  String? type,
  String? customer,
  DateTime? today,
}) => Meeting(
  id: 'm$daysAgo',
  title: 'x',
  createdAt: (today ?? now).subtract(Duration(days: daysAgo)),
  audioFile: 'a.wav',
  status: MeetingStatus.done,
  speakerNames: {...names},
  speakerSide: {...side},
  terms: [...terms],
  meetingType: type,
  prep: customer == null
      ? null
      : MeetingPrep(
          parties: [PrepParty(name: customer, side: 'theirs')],
        ),
);

List<ContextSuggestion> suggest(
  List<Meeting> all, [
  MyContext c = const MyContext(),
  String known = '',
]) => suggestContext(all, ProjectTree(), c, known: known, now: now);

List<String> keys(Iterable<ContextSuggestion> l) => [
  for (final x in l) '${x.remove ? '-' : ''}${x.item.key}',
];

Future<void> load([Map<String, Object> prefs = const {}]) async {
  SharedPreferences.setMockInitialValues({'mixLang': 'vi+ja', ...prefs});
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (call) async => null,
      );
  Settings.instance
    ..myContext = const MyContext()
    ..autoGlossary = true
    ..glossary = '';
  await Settings.instance.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('suggestions', () {
    final three = [
      for (var i = 1; i <= 3; i++)
        mt(
          i,
          names: {'A': 'Trung', 'B': 'Tanaka'},
          side: {'A': 'me', 'B': 'remote'},
          terms: ['Nexus', 'Tanaka'],
          customer: 'ACME (アクメ)',
        ),
    ];

    test('who the user is, the customer, people and terms, once each', () {
      expect(keys(suggest(three)), [
        'name|trung',
        'partner|acme',
        'person|tanaka',
        'term|nexus',
      ]);
      expect(suggest(three).first.meetings, 3);
    });

    test('one meeting is no pattern, and old meetings do not count', () {
      expect(suggest(three.take(1).toList()), isEmpty);
      expect(
        suggest([
          for (var i = 0; i < 5; i++) mt(100 + i, terms: ['Nexus']),
        ]),
        isEmpty,
      );
    });

    test('what is there, refused or in the note is not suggested again', () {
      final c = const MyContext()
          .add([ContextItem(ContextKind.partner, 'Acme')])
          .refuse(['person|tanaka']);
      expect(keys(suggest(three, c, 'Nexus = sản phẩm mới')), ['name|trung']);
    });

    test('the usual kind of meeting', () {
      final l = [for (var i = 1; i <= 4; i++) mt(i, type: 'sales')];
      expect(keys(suggest(l)), ['meetings|sales']);
      expect(
        suggest([for (var i = 1; i <= 4; i++) mt(i, type: 'general')]),
        isEmpty,
      );
    });

    test('at most six, with every kind represented', () {
      final l = [
        for (var i = 1; i <= 3; i++)
          mt(
            i,
            names: {'B': 'Tanaka'},
            terms: [for (var k = 0; k < 20; k++) 'Term $k'],
          ),
      ];
      final r = suggest(l);
      expect(r, hasLength(maxSuggestions));
      expect(r.first.item.kind, ContextKind.person);
    });

    test('an old suggested entry no longer used is proposed for removal; '
        'what the user typed is not', () {
      final old = now.subtract(const Duration(days: 200));
      final c = const MyContext().add([
        ContextItem(ContextKind.partner, 'Old Co', at: old, learned: true),
        ContextItem(ContextKind.partner, 'Typed Co', at: old),
      ]);
      final l = [for (var i = 1; i <= 5; i++) mt(i)];
      final r = suggest(l, c);
      expect(keys(r), ['-partner|old co']);
      // Kept: not asked again for a while. Agreed: gone, not refused.
      final kept = answerSuggestions(c, r, {}, now: now);
      expect(kept.has(ContextKind.partner, 'Old Co'), isTrue);
      expect(suggest(l, kept), isEmpty);
      final gone = answerSuggestions(c, r, {...r}, now: now);
      expect(gone.has(ContextKind.partner, 'Old Co'), isFalse);
      expect(gone.refused, isEmpty);
      // A few meetings say nothing about what is no longer used.
      expect(suggest(l.take(4).toList(), c), isEmpty);
    });

    test('answers: ticked is added, unticked never comes back', () {
      final r = suggest(three);
      final c = answerSuggestions(const MyContext(), r, {r[1]}, now: now);
      expect(c.items.map((x) => x.key), ['partner|acme']);
      expect(suggest(three, c), isEmpty);
    });
  });

  group('weekly', () {
    test('on by itself for three months, then only when chosen', () async {
      await load();
      final s = Settings.instance;
      final start = s.myContext.since!;
      expect(s.contextWeeklyAt(start.add(const Duration(days: 80))), isTrue);
      expect(s.contextWeeklyAt(start.add(const Duration(days: 93))), isFalse);
      await s.setBool('contextWeekly', true);
      expect(s.contextWeeklyAt(start.add(const Duration(days: 400))), isTrue);
      await s.setBool('contextWeekly', false);
      expect(s.contextWeeklyAt(start), isFalse);
      // Kept, and the start does not move when the app opens again.
      await s.load();
      expect(s.contextWeekly, isFalse);
      expect(s.myContext.since, start);
      s.contextWeekly = null;
    });

    test('learning turned off turns the automatic months off too', () async {
      await load({'autoGlossary': false});
      expect(Settings.instance.contextWeeklyAt(DateTime.now()), isFalse);
    });

    test('once a week', () {
      expect(suggestionsDue(null, now), isTrue);
      expect(
        suggestionsDue(now.subtract(const Duration(days: 6)), now),
        isFalse,
      );
      expect(
        suggestionsDue(now.subtract(const Duration(days: 7)), now),
        isTrue,
      );
      // A clock once set wrong does not stop it for years.
      expect(suggestionsDue(now.add(const Duration(days: 900)), now), isTrue);
    });
  });

  test('reaches the prompts and speech recognition', () async {
    await load({'glossary': 'PLX = sản phẩm'});
    final s = Settings.instance;
    await s.setMyContext(
      s.myContext.add([
        ContextItem(ContextKind.role, 'pm'),
        ContextItem(ContextKind.partner, 'ACME'),
        ContextItem(ContextKind.report, 'numbers'),
      ]),
    );
    final p = transcriptForPrompt(mt(1), glossary: s.contextText);
    expect(p, contains('- Role: project manager'));
    expect(p, contains('- Customers and partners: ACME'));
    expect(p, contains('PLX = sản phẩm'));
    expect(p, isNot(contains('every figure')));
    expect(s.myContext.reportRule(), contains('every figure'));
    expect(sttKeyterms(s.hearingText, const []), ['PLX', 'ACME']);
    // Nothing filled in: the prompt is as before.
    await s.setMyContext(const MyContext());
    expect(s.contextText, 'PLX = sản phẩm');
    expect(s.myContext.reportRule(), '');
  });

  test('every choice has a name and a prompt text', () {
    for (final k in ContextKind.values) {
      expect(l10nKeys, contains('ctx_k_${k.name}'));
      for (final x in k.choices) {
        final key = k == ContextKind.meetings ? 'type_$x' : 'ctx_${k.name}_$x';
        expect(l10nKeys, contains(key));
        final c = const MyContext().add([ContextItem(k, x)]);
        expect('${c.promptNote()}${c.reportRule()}', isNot(contains('null')));
      }
    }
    expect(
      contextMeetings.toSet(),
      meetingTypes.toSet().difference({'general', 'custom'}),
    );
  });

  group('two devices', () {
    Map<String, dynamic> j(List<String> partners, {List<String>? refused}) =>
        MyContext(
          items: [
            for (final x in partners) ContextItem(ContextKind.partner, x),
          ],
          refused: {...?refused},
          since: now,
        ).toJson();
    List<String> texts(Object? c) => [
      for (final x in MyContext.fromJson(c).items) x.text,
    ];

    test('both additions stay, a removal stays removed', () {
      final r = mergeContext(j(['A', 'B']), j(['A', 'C']), base: j(['A', 'X']));
      expect(texts(r), ['A', 'B', 'C']);
      final s = mergeContext(
        j([], refused: ['partner|a']),
        j(['A']),
        base: j(['A']),
      );
      expect(texts(s), isEmpty);
      expect(s['refused'], ['partner|a']);
    });

    test('the earlier start counts', () {
      final older = const MyContext().withSince(DateTime(2026, 9)).toJson();
      final r = MyContext.fromJson(mergeContext(j([]), older));
      expect(r.since, DateTime(2026, 9));
    });

    test('an app that does not know the context does not wipe it', () {
      final r = mergeLearned(
        {
          'myContext': j(['A']),
        },
        {'glossary': 'x'},
        base: {
          'myContext': j(['A']),
        },
      );
      expect(texts(r['myContext']), ['A']);
      expect(jsonDecode(jsonEncode(r)), isA<Map>());
    });

    test('damaged or newer data is skipped', () {
      final c = MyContext.fromJson({
        'items': [
          {'kind': 'future', 'text': 'x'},
          {'kind': 'role', 'text': 'astronaut'},
          5,
          {'kind': 'term', 'text': 'Nexus'},
        ],
        'since': 'nonsense',
      });
      expect(c.items.map((x) => x.text), ['Nexus']);
      expect(c.since, isNull);
    });
  });

  group('page', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('ctx');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => dir.path,
          );
    });
    tearDown(() => dir.delete(recursive: true));

    testWidgets('home card opens the page; agreeing fills it, undo empties it, '
        'and the card is gone for the week', (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await load();
      final s = Settings.instance;
      final today = DateTime.now();
      final list = [
        for (var i = 1; i <= 3; i++)
          mt(i, customer: 'ACME', terms: ['Nexus'], today: today),
      ];
      await tester.runAsync(() async {
        for (final m in list) {
          await MeetingStore.instance.save(m);
        }
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ContextSuggestCard(meetings: list)),
        ),
      );
      expect(find.text('ACME, Nexus'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ctx_home')));
      final offered = find.byKey(const ValueKey('ctx_suggestions'));
      for (var i = 0; i < 200 && offered.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      expect(offered, findsOneWidget);
      // Nothing is added before the user agrees.
      expect(s.myContext.isEmpty, isTrue);
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Nexus'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('ctx_apply')));
      await tester.pumpAndSettle();
      expect(s.myContext.items.map((x) => x.text), ['ACME']);
      expect(s.myContext.refused, {'term|nexus'});
      expect(s.contextCheckedAt, isNotNull);
      await tester.tap(find.text(t('undo')));
      await tester.pumpAndSettle();
      expect(s.myContext.isEmpty, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ctx_home')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('choices are one tap, a removed name can be undone', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await load({
        'contextWeekly': false,
        'myContext': jsonEncode(
          const MyContext().add([
            ContextItem(ContextKind.person, 'Tanaka'),
          ]).toJson(),
        ),
      });
      final s = Settings.instance;
      await tester.pumpWidget(const MaterialApp(home: MyContextScreen()));
      await tester.tap(find.byKey(const ValueKey('ctx_role_pm')));
      await tester.pumpAndSettle();
      expect(s.myContext.has(ContextKind.role, 'pm'), isTrue);
      await tester.tap(find.byTooltip(t('delete')));
      await tester.pumpAndSettle();
      expect(s.myContext.has(ContextKind.person, 'Tanaka'), isFalse);
      await tester.tap(find.text(t('undo')));
      await tester.pumpAndSettle();
      expect(s.myContext.has(ContextKind.person, 'Tanaka'), isTrue);
      await tester.tap(find.byKey(const ValueKey('ctx_add_company')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('ctx_text')), 'G-SS');
      await tester.tap(find.widgetWithText(FilledButton, t('ctx_add')));
      await tester.pumpAndSettle();
      expect(s.myContext.has(ContextKind.company, 'G-SS'), isTrue);
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
      s.contextWeekly = null;
    });
  });
}
