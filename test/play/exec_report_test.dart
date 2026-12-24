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
import 'package:meetnote/services/account.dart';
import 'package:meetnote/services/docx.dart';
import 'package:meetnote/services/exec_report.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/pdf_export.dart';
import 'package:meetnote/services/pipeline.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

final answer = {
  'title': 'Online booking for Harlow Dental: scope, price and terms',
  'participants': 'Brightpath: Dana, Marcus. Harlow Dental: Helen, Raj.',
  'written_for': 'Written for the director of Brightpath (assumed).',
  'conclusion': 'Phase 1 is agreed at £76,500. The board still has to approve.',
  'decisions_needed': [
    {
      'issue': 'Payment schedule 20/40/40',
      'status': 'Asked by the client | not yet approved',
      'proposal': 'Approve with written acceptance criteria.',
    },
  ],
  'agreed': ['Pilot on 22/03 in Leeds and York.'],
  'risks': [
    {'risk': 'Backup location unknown.', 'action': 'Confirm before 14/01.'},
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

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('exec');
    MeetingStore.instance.useRoot(dir);
    asked.clear();
    status = 200;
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
      if (r.url.path != '/v1/ai') return json({});
      asked.add(jsonDecode(r.body) as Map<String, dynamic>);
      if (status != 200) {
        return json({
          'error': {'message': 'bad'},
        }, status);
      }
      final text = jsonEncode({'exec': answer});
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
    expect('<w:tbl>'.allMatches(xml), hasLength(2));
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
    expect(
      asked.where((b) => '${b['system']}'.contains('executive assistant')),
      hasLength(1),
    );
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
        for (final heading in ['exec_decide', 'exec_next', 'exec_again']) {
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
    expect(find.text(t('exec_missing')), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text(t('exec_write')));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(answer['title'] as String), findsOneWidget);
  });
}
