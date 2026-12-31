/// The director's report in the commercial edition. Run with:
/// flutter test --dart-define=MEETNOTE_PLAY=true test/play
library;

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/edition.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/meeting_screen.dart';
import 'package:meetnote/services/export.dart';
import 'package:meetnote/services/account.dart';
import 'package:meetnote/services/docx.dart';
import 'package:meetnote/services/exec_report.dart';
import 'package:meetnote/services/follow_up.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/llm.dart';
import 'package:meetnote/services/pdf_export.dart';
import 'package:meetnote/services/pipeline.dart';
import 'package:meetnote/services/prompts.dart';
import 'package:meetnote/services/verify.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

final answer = {
  'title': 'Online booking for Harlow Dental: scope, price and terms',
  'participants': 'Brightpath: Dana, Marcus. Harlow Dental: Helen, Raj.',
  'written_for': 'Written from the side of Brightpath (assumed).',
  'conclusion': 'Phase 1 is agreed at £76,500. The board still has to approve.',
  'background': 'The clinics lose bookings by phone.',
  'figures': [
    {
      'item': 'Price of phase 1',
      'figure': '£76,500',
      'note': 'Agreed, board approval pending',
      'seg': 2,
    },
  ],
  'topics': [
    {
      'topic': 'Price and payment',
      'detail': 'Helen asked for 20/40/40 to spread the cost.',
      'result': 'Dana takes it to the board.',
    },
  ],
  'decisions_needed': [
    {
      'issue': 'Payment schedule 20/40/40',
      'status': 'Asked by the client | not yet approved',
      'proposal': 'Approve with written acceptance criteria.',
    },
  ],
  'agreed': ['Pilot on 22/03 in Leeds and York.'],
  'risks': [
    {
      'risk': 'Backup location unknown.',
      'impact': 'Delay',
      'action': 'Confirm before 14/01.',
    },
  ],
  'next_steps': [
    {'task': 'Send the revised proposal', 'owner': 'Dana', 'due': '18/01'},
    {'task': 'Tell the clinic managers', 'owner': '', 'due': ''},
  ],
  'listen_again': [
    {'seg': 2, 'text': '140,000 or 210,000 records?'},
    {'seg': 99, 'text': 'No such line.'},
  ],
};

final segments = [
  Segment(speaker: 'A', text: 'Hello', start: 0, end: 2),
  Segment(speaker: 'B', text: 'Records', start: 75, end: 80),
];

/// The smallest answer that has the shape of [schema].
Object? sample(Map schema) => switch (schema['type']) {
  'object' => {
    for (final e in (schema['properties'] as Map).entries)
      e.key: sample(e.value as Map),
  },
  'array' => [sample(schema['items'] as Map)],
  'integer' => 1,
  'boolean' => true,
  _ => (schema['enum'] as List?)?.first ?? 'x',
};

/// [v] with every quote a real one and [text] for all other words.
Object? fill(Object? v, {required String quote, required String text}) =>
    switch (v) {
      Map() => {
        for (final e in v.entries)
          e.key: e.key == 'quote' && e.value is String
              ? quote
              : fill(e.value, quote: quote, text: text),
      },
      List() => [for (final x in v) fill(x, quote: quote, text: text)],
      'x' => text,
      _ => v,
    };

