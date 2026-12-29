// End-to-end test on a real Android device or emulator.
//
// Runs the real app: settings, the microphone recorder with its foreground
// service, file storage, the processing pipeline and every result tab.
// Only the network is replaced: AssemblyAI and Claude answer from a mock,
// so no API key or cost is involved.
//
// The app needs the microphone and notification permissions granted up front
// (adb install -g), because the test cannot tap the system permission dialog.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/services/cohere_nano.dart';
import 'package:meetnote/services/prompts.dart';
import 'package:meetnote/legal.dart';
import 'package:meetnote/main.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/speech_gate.dart';
import 'package:meetnote/services/voice_engine.dart';
import 'package:meetnote/services/system_audio.dart';
import 'package:meetnote/screens/spotlight.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';

const _analysis = {
  'title': 'Họp kế hoạch Q1',
  'summary': 'Nhóm thống nhất tăng ngân sách marketing.',
  'key_points': ['Doanh thu quý trước tăng 20%'],
  'decisions': ['Tăng ngân sách marketing 10%'],
  'action_items': [
    {'task': 'Gửi báo giá cho khách hàng', 'owner': 'Lan', 'due': 'thứ Sáu'},
  ],
  'logic': {
    'score': 7,
    'overall': 'Lập luận khá chặt chẽ nhưng thiếu số liệu chi phí.',
    'arguments': [
      {
        'seg': 1,
        'speaker': 'A',
        'claim': 'Nên tăng ngân sách',
        'quote': 'tăng 20%, nên tăng ngân sách',
        'evidence': 'Doanh thu tăng 20%',
        'verdict': 'strong',
        'comment': 'Có số liệu cụ thể.',
      },
    ],
    // Not said in the meeting: the app must flag it.
    'contradictions': [
      {
        'seg': 2,
        'quote': 'chúng ta sẽ cắt giảm ngân sách',
        'description': 'Mâu thuẫn bịa ra để kiểm tra.',
      },
    ],
    'fallacies': [
      {
        'seg': 1,
        'speaker': 'B',
        'type': 'Khái quát vội vàng',
        'quote': 'ai cũng thích',
        'explanation': 'Không có khảo sát.',
      },
    ],
    'gaps': ['Chưa có số liệu chi phí'],
    'open_questions': ['Ai duyệt ngân sách?'],
  },
  'recommendations': ['Thu thập số liệu chi phí trước buổi sau'],
  'timeline': [
    {'start_seg': 1, 'end_seg': 1, 'topic': 'Mở đầu', 'summary': 'Giới thiệu.'},
    {
      'start_seg': 2,
      'end_seg': 2,
      'topic': 'Ngân sách',
      'summary': 'Thảo luận.',
    },
  ],
};

/// Fake AssemblyAI + Claude. Records what the app sent.
class FakeApis {
  int uploadedBytes = 0;
  Map<String, dynamic>? transcriptRequest;
  Map<String, dynamic>? claudeRequest;

  /// Every analysis request: a fast report sends one per part.
  final claudeRequests = <Map<String, dynamic>>[];
  Map<String, dynamic>? termsRequest;

