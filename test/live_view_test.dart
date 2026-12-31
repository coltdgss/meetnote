import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/live_transcript_view.dart';
import 'package:meetnote/services/live_stt.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// On-device recognition that says what it does.
class _Local extends LiveConnection {
  final _done = Completer<void>();
  @override
  Future<void> open() async {}
  @override
  void send(Uint8List pcm) {}
  @override
  Future<void> end() async => close();
  @override
  void close() {
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<void> get done => _done.future;
}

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
                    still: paused,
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

    /// Whether the first waiting dot moves between two frames.
    Future<bool> moves(WidgetTester tester) async {
      final dot = find
          .descendant(
            of: find.byType(WaitingDots),
            matching: find.byType(Container),
          )
          .first;
      final seen = <double>{};
      for (var i = 0; i < 8; i++) {
        seen.add(tester.getTopLeft(dot).dy);
        await tester.pump(const Duration(milliseconds: 100));
      }
      return seen.length > 1;
    }

    testWidgets('side by side, the first words keep clear of the guide', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const guide = SizedBox(key: ValueKey('guide'), width: 160, height: 200);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LiveTranscriptView(
              live: LiveTranscriber('local', _Silent.new),
              show: LiveShow.columns,
              guide: guide,
            ),
          ),
        ),
      );
      final words = tester.getRect(find.text(t('live_waiting')));
      expect(words.right, lessThanOrEqualTo(180));
      expect(words.overlaps(tester.getRect(find.byWidget(guide))), isFalse);
    });

    testWidgets('dots move while words are on their way, only then', (
      tester,
    ) async {
      await open(tester, lines: 0);
      final c = _Local();
      live = LiveTranscriber('local', () => c);
      live.add(Uint8List(3200));
      await tester.pump();
      redraw(() {});
      await tester.pump();
      final dots = find.byType(WaitingDots);
      expect(dots, findsNothing);
      expect(find.text(t('live_waiting')), findsOneWidget);

      redraw(() => c.onWork!(LiveWork.listening));
      await tester.pump();
      expect(find.text(t('live_hearing')), findsOneWidget);
      expect(find.text(t('live_waiting')), findsNothing);
      expect(await moves(tester), isTrue);

      redraw(() => c.onWork!(LiveWork.writing));
      await tester.pump();
      expect(find.text(t('live_writing')), findsOneWidget);
      expect(await moves(tester), isTrue);
      // Several sentences in one go: a line does not end the work.
      redraw(() => say(1));
      await tester.pump();
      expect(dots, findsOneWidget);
      expect(
        tester.getTopLeft(dots).dy,
        greaterThan(
          tester
              .getBottomLeft(
                find.textContaining('Line number 0', findRichText: true),
              )
              .dy,
        ),
      );

      // Paused: they stand still and claim nothing.
      redraw(() => paused = true);
      await tester.pump();
      expect(await moves(tester), isFalse);
      expect(find.text(t('live_writing')), findsNothing);
      redraw(() => paused = false);
      await tester.pump();
      expect(await moves(tester), isTrue);

      // The recogniser is gone: nothing is on its way.
      c.close();
      await tester.pump();
      redraw(() {});
      await tester.pump();
      expect(live.work, LiveWork.idle);
      expect(dots, findsNothing);
      live.cancel();
      await tester.pump(const Duration(seconds: 7));
    });

    testWidgets('full lines stop being grey while someone talks on', (
      tester,
    ) async {
      await open(tester, lines: 1);
      const said =
          'bên mình đã làm việc với nhà máy từ tháng trước và họ đồng ý với '
          'phương án mới nhưng mà phần chi phí thì vẫn chưa thống nhất được '
          'vì bên kế toán đang chờ báo giá';
      redraw(() => live.interim = said);
      await tester.pump();
      final lines = live.interimLines;
      expect(lines.length, greaterThan(1));
      FontStyle? of(String s) =>
          tester.widget<Text>(find.text(s)).style?.fontStyle;
      expect(of(lines.first), isNot(FontStyle.italic));
      expect(of(lines.last), FontStyle.italic);
      await wait(tester);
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

  test('at first the interface language and another of the phone', () {
    expect(Settings.firstLangs('system', ['ja', 'de', 'fr']), ['ja', 'de']);
    expect(Settings.firstLangs('de', ['ja']), ['de', 'ja']);
    expect(Settings.firstLangs('system', ['ko']), ['ko', 'en']);
    expect(Settings.firstLangs('system', ['en', 'en']), ['en', 'es']);
    expect(Settings.firstLangs('system', ['xx']), ['en', 'es']);
  });
}