Meeting meeting({Object? exec, String lang = 'en'}) => Meeting(
  id: 'm1',
  title: 'Harlow',
  createdAt: DateTime(2027, 1, 12, 10),
  audioFile: 'audio.ogg',
  durationSec: 3600,
  status: MeetingStatus.done,
  meetingLang: 'en',
  outputLang: lang,
  segments: segments,
  analysis: {'overview': <String, dynamic>{}, 'exec': ?exec},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  if (!isPlayEdition) {
    test('the commercial edition', () {}, skip: 'needs MEETNOTE_PLAY=true');
    return;
  }

  late Directory dir;
  final asked = <Map<String, dynamic>>[];
  var status = 200;
  // Answers that miss their shape as long as it is only told in words.
  var sloppy = false;
  // The server has the mix of two models on, and what goes wrong in it.
  var mix = false;
  var plan = 'pro';

  // The light model translates the second language, and gets figures wrong.
  var translate = false;
  var wrongFigure = false;

  // The main model fails too, not only the light one.
  var failsAll = false;
  var invents = <String>{};
  var fails = <String>{};
  void Function(Map<String, dynamic> body)? onAsk;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('exec');
    MeetingStore.instance.useRoot(dir);
    asked.clear();
    status = 200;
    sloppy = false;
    mix = false;
    plan = 'pro';
    translate = false;
    wrongFigure = false;
    invents = {};
    fails = {};
    failsAll = false;
    onAsk = null;
    Account.instance.state = null;
    SharedPreferences.setMockInitialValues({'uiLang': 'en'});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (c) async => null,
        );
    for (final name in const [
      'plugins.flutter.io/path_provider',
      'com.ryanheise.just_audio.methods',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            MethodChannel(name),
            (c) async =>
                name.endsWith('path_provider') ? dir.path : <String, Object?>{},
          );
    }
    await Settings.instance.load();
    httpClient = MockClient((r) async {
      http.Response json(Object? b, [int s = 200]) => http.Response.bytes(
        utf8.encode(jsonEncode(b)),
        s,
        headers: {'content-type': 'application/json'},
      );
      if (r.url.path == '/v1/register') return json({'token': 'k'});
      if (r.url.path == '/v1/me') {
        return json({
          'plan': plan,
          'minutes_used': 0,
          'minutes_limit': 450,
          'pro_minutes': 450,
          'trial_minutes': 120,
          'flags': {
            'ai': true,
            'report_mix': mix,
            'report_translate': translate,
          },
        });
      }
      if (r.url.path != '/v1/ai') return json({});
      asked.add(jsonDecode(r.body) as Map<String, dynamic>);
      if (status != 200) {
        return json({
          'error': {'message': 'bad'},
        }, status);
      }
      final body = asked.last;
      onAsk?.call(body);
      // The director's report is the quickest to come back.
      if (mix && body['part'] != 'exec') {
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
      if ((failsAll || body['fast'] == true) && fails.contains(body['part'])) {
        return json({
          'error': {'message': 'no'},
        }, 400);
      }
      final list = body['part'] == 'second_language'
          ? jsonDecode('${body['user']}') as List
          : null;
      final part = [
        overviewPart,
        ...reportParts,
        synthesisPart,
        mixedSummary,
      ].where((p) => '${body['task']}'.startsWith(p.task)).firstOrNull;
      final text = sloppy && body['schema'] == null
          ? 'Here is the report.'
          : jsonEncode(
              list != null
                  ? {
                      'items': [
                        for (final x in list)
                          wrongFigure && body['fast'] == true
                              ? 'JA 98765'
                              : 'JA $x',
                      ],
                    }
                  : part == null
                  ? {'exec': answer}
                  : fill(
                      sample(part.schema),
                      quote: 'Records',
                      text:
                          body['fast'] == true && invents.contains(body['part'])
                          ? 'It costs 98765'
                          : '${body['part']}${body['redo'] == true ? ' again' : ''}',
                    ),
            );
      final events = [
        {
          'type': 'message_start',
          'message': {'content': [], 'usage': {}},
        },
        {
          'type': 'content_block_start',
          'index': 0,
          'content_block': {'type': 'text', 'text': ''},
        },
        {
          'type': 'content_block_delta',
          'index': 0,
          'delta': {'type': 'text_delta', 'text': text},
        },
        {'type': 'content_block_stop', 'index': 0},
        {
          'type': 'message_delta',
          'delta': {'stop_reason': 'end_turn'},
        },
        {'type': 'message_stop'},
      ];
      return http.Response.bytes(
        utf8.encode(
          events
              .map((e) => 'event: ${e['type']}\ndata: ${jsonEncode(e)}\n\n')
              .join(),
        ),
        200,
        headers: {'content-type': 'text/event-stream'},
      );
    });
    await Account.instance.load();
  });
  tearDown(() {
    httpClient = http.Client();
    dir.deleteSync(recursive: true);
  });

  test('points to hear again get the time of their line', () {
    final again = execFrom(answer, segments)!['listen_again'] as List;
    expect(again.map((e) => e['time']), [fmtTime(75), '']);
    expect(execFrom({'conclusion': ' '}, segments), isNull);
    expect(execFrom('text', segments), isNull);
  });

  test('Word and PDF files hold real tables', () async {
    final md = execMarkdown(meeting(exec: execFrom(answer, segments)));
    // The column mark inside a cell would split it in two.
    expect(md, contains('Asked by the client / not yet approved'));
    expect(md, contains('| Tell the clinic managers | — | — |'));
    final zip = ZipDecoder().decodeBytes(
      markdownToDocx(md, title: 'x', compact: true),
    );
    final xml = utf8.decode(
      zip.files.firstWhere((f) => f.name == 'word/document.xml').content
          as List<int>,
    );
    expect('<w:tbl>'.allMatches(xml), hasLength(3));
    expect(md, contains('Agreed, board approval pending [${fmtTime(75)}]'));
    expect(md, contains('**${t('exec_result')}:** Dana takes it'));
    // A report written before the new sections prints without them.
    final old = {...answer}
      ..remove('figures')
      ..remove('topics')
      ..remove('background');
    final oldMd = execMarkdown(meeting(exec: execFrom(old, segments)));
    expect(oldMd, isNot(contains(t('exec_figures'))));
    expect(oldMd, contains(t('exec_agreed')));
    expect(xml, isNot(contains('|--')));
    final pdf = await markdownToPdf(
      md.replaceAll(RegExp('[→—]'), '-'), // Not in the built-in font.
      fonts: PdfFonts.builtIn(),
      title: 'x',
    );
    expect(latin1.decode(pdf.sublist(0, 4)), '%PDF');
  });

  test('an older meeting gets its report, and nothing else changes', () async {
    await MeetingStore.instance.save(meeting());
    expect(await Pipeline.instance.writeExecReport('m1'), isTrue);
    expect(asked, hasLength(1));
    final m = (await MeetingStore.instance.load('m1'))!;
    expect(execOf(m)!['conclusion'], answer['conclusion']);
    expect(m.analysis!.keys, containsAll(['overview', 'exec']));
    expect(m.title, 'Harlow');
  });

  test('a new meeting has the report once it is analysed', () async {
    await MeetingStore.instance.save(meeting());
    await Pipeline.instance.process('m1', transcribe: false);
    final m = (await MeetingStore.instance.load('m1'))!;
    expect(m.error, isNull);
    expect(execOf(m)!['title'], answer['title']);
    expect(m.timings, contains('exec'));
    // Every part reads the transcript from the same cache: same start, no
    // schema of its own, and nothing sent before the first part is back.
    expect(asked, hasLength(7));
    for (final k in ['system', 'user', 'mode', 'cache', 'schema']) {
      expect({for (final b in asked) b[k]}, hasLength(1), reason: k);
    }
    expect(asked.first['cache'], isTrue);
    expect(asked.first['schema'], isNull);
    expect(asked.first['task'], startsWith(overviewPart.task));
    expect(asked.where((b) => '${b['task']}'.contains('⟦exec ')), hasLength(1));
  });

  test('an answer without its shape is asked again with the schema', () async {
    sloppy = true;
    await MeetingStore.instance.save(meeting());
    await Pipeline.instance.process('m1', transcribe: false);
    final m = (await MeetingStore.instance.load('m1'))!;
    expect(m.error, isNull);
    expect(execOf(m)!['title'], answer['title']);
    expect(asked.where((b) => b['schema'] != null), hasLength(7));
  });

  group('a report in two languages:', () {
    Future<Meeting> run({String? spoken}) async {
      await Account.instance.refresh();
      final m = meeting()
        ..analysis = null
        ..outputLang = 'both'
        ..meetingLang = spoken;
      await MeetingStore.instance.save(m);
      asked.clear();
      await Pipeline.instance.process('m1', transcribe: false);
      return (await MeetingStore.instance.load('m1'))!;
    }

    Iterable<Map<String, dynamic>> second() =>
        asked.where((b) => b['part'] == 'second_language');

    test('the main model writes both while the switch is off', () async {
      final m = await run();
      expect(m.error, isNull);
      expect(second(), isEmpty);
      expect(asked.first['system'], contains('in Japanese'));
      expect(m.analysis!['report_lang'], 'both');
    });

    test('the light model adds the second one once it is on', () async {
      translate = true;
      final m = await run();
      expect(m.error, isNull);
      expect(asked.first['system'], contains('in Vietnamese.'));
      expect(asked.first['system'], isNot(contains('Japanese.')));
      expect(second(), hasLength(1));
      expect(second().single['fast'], isTrue);
      // No transcript goes along: only the finished texts.
      expect(second().single['user'], isNot(contains('[#')));
      final title = '${answer['title']}';
      expect(execOf(m)!['title'], '$title\nJA $title');
      expect(m.analysis!['report_lang'], 'both');
      // Written again, nothing is translated twice.
      asked.clear();
      await Pipeline.instance.process('m1', transcribe: false);
      final again = (await MeetingStore.instance.load('m1'))!;
      expect(execOf(again)!['title'], '$title\nJA $title');
      expect(jsonEncode(again.analysis), isNot(contains('JA JA')));
    });

    test('a Japanese meeting is written in Japanese first', () async {
      translate = true;
      final m = await run(spoken: 'ja');
      expect(asked.first['system'], contains('in Japanese.'));
      final title = '${answer['title']}';
      // Vietnamese still stands above.
      expect(execOf(m)!['title'], 'JA $title\n$title');
    });

    test('a changed figure is translated again by the main model', () async {
      translate = true;
      wrongFigure = true;
      final m = await run();
      expect(second(), hasLength(2));
      expect(second().last['fast'], isNot(isTrue));
      expect(second().last['redo'], isTrue);
      expect(jsonEncode(m.analysis), isNot(contains('98765')));
    });

    test('without a translation the report stays in one language', () async {
      translate = true;
      fails = {'second_language'};
      failsAll = true;
      final m = await run();
      expect(m.error, isNull);
      expect(m.analysis!['report_lang'], 'vi');
      expect(execOf(m)!['title'], answer['title']);
    });
  });

  test('Plus gets the summary and the details, and asks for no more', () async {
    plan = 'plus';
    await Account.instance.refresh();
    await MeetingStore.instance.save(meeting());
    await Pipeline.instance.process('m1', transcribe: false);
    final m = (await MeetingStore.instance.load('m1'))!;
    expect(m.error, isNull);
    expect({for (final b in asked) b['part']}, {'summary', 'details'});
    expect(m.analysis!['summary'], isNotEmpty);
    expect(m.analysis!['risks'], isNotEmpty);
    expect(execOf(m), isNull);
    expect(m.analysis!['logic'], isNull);
    expect(m.analysis!['timeline'], isNull);
    // Its files have no empty chapter for what the plan leaves out.
    expect(meetingMarkdown(m), isNot(contains('/10')));
  });

  group('two models share the report:', () {
    Future<Meeting> run() async {
      mix = true;
      await Account.instance.refresh();
      final m = meeting();
      // The first analysis of this meeting.
      m.analysis = null;
      m.liveChunks = [LiveChunk(start: 0, end: 80, notes: 'Dana greets.')];
      await MeetingStore.instance.save(m);
      asked.clear();
      await Pipeline.instance.process('m1', transcribe: false);
      return (await MeetingStore.instance.load('m1'))!;
    }

    Iterable<String> sent([bool? fast]) => [
      for (final b in asked)
        if (fast == null || b['fast'] == fast)
          '${b['part']}${b['redo'] == true ? '!' : ''}',
    ];

    test('the main one writes what the director reads', () async {
      final m = await run();
      expect(m.error, isNull);
      expect(sent(false), ['exec', 'summary']);
      expect(sent(true), unorderedEquals(['details', 'logic', 'timeline']));
      expect(
        m.analysis!.keys,
        containsAll([
          'exec',
          for (final p in [overviewPart, ...reportParts]) ...p.keys,
        ]),
      );
      // The summary finds the transcript in the cache of the first request.
      final [exec, summary] = asked.where((b) => b['fast'] == false).toList();
      for (final k in ['system', 'user', 'mode', 'cache', 'schema']) {
        expect(summary[k], exec[k], reason: k);
      }
      // Names from the notes go to the parts, never to the director's report.
      expect(exec['task'], isNot(contains('Dana greets')));
      for (final b in asked.where((b) => b['part'] != 'exec')) {
        expect(b['task'], contains('Dana greets'), reason: '${b['part']}');
      }
    });

    test('the director sees the report before the rest is written', () async {
      // The object the screen shows while the meeting is worked on.
      Meeting? live;
      onAsk = (_) async => live ??= await MeetingStore.instance.load('m1');
      final seen = <Set<String>>[];
      void look() {
        if (live?.analysis case final a?) seen.add({...a.keys});
      }

      Pipeline.instance.addListener(look);
      addTearDown(() => Pipeline.instance.removeListener(look));
      await run();
      expect(seen.first, contains('exec'));
      expect(seen.first, isNot(contains('summary')));
      expect(seen.last, containsAll(['exec', 'summary', 'timeline']));
    });

    test('a part with an invented number is written again, once', () async {
      invents = {'details'};
      final m = await run();
      expect(m.error, isNull);
      expect(sent().where((x) => x == 'details!'), hasLength(1));
      expect(sent().where((x) => x.endsWith('!')), ['details!']);
      expect(asked.singleWhere((b) => b['redo'] == true)['fast'], isFalse);
      expect((m.analysis!['risks'] as List).first['text'], 'details again');
    });

    test(
      'a part the light model cannot write comes from the main one',
      () async {
        fails = {'logic'};
        final m = await run();
        expect(m.error, isNull);
        expect(sent(), contains('logic!'));
        expect(m.analysis!['recommendations'], ['logic again']);
      },
    );
  });

  test('numbers nobody said are found, dates worked out are not', () {
    final said = [
      Segment(
        speaker: 'A',
        text: 'It is 76,500 pounds, next Friday',
        start: 0,
        end: 5,
      ),
    ];
    List<String> found(String conclusion) {
      final a = verifyAnalysis({
        'exec': {
          'conclusion': conclusion,
          'next_steps': [
            {'task': 'x', 'owner': 'y', 'due': '99'},
          ],
          'listen_again': [
            {'seg': 1, 'text': '55 or 76?'},
          ],
        },
      }, said);
      return [...?((a['exec'] as Map)['unseen'] as List?)?.cast<String>()];
    }

    expect(found('It costs £76,500.'), isEmpty);
    expect(found('It costs £81,200 and 40%.'), ['81200', '40']);
    for (final date in [
      'by 22/03',
      'by 2027-03-22',
      'on 22 March 2027',
      'on March 22nd, 2027',
      'am 22. März 2027',
      'el 22 de marzo de 2027',
      'ngày 22 tháng 3 năm 2027',
      '2027年3月22日',
      '3월 22일',
      'at 14:30',
    ]) {
      expect(found('Agreed: $date.'), isEmpty, reason: date);
    }
    expect(found('We need 45 days'), ['45']);
    final f = partFaults({
      'logic': {
        'score': 7,
        'overall': '7 out of 10, but 33 claims',
        'arguments': [
          {'seg': 1, 'quote': 'never said this at all', 'claim': 'x'},
        ],
      },
    }, said);
    expect(f.quotes, 1);
    expect(f.numbers, ['33']);
  });

  test('the shape check knows every schema of the report', () {
    for (final schema in [
      execSchema,
      followUpSchema,
      for (final p in [overviewPart, ...reportParts, synthesisPart]) p.schema,
    ]) {
      expect(fitsSchema(sample(schema), schema), isTrue);
      expect(fitsSchema(const {}, schema), isFalse);
    }
    final decisions = reportParts.first.schema;
    final bad = sample(decisions) as Map;
    ((bad['decisions'] as List).first as Map)['status'] = 'maybe';
    expect(fitsSchema(bad, decisions), isFalse);
  });

  test('a failed report leaves the meeting as it was', () async {
    status = 400;
    await MeetingStore.instance.save(meeting());
    expect(await Pipeline.instance.writeExecReport('m1'), isFalse);
    expect(execOf((await MeetingStore.instance.load('m1'))!), isNull);
  });

  Future<void> open(WidgetTester tester, {double textScale = 1}) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: MeetingScreen(key: UniqueKey(), meetingId: 'm1'),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('the report is the first thing a meeting shows', (tester) async {
    await tester.runAsync(
      () =>
          MeetingStore.instance.save(meeting(exec: execFrom(answer, segments))),
    );
    for (final lang in const ['en', 'vi', 'ja', 'de', 'es', 'ko', 'pt', 'zh']) {
      SharedPreferences.setMockInitialValues({'uiLang': lang});
      await tester.runAsync(Settings.instance.load);
      for (final scale in [1.0, 1.3]) {
        await open(tester, textScale: scale);
        expect(tester.takeException(), isNull, reason: '$lang $scale');
        expect(find.byType(Tab), findsNWidgets(5));
        expect(find.text(answer['title'] as String), findsOneWidget);
        for (final heading in [
          'exec_figures',
          'exec_topics',
          'exec_decide',
          'exec_next',
          'exec_again',
        ]) {
          await tester.scrollUntilVisible(
            find.text(t(heading)),
            200,
            scrollable: find
                .descendant(
                  of: find.byKey(const ValueKey('exec_report')),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
        }
        expect(tester.takeException(), isNull, reason: '$lang $scale');
      }
    }
  });

  testWidgets('AI content can be reported from the report and the menu', (
    tester,
  ) async {
    await tester.runAsync(
      () =>
          MeetingStore.instance.save(meeting(exec: execFrom(answer, segments))),
    );
    await open(tester);
    await tester.scrollUntilVisible(
      find.text(t('air_button')),
      300,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('exec_report')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text(t('air_button')));
    await tester.pumpAndSettle();
    expect(find.text(t('air_title')), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    // A menu of its own on the computer that runs the tests.
    await tester.tap(find.byIcon(Icons.auto_awesome_outlined));
    await tester.pumpAndSettle();
    final item = find.widgetWithText(PopupMenuItem<String>, t('air_button'));
    await tester.ensureVisible(item);
    await tester.pumpAndSettle();
    await tester.tap(item);
    await tester.pumpAndSettle();
    expect(find.text(t('air_title')), findsOneWidget);
  });

  testWidgets('with Plus the summary opens first, and Premium parts say so', (
    tester,
  ) async {
    plan = 'plus';
    await tester.runAsync(() async {
      await Account.instance.refresh();
      await MeetingStore.instance.save(meeting());
    });
    await open(tester);
    final card = find.byKey(const ValueKey('premium_part'));
    expect(card, findsNothing);
    final tabs = DefaultTabController.of(
      tester.element(find.byType(TabBarView)),
    );
    expect(tabs.index, 1);
    for (final i in [0, 2, 3]) {
      tabs.animateTo(i);
      await tester.pumpAndSettle();
      expect(card, findsOneWidget, reason: 'tab $i');
    }
  });

  testWidgets('a meeting without it offers to write it', (tester) async {
    await tester.runAsync(() => MeetingStore.instance.save(meeting()));
    await open(tester);
    expect(find.text(t('exec_missing')), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text(t('exec_write')));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(answer['title'] as String), findsOneWidget);
  });
}