  http.Client client() => MockClient((req) async {
    final host = req.url.host, path = req.url.path;
    http.Response json(Object body) => http.Response(
      jsonEncode(body),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    if (host == 'api.assemblyai.com' && path == '/v2/upload') {
      uploadedBytes = req.bodyBytes.length;
      return json({'upload_url': 'https://cdn.example/audio'});
    }
    if (host == 'api.assemblyai.com' && path == '/v2/transcript') {
      transcriptRequest = jsonDecode(req.body);
      return json({'id': 't1', 'status': 'queued'});
    }
    if (host == 'api.assemblyai.com') {
      return json({
        'status': 'completed',
        'utterances': [
          {
            'speaker': 'A',
            'text': 'Doanh thu tăng 20%, nên tăng ngân sách.',
            'start': 500,
            'end': 1800,
          },
          {
            'speaker': 'B',
            'text': '賛成です。ai cũng thích sản phẩm này.',
            'start': 2000,
            'end': 3500,
          },
        ],
      });
    }
    if (host == 'api.anthropic.com') {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      if ('${body['system']}'.contains('terms:')) {
        termsRequest = body;
        return json({
          'stop_reason': 'end_turn',
          'content': [
            {
              'type': 'text',
              'text': jsonEncode({
                'terms': ['PLX', 'Lan'],
                'speakers': [
                  {'label': 'B', 'name': 'Tanaka', 'seg': 2},
                ],
                'corrections': [
                  {'seg': 2, 'wrong': 'sản phẩm này', 'right': 'sản phẩm PLX'},
                ],
              }),
            },
          ],
        });
      }
      claudeRequest = body;
      claudeRequests.add(body);
      return json({
        'stop_reason': 'end_turn',
        'content': [
          {'type': 'text', 'text': jsonEncode(_analysis)},
        ],
      });
    }
    return http.Response('unexpected ${req.url}', 404);
  });
}

/// All text the app sent as the user turn of a Claude request.
String _userText(Map<String, dynamic> body) {
  final c = body['messages'][0]['content'];
  if (c is String) return c;
  return [for (final b in c as List) '${(b as Map)['text'] ?? ''}'].join('\n');
}

/// Matches Text, SelectableText and RichText by exact or partial text.
Finder findText(String text, {bool partial = false}) =>
    find.byWidgetPredicate((w) {
      String? data;
      if (w is Text) data = w.data ?? w.textSpan?.toPlainText();
      if (w is SelectableText) data = w.data ?? w.textSpan?.toPlainText();
      if (data == null) return false;
      return partial ? data.contains(text) : data == text;
    });

/// A tab of the meeting screen, found inside its TabBar.
Finder tab(String label) =>
    find.descendant(of: find.byType(TabBar), matching: findText(label));

Future<void> waitFor(
  WidgetTester tester,
  Finder f, {
  Duration timeout = const Duration(seconds: 60),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 300));
    if (f.evaluate().isNotEmpty) return;
  }
  // Show what is on screen, so a failure explains itself in the CI log.
  final texts = find
      .byWidgetPredicate((w) => w is Text || w is SelectableText)
      .evaluate()
      .map((e) {
        final w = e.widget;
        return w is Text
            ? (w.data ?? w.textSpan?.toPlainText())
            : (w as SelectableText).data;
      })
      .whereType<String>()
      .take(60)
      .join(' | ');
  _step('on screen: $texts');
  throw TestFailure('Timed out waiting for $f');
}

