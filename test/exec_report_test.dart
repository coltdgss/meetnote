/// The director's report: a tab of the meeting, a Word and a PDF file.
library;

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/meeting_screen.dart';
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
  'written_for': 'Written for the director of Brightpath (assumed).',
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

/// [text] the way it stands inside a JSON request.
String _asJson(String text) {
  final j = jsonEncode(text);
  return j.substring(1, j.length - 1);
}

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

  late Directory dir;
  final asked = <Map<String, dynamic>>[];
  var status = 200;

  /// Requests to Gemini, for the free plan.
  var gemini = 0;
  // Answers that miss their shape as long as it is only told in words.
  var sloppy = false;
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('exec');
    MeetingStore.instance.useRoot(dir);
    asked.clear();
    status = 200;
    gemini = 0;
    sloppy = false;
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
    await Settings.instance.set('plan', 'paid');
    await Settings.instance.set('llmProvider', 'claude');
    await Settings.instance.setKey(ApiKey.anthropic, 'k');
    httpClient = MockClient((r) async {
      http.Response json(Object? b, [int s = 200]) => http.Response.bytes(
        utf8.encode(jsonEncode(b)),
        s,
        headers: {'content-type': 'application/json'},
      );
      final sent = jsonDecode(r.body) as Map<String, dynamic>;
      if (r.url.host.contains('googleapis')) {
        gemini++;
        final part = [
          overviewPart,
          ...reportParts,
          synthesisPart,
        ].where((p) => jsonEncode(sent).contains(_asJson(p.task))).firstOrNull;
        return json({
          'candidates': [
            {
              'finishReason': 'STOP',
              'content': {
                'parts': [
                  {
                    'text': jsonEncode(
                      part == null ? {'exec': answer} : sample(part.schema),
                    ),
                  },
                ],
              },
            },
          ],
        });
      }
      final [Map user, ...rest] =
          ((sent['messages'] as List).single as Map)['content'] as List;
      final out = sent['output_config'] as Map;
      final body = <String, Object?>{
        'system': sent['system'],
        'user': user['text'],
        'cache': user['cache_control'] != null,
        'task': rest.isEmpty ? null : (rest.single as Map)['text'],
        'schema': (out['format'] as Map?)?['schema'],
        'mode': out['effort'],
        'model': sent['model'],
        'most': sent['max_tokens'],
      };
      asked.add(body);
      if (status != 200) {
        return json({
          'error': {'message': 'bad'},
        }, status);
      }
      final part = [
        overviewPart,
        ...reportParts,
        synthesisPart,
      ].where((p) => '${body['task']}'.startsWith(p.task)).firstOrNull;
      final text = sloppy && body['schema'] == null
          ? 'Here is the report.'
          : jsonEncode(part == null ? {'exec': answer} : sample(part.schema));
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
  });
  tearDown(() async {
    await Settings.instance.setKey(ApiKey.anthropic, '');
    await Settings.instance.setKey(ApiKey.gemini, '');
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
    expect(
      asked.where((b) => '${b['task']}'.contains('executive assistant')),
      hasLength(1),
    );
  });

  test('a report of three pages has room in quick mode too', () async {
    await Settings.instance.set('analysisMode', 'quick');
    for (final (lang, most) in const [('vi', 16000), ('both', 32000)]) {
      asked.clear();
      await MeetingStore.instance.save(meeting(lang: lang));
      await Pipeline.instance.process('m1', transcribe: false);
      final report = asked.singleWhere(
        (b) => '${b['task']}'.contains('executive assistant'),
      );
      expect(report['mode'], 'low', reason: lang);
      expect(report['most'], most, reason: lang);
    }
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

  test('on the free plan it is written on request, then kept fresh', () async {
    final s = Settings.instance;
    await s.set('plan', 'free');
    await s.setKey(ApiKey.gemini, 'g');
    await MeetingStore.instance.save(meeting());
    await Pipeline.instance.process('m1', transcribe: false);
    var m = (await MeetingStore.instance.load('m1'))!;
    expect(m.error, isNull);
    expect(execOf(m), isNull);
    final before = gemini;
    expect(await Pipeline.instance.writeExecReport('m1'), isTrue);
    expect(gemini, before + 1);
    await Pipeline.instance.process('m1', transcribe: false);
    m = (await MeetingStore.instance.load('m1'))!;
    expect(execOf(m)!['title'], answer['title']);
    expect(gemini, 2 * (before + 1));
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

  testWidgets('a meeting without it offers to write it', (tester) async {
    await tester.runAsync(() => MeetingStore.instance.save(meeting()));
    await open(tester);
    // Not an empty page first: the summary, with the report one tap away.
    expect(find.text(t('exec_missing')), findsNothing);
    await tester.tap(find.text(t('tab_exec')));
    await tester.pumpAndSettle();
    expect(find.text(t('exec_missing')), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text(t('exec_write')));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(answer['title'] as String), findsOneWidget);
  });
}
