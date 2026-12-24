import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/live_transcript_view.dart';
import 'package:meetnote/screens/meeting_lang_picker.dart';
import 'package:meetnote/screens/widgets.dart';
import 'package:meetnote/services/live_stt.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Silent extends LiveConnection {
  @override
  Future<void> open() async {}
  @override
  void send(Uint8List pcm) {}
  @override
  Future<void> end() async {}
  @override
  void close() {}
  @override
  Future<void> get done async {}
}

Segment _seg(String text, double start, double end, [String who = 'A']) =>
    Segment(speaker: who, text: text, start: start, end: end);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({'uiLang': 'en'});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
    await Settings.instance.load();
  });

  test('a pause or another speaker starts a paragraph', () {
    final lines = [
      _seg('a', 0, 4),
      _seg('b', 4.6, 8),
      _seg('c', 9.5, 12),
      _seg('d', 12.5, 14, 'B'),
    ];
    expect(
      [for (var i = 0; i < lines.length; i++) startsParagraph(lines, i)],
      [true, false, true, true],
    );
  });

  group('live text', () {
    late LiveTranscriber live;
    late StateSetter redraw;
    var paused = false;

    void say(int n) {
      for (var i = 0; i < n; i++) {
        final k = live.lines.length;
        live.lines.add(_seg('Line number $k', k * 5.0, k * 5.0 + 4.4));
      }
    }

    Future<void> open(
      WidgetTester tester, {
      bool reader = false,
      int lines = 300,
    }) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      paused = false;
      live = LiveTranscriber('local', _Silent.new);
      say(lines);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(360, 640),
              accessibleNavigation: reader,
            ),
            child: Scaffold(
              body: StatefulBuilder(
                builder: (_, set) {
                  redraw = set;
                  return LiveTranscriptView(
                    live: live,
                    keepControls: paused,
                    controlsHeight: 110,
                    controls: const Center(child: Text('BUTTONS')),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    final list = find.byKey(const ValueKey('live_text'));
    bool shown(WidgetTester tester) =>
        tester.getTopLeft(find.text('BUTTONS')).dy < 640;

    Future<void> wait(WidgetTester tester) async {
      await tester.pump(LiveTranscriptView.controlsFor);
      await tester.pumpAndSettle();
    }

    testWidgets('the buttons slide away and come back at the very end', (
      tester,
    ) async {
      await open(tester);
      expect(shown(tester), isTrue);
      await wait(tester);
      expect(shown(tester), isFalse);
      // The newest line is in sight without the room for the buttons.
      expect(find.text('Line number 299', findRichText: true), findsOneWidget);

      // Pulled on at the end.
      await tester.drag(list, const Offset(0, -80));
      await tester.pumpAndSettle();
      expect(shown(tester), isTrue);
      await wait(tester);

      // Or with the small button.
      await tester.tap(find.byKey(const ValueKey('live_more')));
      await tester.pumpAndSettle();
      expect(shown(tester), isTrue);
    });

    testWidgets('from the first word on it stays at the newest line', (
      tester,
    ) async {
      await open(tester, lines: 0);
      await wait(tester);
      // Nothing to read yet: the buttons stay.
      expect(shown(tester), isTrue);
      for (var i = 0; i < 40; i++) {
        redraw(() => say(1));
        await tester.pump(const Duration(milliseconds: 100));
      }
      final last = find.text('Line number 39', findRichText: true);
      expect(tester.getBottomLeft(last).dy, inInclusiveRange(450, 530));
    });

    testWidgets('new lines do not move what is being read', (tester) async {
      await open(tester);
      await tester.drag(list, const Offset(0, 900));
      await tester.pumpAndSettle();
      expect(shown(tester), isFalse);
      final read = find.text('Line number 266', findRichText: true);
      final at = tester.getTopLeft(read);
      redraw(() {
        say(40);
        live.interim = 'still being heard';
      });
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(read), at);

      // Back to the newest line, which it then follows again.
      await tester.tap(find.byKey(const ValueKey('live_more')));
      await tester.pumpAndSettle();
      expect(find.text('still being heard'), findsOneWidget);
      redraw(() => say(3));
      await tester.pump();
      final last = find.text('Line number 342', findRichText: true);
      expect(tester.getBottomLeft(last).dy, lessThan(640 - 110));
      await wait(tester);

      // The first line can be reached: all of the meeting is there.
      await tester.fling(list, const Offset(0, 600), 60000);
      await tester.pumpAndSettle();
      for (var i = 0; i < 30; i++) {
        if (find
            .text('Line number 0', findRichText: true)
            .evaluate()
            .isNotEmpty) {
          break;
        }
        await tester.fling(list, const Offset(0, 600), 60000);
        await tester.pumpAndSettle();
      }
      expect(
        find.textContaining('Line number 0', findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('scrolling down to the end by hand brings the buttons', (
      tester,
    ) async {
      await open(tester);
      await wait(tester);
      await tester.drag(list, const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(shown(tester), isFalse);
      redraw(() => say(2));
      await tester.pump();
      await tester.drag(list, const Offset(0, -900));
      await tester.pumpAndSettle();
      expect(shown(tester), isTrue);
      redraw(() => say(1));
      await tester.pumpAndSettle();
      expect(find.text('Line number 302', findRichText: true), findsOneWidget);
    });

    testWidgets('they stay while paused and with a screen reader', (
      tester,
    ) async {
      await open(tester);
      await wait(tester);
      redraw(() => paused = true);
      await wait(tester);
      expect(shown(tester), isTrue);
      redraw(() => paused = false);
      await tester.pump();
      await wait(tester);
      expect(shown(tester), isFalse);

      await tester.pumpWidget(const SizedBox());
      await open(tester, reader: true);
      await wait(tester);
      expect(shown(tester), isTrue);
    });
  });

  group('two or three languages', () {
    test('kept, and the start language stays one of them', () async {
      final s = Settings.instance;
      await s.setQuickLangs(['ja', 'en', 'de']);
      await s.set('quickLang', 'de');
      await s.load();
      expect(s.quickLangs, ['ja', 'en', 'de']);
      expect(s.quickNext('de'), 'ja');
      await s.setQuickLangs(['ja', 'en', '']);
      expect(s.quickLangs, ['ja', 'en']);
      expect(s.quickLang, 'ja');
      expect(() => s.setQuickLangs(['ja', 'ja']), throwsArgumentError);
    });

    test('at first the interface language and another of the phone', () {
      List<String> first(String ui, List<String> phone) =>
          Settings.firstQuickLangs(ui, phone);
      expect(first('system', ['ja', 'de', 'fr']), ['ja', 'de']);
      expect(first('de', ['ja']), ['de', 'ja']);
      expect(first('system', ['ko']), ['ko', 'en']);
      expect(first('system', ['en', 'en']), ['en', 'es']);
      expect(first('system', ['xx']), ['en', 'es']);
    });

    testWidgets('picked in a dialog, then one tap on a language', (
      tester,
    ) async {
      final s = Settings.instance;
      await s.setQuickLangs(['vi', 'ja']);
      var lang = 'vi';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, set) => Column(
                children: [
                  TextButton(
                    onPressed: () async {
                      await pickQuickLangs(context);
                      set(() {});
                    },
                    child: const Text('pick'),
                  ),
                  QuickLangSwitch(
                    current: lang,
                    onChanged: (v) => set(() => lang = v),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('pick'));
      await tester.pumpAndSettle();
      Future<void> tick(String code) async {
        final f = find.byKey(ValueKey('quick-pick-$code'));
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tick('en');
      // Three are enough: a fourth cannot be added.
      await tick('ko');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(s.quickLangs, ['vi', 'ja', 'en']);
      // Straight to the third, without passing the second.
      await tester.tap(find.text('EN'));
      await tester.pumpAndSettle();
      expect(lang, 'en');
      expect(
        tester.getSize(find.byKey(const ValueKey('quick-vi'))).width,
        greaterThanOrEqualTo(44),
      );
    });
  });
}
