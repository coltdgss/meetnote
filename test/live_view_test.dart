import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/listening_dots.dart';
import 'package:meetnote/screens/live_transcript_view.dart';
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

/// Recognition on the device, told by the test what it is doing.
class _Device extends _Silent {
  @override
  bool get canStall => false;
  @override
  Future<void> get done => Completer<void>().future;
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

    testWidgets('dots move while a sentence is heard or written down', (
      tester,
    ) async {
      await open(tester, lines: 0);
      final device = _Device();
      live = LiveTranscriber('local', () => device);
      var listening = true;
      late StateSetter set;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, s) {
                set = s;
                return LiveTranscriptView(
                  live: live,
                  listening: listening,
                  controlsHeight: 110,
                  controls: const SizedBox(),
                );
              },
            ),
          ),
        ),
      );
      Future<void> sound() async {
        live.add(Uint8List(3200));
        await tester.pump();
        set(() {});
        await tester.pump(const Duration(milliseconds: 300));
      }

      final dots = find.byType(ListeningDots);
      // Silence: nothing is on its way.
      await sound();
      expect(live.connected, isTrue);
      expect(dots, findsNothing);
      expect(find.text(t('live_waiting')), findsOneWidget);

      device.onInterim!('…');
      await sound();
      expect(dots, findsOneWidget);
      expect(find.text('…'), findsNothing);
      expect(find.text(t('live_waiting')), findsNothing);
      expect(tester.hasRunningAnimations, isTrue);
      expect(tester.getBottomLeft(dots).dy, lessThan(640 - 110));

      // The line came while the speaker goes on.
      device.onFinal!([_seg('A long sentence', 0, .1)]);
      device.onInterim!('…');
      live.lines.add(_seg('A long sentence', 0, .1));
      await sound();
      final line = find.textContaining('A long sentence', findRichText: true);
      expect(
        tester.getTopLeft(dots).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(line).dy),
      );

      // Paused in the middle of a sentence.
      set(() => listening = false);
      await tester.pump();
      expect(dots, findsNothing);
      set(() => listening = true);
      await tester.pump();
      expect(dots, findsOneWidget);

      device.onInterim!('');
      await sound();
      expect(dots, findsNothing);
      await tester.pumpWidget(const SizedBox());
      live.cancel();
    });

    testWidgets('with animations off the dots stand still, with words', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: Scaffold(body: ListeningDots()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(t('live_working')), findsOneWidget);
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

  test('at first the interface language and another of the phone', () {
    expect(Settings.firstLangs('system', ['ja', 'de', 'fr']), ['ja', 'de']);
    expect(Settings.firstLangs('de', ['ja']), ['de', 'ja']);
    expect(Settings.firstLangs('system', ['ko']), ['ko', 'en']);
    expect(Settings.firstLangs('system', ['en', 'en']), ['en', 'es']);
    expect(Settings.firstLangs('system', ['xx']), ['en', 'es']);
  });
}