/// Presses Android's back button. tester.pageBack() looks for the back
/// button type of package:flutter/material, which material_ui replaces.
Future<void> goBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> pumpFor(WidgetTester tester, Duration d) async {
  final end = DateTime.now().add(d);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

// ignore: avoid_print
void _step(String s) => print('E2E step: $s');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // Hints darken the page and would take the test's taps.
  Spotlight.enabled = false;

  // The model itself is too large for the emulator.
  test('the runtime of the Cohere pack opens on Android', () {
    CohereNano.checkRuntime();
  });

  testWidgets('record → transcribe → analyse → read every tab', (tester) async {
    final apis = FakeApis();
    httpClient = apis.client();

    await bootstrap();
    final s = Settings.instance;
    // Start from a clean state.
    _step('Start from a clean state.');
    for (final m in await MeetingStore.instance.list()) {
      await MeetingStore.instance.delete(m.id);
    }
    await s.set('uiLang', 'vi');
    // The fake transcript mixes both: a language nobody chose is left out.
    await s.setMeetingLang('vi+ja');
    await s.set('sttProvider', 'assemblyai');
    await s.set('llmProvider', 'claude');
    await s.set('analysisMode', 'expert');
    await s.set('meetingType', 'sales');
    await s.setAutoProcess(true);
    // The battery dialog is a system screen the test cannot tap.
    _step('The battery dialog is a system screen the test cannot tap.');
    await s.setBool('batteryGuideShown', true);
    // The first-run terms screen is covered by test/legal_test.dart.
    await s.acceptLegal(legalVersion);
    await s.set('micMode', 'room');
    await s.setKey(ApiKey.assemblyai, 'test-aai-key');
    await s.setKey(ApiKey.anthropic, 'test-claude-key');
    await s.setBool('autoGlossary', true);
    await s.setLearnedTerms(['Sakura']);
    // What the app learned from earlier meetings.
    await s.setLearnedFixes({'Doanh thu': 'Doanh số'});
    await s.setKnownPeople(['Tanaka']);
    await s.setLessons(['Không coi câu đùa là lập luận.']);

    // The emulator's microphone records silence, which would stop the
    // fake transcript from being asked for.
    voiceGateEnabled = false;
    await tester.pumpWidget(const MeetNoteApp());
    await waitFor(tester, findText('MeetNote'));
    expect(findText('Chưa có cuộc họp nào', partial: true), findsOneWidget);

    // Both languages of the translation are missing: the packs are offered.
    _step('Put off the offered translation packs.');
    final packs = find.byKey(const ValueKey('translate_pack_card'));
    await waitFor(tester, packs);
    await tester.tap(find.descendant(of: packs, matching: findText('Để sau')));
    await pumpFor(tester, const Duration(milliseconds: 500));
    expect(packs, findsNothing);

    // Settings screen opens and shows the analysis section.
    _step('Settings screen opens and shows the analysis section.');
    await tester.tap(find.byIcon(Icons.settings));
    await waitFor(tester, findText('Cài đặt'));
    // Settings start as a short menu: open the minutes page.
    _step('Settings start as a short menu: open the minutes page.');
    await tester.tap(find.byKey(const ValueKey('page_minutes')));
    await waitFor(tester, findText('Chế độ phân tích'));
    final settingsList = find.byType(Scrollable).first;
    await tester.pump(const Duration(milliseconds: 500));
    expect(findText('Chuyên sâu'), findsOneWidget);
    await tester.scrollUntilVisible(
      findText('Bán hàng / khách hàng'),
      200,
      scrollable: settingsList,
    );
    await tester.pump(const Duration(milliseconds: 500));
    await goBack(tester);
    await goBack(tester);
    await waitFor(tester, findText('Ghi âm'));

    // Record about 4 seconds with the real microphone.
    _step('Record about 4 seconds with the real microphone.');
    await tester.tap(findText('Ghi âm'));
    // The setup sheet comes first, already filled in (no past meetings:
    // the template from Settings); one tap starts.
    _step('Setup sheet before recording: start with the suggestions.');
    await waitFor(tester, findText('Chuẩn bị ghi âm'));
    // The details are folded away; one line sums the choices up.
    expect(find.textContaining('Bán hàng / khách hàng · '), findsOneWidget);
    await tester.tap(findText('Bắt đầu ghi'));
    // Then the question whether everyone agreed to be recorded.
    _step('Confirm that everyone agreed to be recorded.');
    await waitFor(tester, find.byKey(const ValueKey('consent_ok')));
    await tester.tap(find.byKey(const ValueKey('consent_ok')));
    await waitFor(tester, findText('Đang ghi âm'));
    // The timer starts once the microphone really records.
    await waitFor(
      tester,
      find.byWidgetPredicate(
        (w) => w is Text && RegExp(r'^0:0[3-9]$').hasMatch(w.data ?? ''),
      ),
      timeout: const Duration(seconds: 30),
    );

    // Live translation is on from the start: its notice comes up by itself
    // over the first recording, before anything is translated.
    _step('Read the notice about the translation.');
    final noticeOk = find.byKey(const ValueKey('translate_notice_ok'));
    await waitFor(tester, noticeOk);
    expect(
      findText('Bản dịch tự động bởi Google Translate', partial: true),
      findsOneWidget,
    );
    expect(Settings.instance.translateNoticeSeen, isFalse);
    await tester.tap(noticeOk);
    await pumpFor(tester, const Duration(seconds: 1));
    expect(noticeOk, findsNothing);
    expect(Settings.instance.translateNoticeSeen, isTrue);

    // Every recording takes the microphone and the device sound (tool/e2e.sh
    // answers Android's "start recording or casting?" ahead).
    _step('The device sound is recorded too.');
    // Android can take a few tries to open it.
    for (var i = 0; i < 20 && !await SystemAudio.instance.capturing(); i++) {
      await pumpFor(tester, const Duration(milliseconds: 500));
    }
    expect(await SystemAudio.instance.capturing(), isTrue);
    // With live text on, the source is in the details, one tap away.
    final details = find.byKey(const ValueKey('rec_details'));
    await tester.tap(details);
    await waitFor(tester, findText('Nguồn ghi: Cả hai'));
    await tester.tap(details);
    await pumpFor(tester, const Duration(milliseconds: 500));

    // Pause and resume.
    _step('Pause and resume.');
    await tester.tap(find.byIcon(Icons.pause));
    await waitFor(tester, findText('Tạm dừng'));
    // By its tooltip: the home screen's Record button (also a mic icon)
    // stays in the tree under the recording screen.
    await tester.tap(find.byTooltip('Tiếp tục'));
    await waitFor(tester, findText('Đang ghi âm'));
    await pumpFor(tester, const Duration(seconds: 1));

    // Stop: back to the list at once, the pipeline runs in the background
    // and the meeting is opened from the list once it is ready.
    _step('Stop: back to the list at once, processing in the background.');
    await tester.tap(find.byIcon(Icons.stop));
    await waitFor(tester, findText('Đã lưu cuộc họp', partial: true));
    final card = find.ancestor(
      of: findText('Họp kế hoạch Q1'),
      matching: find.byType(Card),
    );
    // Marked new in the list once the report is ready.
    await waitFor(
      tester,
      find.descendant(of: card, matching: findText('Mới')),
      timeout: const Duration(seconds: 90),
    );
    // On this small screen the download tip leaves the meeting under the
    // floating buttons: put it off first.
    await tester.tap(findText('Để sau').first);
    await pumpFor(tester, const Duration(milliseconds: 500));
    await tester.tap(card.first);
    await waitFor(tester, find.byType(TabBar));

    // The recorded file reached the upload, and requests match the settings.
    _step(
      'The recorded file reached the upload, and requests match the settings.',
    );
    expect(
      apis.uploadedBytes,
      greaterThan(1000),
      reason: 'recorded audio should be uploaded',
    );
    expect(apis.transcriptRequest!['speaker_labels'], true);
    expect(apis.claudeRequest!['output_config']['effort'], 'high');
    expect(apis.claudeRequest!['system'], contains('EXPERT'));
    // Fast report: the big picture first, then four parts at once, then
    // the final pass that ties them together, and the analysis report;
    // only the timeline uses the fast model, and the transcript is cached
    // for the other requests. Each part is first asked for without a schema,
    // which keeps that cache; these fake answers lack fields, so each is
    // asked for again with one.
    final firstAsks = [
      for (final r in apis.claudeRequests)
        if ((r['output_config'] as Map)['format'] == null) r,
    ];
    expect(firstAsks, hasLength(3 + reportParts.length));
    expect(
      firstAsks.where(
        (r) => _userText(r).contains('starts with the conclusion'),
      ),
      hasLength(1),
    );
    expect(_userText(apis.claudeRequests.last), contains('FINAL PASS'));
    expect(
      _userText(apis.claudeRequests.first),
      contains('fields of the report: overview'),
    );
    expect(
      {for (final r in apis.claudeRequests) r['model']},
      {'claude-opus-5-5', 'claude-sonnet-5-5'},
    );
    expect(
      firstAsks
          .where((r) => _userText(r).contains('fields of the report: logic'))
          .single['model'],
      'claude-opus-5-5',
    );
    expect(apis.claudeRequest!['messages'][0]['content'][0]['cache_control'], {
      'type': 'ephemeral',
    });
    expect(_userText(apis.claudeRequest!), contains('賛成です'));
    // Learned terms go to speech recognition; the term pass found new ones
    // and its correction reached the transcript sent for analysis.
    expect(apis.transcriptRequest!['keyterms_prompt'], contains('Sakura'));
    expect(apis.termsRequest, isNotNull);
    expect(
      _userText(apis.claudeRequest!),
      allOf(contains('[#2 '), contains('sản phẩm PLX'), contains('PLX, Lan')),
    );
    expect(s.learnedTerms, containsAll(['PLX', 'Lan', 'Sakura']));
    // Self-learning: the learned fix was applied before analysis, known
    // people went to speech recognition and lessons to the analysis.
    expect(apis.transcriptRequest!['keyterms_prompt'], contains('Tanaka'));
    expect(_userText(apis.claudeRequest!), contains('Doanh số tăng 20%'));
    expect(
      apis.claudeRequest!['system'],
      contains('Không coi câu đùa là lập luận.'),
    );
    expect(_userText(apis.termsRequest!), contains('Tanaka'));

    // Summary tab.
    _step('Summary tab.');
    await waitFor(
      tester,
      findText('Nhóm thống nhất tăng ngân sách marketing.'),
    );
    // Parts show as they finish; the mode chip comes once all are done.
    await waitFor(tester, findText('Chuyên sâu', partial: true));

    // Logic tab.
    _step('Logic tab.');
    await tester.tap(tab('Logic'));
    await tester.pump(const Duration(milliseconds: 600));
    await waitFor(tester, findText('7/10'));
    expect(findText('Nên tăng ngân sách'), findsOneWidget);
    expect(findText('Vững'), findsOneWidget);
    // Two real quotes, one made up.
    expect(findText('Trích dẫn khớp với bản ghi: 2/3'), findsOneWidget);
    await tester.scrollUntilVisible(
      findText('chưa xác minh'),
      300,
      // The Logic tab's own vertical list, not the horizontal tab pager.
      scrollable: find
          .descendant(
            of: find
                .ancestor(of: findText('7/10'), matching: find.byType(ListView))
                .first,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(findText('chưa xác minh'), findsOneWidget);

    // Timeline tab.
    _step('Timeline tab.');
    await tester.tap(tab('Timeline'));
    await tester.pump(const Duration(milliseconds: 600));
    await waitFor(tester, findText('Ngân sách'));

    // Transcript tab with both languages and speakers.
    _step('Transcript tab with both languages and speakers.');
    await tester.tap(tab('Bản ghi'));
    await tester.pump(const Duration(milliseconds: 600));
    await waitFor(tester, findText('賛成です。ai cũng thích sản phẩm PLX.'));
    // Speaker chip and the line header.
    expect(findText('Người nói A', partial: true), findsWidgets);
    expect(findText('Tanaka?', partial: true), findsWidgets);
    expect(
      findText('Bản gốc: 賛成です。ai cũng thích sản phẩm này.'),
      findsOneWidget,
    );

    // The user fixes a line by hand.
    await tester.longPress(findText('Doanh số tăng 20%, nên tăng ngân sách.'));
    await waitFor(tester, findText('Sửa câu'));
    await tester.tap(findText('Sửa câu'));
    await pumpFor(tester, const Duration(seconds: 1));
    await waitFor(tester, findText('Sửa câu', partial: true));
    await tester.enterText(
      find.byType(TextField).last,
      'Doanh số tăng 25%, nên tăng ngân sách.',
    );
    await tester.tap(findText('Lưu'));
    await waitFor(tester, findText('Doanh số tăng 25%, nên tăng ngân sách.'));
    // A changed number is not learned as a mishearing.
    expect(s.learnedFixes.containsKey('20'), false);
    final saved = await MeetingStore.instance.load(
      (await MeetingStore.instance.list()).single.id,
    );
    expect(saved!.segments.first.text, contains('25%'));
    expect(saved.segments.first.original, contains('20%'));
    expect(saved.speakerGuesses, {'B': 'Tanaka'});

    // Android's decoder turns the recording into 16 kHz samples for voice
    // prints (0.8 s -> about 12,800 samples).
    _step('Decode part of the recording for voice prints.');
    final pcm = await VoiceEngine.instance.decodeRanges(
      await MeetingStore.instance.audioPath(saved),
      [(0.2, 1.0)],
    );
    expect(pcm.length, inInclusiveRange(9000, 16000));
    // Again and again, with a jump back: each time a new decoder starts, and
    // one that was asked for its format too early failed now and then.
    for (var i = 0; i < 20; i++) {
      final two = await VoiceEngine.instance.decodeRanges(
        await MeetingStore.instance.audioPath(saved),
        [(1.0, 1.8), (0.2, 1.0)],
      );
      expect(two.length, inInclusiveRange(18000, 32000), reason: 'time $i');
    }

    // The user names speaker A in the speakers screen.
    _step('Name the speakers.');
    // Let the edit dialog finish closing: while its exit animation runs,
    // the dialog barrier still takes taps on a slow emulator.
    await pumpFor(tester, const Duration(seconds: 1));
    await tester.tap(find.byIcon(Icons.badge_outlined));
    await waitFor(tester, findText('Người nói trong cuộc họp'));
    await tester.enterText(find.byType(TextField).first, 'Lan');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(findText('Lưu'));
    await waitFor(tester, findText('Lan', partial: true));
    final named = await MeetingStore.instance.load(saved.id);
    expect(named!.speakerNames, {'A': 'Lan', 'B': 'Tanaka'});

    // Back home: the meeting is listed as done.
    _step('Back home: the meeting is listed as done.');
    await goBack(tester);
    await waitFor(tester, findText('Họp kế hoạch Q1'));
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
  }, timeout: const Timeout(Duration(minutes: 8)));
}
