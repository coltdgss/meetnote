/// Speaker labels on the Free plan, and where the paid plans are offered for
/// them. flutter test --dart-define=MEETNOTE_PLAY=true test/play
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/edition.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/legal.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/meeting_screen.dart';
import 'package:meetnote/screens/speaker_offers.dart';
import 'package:meetnote/services/account.dart';
import 'package:meetnote/services/voice_engine.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

PlanState plan(String name, {bool sales = true, bool offered = true}) =>
    PlanState.fromJson({
      'plan': name,
      'minutes_used': 0,
      'minutes_limit': name == 'free' ? 0 : 600,
      'pro_minutes': 600,
      'plus_minutes': 600,
      'trial_minutes': 120,
      'listen': {'offered': offered, 'on': false, 'left': 0},
      'flags': {'ai': true, 'sales': sales},
    });

Meeting meeting({
  String? live = 'local',
  List<String> who = const ['A', 'B'],
}) => Meeting(
  id: 'm1',
  title: 'T',
  createdAt: DateTime(2027),
  audioFile: 'a.wav',
  status: MeetingStatus.done,
  liveStt: live,
  segments: [
    for (final (i, w) in who.indexed)
      Segment(speaker: w, text: 'Line $i', start: i * 5.0, end: i * 5.0 + 4),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (!isPlayEdition) {
    test('the commercial edition', () {}, skip: 'needs MEETNOTE_PLAY=true');
    return;
  }
  late Directory dir;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('mn_offer');
    SharedPreferences.setMockInitialValues({'uiLang': 'en'});
    for (final n in [
      'plugins.flutter.io/path_provider',
      'plugins.it_nomads.com/flutter_secure_storage',
      'com.ryanheise.just_audio.methods',
    ]) {
      messenger.setMockMethodCallHandler(
        MethodChannel(n),
        (c) async => n.contains('path')
            ? dir.path
            : n.contains('audio')
            ? <String, dynamic>{}
            : null,
      );
    }
    await Settings.instance.load();
    MeetingStore.instance.useRoot(Directory('${dir.path}/meetings'));
    Account.instance.reset(plan('free'));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> show(WidgetTester tester, Widget w, {double scale = 1}) async {
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: scale,
            maxScaleFactor: scale,
            child: w,
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
  }

  Widget card([Meeting? m]) => Scaffold(
    body: SingleChildScrollView(child: SpeakerPlansCard(m: m ?? meeting())),
  );
  final seen = find.byKey(const ValueKey('speaker_plans'));
  final sheet = find.byKey(const ValueKey('speaker_fix_offer'));

  testWidgets('the card comes only where a paid plan adds the labels', (
    tester,
  ) async {
    for (final (what, p, m, there) in [
      ('free', plan('free'), meeting(), true),
      ('older meeting', plan('free'), meeting(live: null), true),
      ('paid', plan('plus'), meeting(), false),
      ('not sold', plan('free', sales: false), meeting(), false),
      ('no online service', plan('free', offered: false), meeting(), false),
      ('heard online', plan('free'), meeting(live: 'soniox'), false),
      ('one speaker', plan('free'), meeting(who: ['A', 'A']), false),
    ]) {
      Account.instance.reset(p);
      await show(tester, card(m));
      expect(seen, there ? findsOneWidget : findsNothing, reason: what);
    }
  });

  testWidgets('"Later" keeps it away for a month', (tester) async {
    await show(tester, card());
    await tester.tap(find.byKey(const ValueKey('speaker_offer_later')));
    await tester.pumpAndSettle();
    expect(seen, findsNothing);
    await show(tester, card());
    expect(seen, findsNothing);
    final p = await SharedPreferences.getInstance();
    await p.setInt(
      SpeakerOffers.quietKey,
      DateTime.now().millisecondsSinceEpoch - 1,
    );
    await show(tester, card());
    expect(seen, findsOneWidget);
  });

  testWidgets('in the transcript, and once after five corrected lines', (
    tester,
  ) async {
    final m = meeting(who: ['A', 'B', 'A', 'B', 'A', 'B', 'A', 'B']);
    await tester.runAsync(() => MeetingStore.instance.save(m));
    await show(tester, const MeetingScreen(meetingId: 'm1'));
    await tester.tap(find.text(t('tab_transcript')));
    await tester.pumpAndSettle();
    expect(seen, findsOneWidget);
    expect(find.textContaining('Line 0'), findsOneWidget);

    late BuildContext context;
    await show(
      tester,
      Scaffold(
        body: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    for (var i = 1; i <= 12; i++) {
      final done = SpeakerOffers.corrected(context, m);
      await tester.pumpAndSettle();
      expect(sheet, i == 5 ? findsOneWidget : findsNothing, reason: '$i');
      if (i == 5) {
        await tester.tap(find.byKey(const ValueKey('speaker_offer_later')));
        await tester.pumpAndSettle();
      }
      await done;
    }
    // One offer at a time: the card waits as well.
    await show(tester, card());
    expect(seen, findsNothing);
  });

  testWidgets('while recording: only with the model on the device', (
    tester,
  ) async {
    const note = Scaffold(body: Column(children: [SpeakersLiveNote()]));
    final line = find.byKey(const ValueKey('speakers_live_note'));
    await show(tester, note);
    expect(line, findsNothing);
    File('${dir.path}/voice/$voiceModelId.onnx')
      ..createSync(recursive: true)
      ..openSync(mode: FileMode.write).truncateSync(voiceModelBytes);
    await show(tester, note);
    expect(line, findsOneWidget);
    Account.instance.reset(plan('plus'));
    await show(tester, note);
    expect(line, findsNothing);
  });

  testWidgets('every language fits large text', (tester) async {
    for (final l in languageCodes) {
      await tester.runAsync(() => Settings.instance.set('uiLang', l));
      await show(tester, card(), scale: 1.5);
      expect(seen, findsOneWidget, reason: l);
      expect(find.textContaining('{'), findsNothing, reason: l);
      expect(tester.takeException(), isNull, reason: l);
      for (final k in ['spk_live_note', 'spk_offer_fix']) {
        expect(t(k), contains('{plan}'), reason: '$l $k');
      }
    }
  });

  test('the privacy policy says how speakers are told apart', () {
    for (final (lang, said, old) in [
      ('en', 'not compared with other meetings', 'does not make voice prints'),
      ('vi', 'không so với cuộc họp khác', 'không tạo dấu vân giọng'),
    ]) {
      final text = File(LegalDoc.privacy.asset(lang)).readAsStringSync();
      expect(text, contains(said));
      expect(text, isNot(contains(old)));
    }
  });
}
