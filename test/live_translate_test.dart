import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide KeepAlive;
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/projects.dart';
import 'package:meetnote/screens/consent_check.dart';
import 'package:meetnote/screens/live_transcript_view.dart';
import 'package:meetnote/screens/record_mode.dart';
import 'package:meetnote/screens/record_screen.dart';
import 'package:meetnote/services/export.dart';
import 'package:meetnote/services/float_window.dart';
import 'package:meetnote/services/keep_alive.dart';
import 'package:meetnote/services/live_stt.dart';
import 'package:meetnote/services/record_habits.dart';
import 'package:meetnote/services/system_audio.dart';
import 'package:meetnote/services/transcript_edit.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:record_platform_interface/record_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Meetings recorded with live translation: what is said in one language
/// shows in the other one.

class _FakeMic extends RecordPlatform {
  final sound = StreamController<Uint8List>.broadcast();

  @override
  Future<void> create(String recorderId) async {}
  @override
  Future<bool> hasPermission(String recorderId, {bool request = true}) async =>
      true;
  @override
  Future<Stream<Uint8List>> startStream(
    String recorderId,
    RecordConfig config,
  ) async => sound.stream;
  @override
  Stream<RecordState> onStateChanged(String recorderId) => const Stream.empty();
  @override
  Future<bool> isRecording(String recorderId) async => false;
  @override
  Future<String?> stop(String recorderId) async => null;
  @override
  Future<void> cancel(String recorderId) async {}
  @override
  Future<void> dispose(String recorderId) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeLive extends LiveConnection {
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

Map<String, dynamic> _word(
  String text,
  String lang,
  int start,
  int end, {
  String who = '1',
  String status = 'original',
  bool sure = true,
}) => {
  'text': text,
  'start_ms': start,
  'end_ms': end,
  'is_final': sure,
  'speaker': who,
  'language': lang,
  'translation_status': status,
};

/// Translated tokens carry no times.
Map<String, dynamic> _tr(
  String text,
  String from,
  String to, {
  bool sure = true,
}) => {
  'text': text,
  'is_final': sure,
  'language': to,
  'source_language': from,
  'translation_status': 'translation',
};

const _end = {'text': '<end>', 'is_final': true};

/// A tenth of a second of someone talking.
final _voice = Uint8List.view(
  Int16List.fromList([
    for (var i = 0; i < 1600; i++) i % 80 < 40 ? 6000 : -6000,
  ]).buffer,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() async {
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    SharedPreferences.setMockInitialValues({
      'uiLang': 'vi',
      'batteryGuideShown': true,
    });
    await Settings.instance.load();
    Settings.instance
      ..translateA = 'ja'
      ..translateB = 'vi'
      ..liveView = 'both';
    await Settings.instance.setKey(ApiKey.soniox, '');
  });

  group('Soniox', () {
    late SonioxLive c;
    late Map<Segment, String?> lines;
    var interim = '';
    var interimTr = '';

    setUp(() {
      c = SonioxLive('k', language: 'vi+ja', translate: true);
      lines = {};
      c.onFinal = (l) {
        for (final s in l) {
          lines[s] = s.translation;
        }
      };
      c.onTranslation = (s, text) => lines[s] = text;
      c.onInterimTranslation = (x) => interimTr = x;
      c.onInterim = (x) => interim = x;
    });

    void hear(List<Map<String, dynamic>> tokens) =>
        c.handle({'tokens': tokens});
    List<(String, String?)> got() => [
      for (final e in lines.entries) (e.key.text, e.value?.trim()),
    ];

    test('is asked to translate both ways', () {
      expect(c.config['translation'], {
        'type': 'two_way',
        'language_a': 'vi',
        'language_b': 'ja',
      });
      // A third language is not forced into one of the two.
      expect(c.config.containsKey('language_hints_strict'), isFalse);
      final plain = SonioxLive('k', language: 'vi+ja').config;
      expect(plain.containsKey('translation'), isFalse);
      expect(plain['language_hints_strict'], isTrue);
    });

    test('each speaker comes back in the other language', () {
      hear([
        _word('おはよう', 'ja', 0, 500),
        _word('ございます。', 'ja', 500, 900),
        _tr('Chào buổi ', 'ja', 'vi'),
        _tr('sáng.', 'ja', 'vi'),
        _end,
        _word('Chào ', 'vi', 1200, 1400, who: '2'),
        _word('anh.', 'vi', 1400, 1600, who: '2'),
        _tr('こんにちは。', 'vi', 'ja'),
        _end,
      ]);
      expect(got(), [
        ('おはようございます。', 'Chào buổi sáng.'),
        ('Chào anh.', 'こんにちは。'),
      ]);
      expect(lines.keys.map((s) => s.lang), ['ja', 'vi']);
    });

    test('a translation after the end still finds its line', () {
      hear([_word('はい。', 'ja', 0, 500), _end]);
      expect(got(), [('はい。', null)]);
      // The other person already speaks when it comes.
      hear([_word('Vâng', 'vi', 700, 900, who: '2')]);
      hear([_tr('Vâng.', 'ja', 'vi')]);
      hear([_tr('ええ', 'vi', 'ja'), _end]);
      expect(got(), [('はい。', 'Vâng.'), ('Vâng', 'ええ')]);
    });

    test('two waiting lines in one language get their own sentences', () {
      hear([
        _word('はい。', 'ja', 0, 500),
        _end,
        _word('いいえ。', 'ja', 800, 1200, who: '2'),
        _end,
      ]);
      hear([_tr('Vâng.', 'ja', 'vi'), _tr(' Không.', 'ja', 'vi')]);
      expect(got(), [('はい。', 'Vâng.'), ('いいえ。', 'Không.')]);
    });

    test('another language starts a new line, a mark alone does not', () {
      hear([
        _word('Vâng', 'vi', 0, 300),
        _word(', ', 'ja', 300, 310),
        _word('đúng', 'vi', 310, 500),
        _word('そうです', 'ja', 600, 900),
        _end,
      ]);
      expect(lines.keys.map((s) => s.text), ['Vâng, đúng', 'そうです']);
    });

    test('a third language stays as it was said', () {
      hear([_word('Hello there', 'en', 0, 500, status: 'none'), _end]);
      hear([_word('はい。', 'ja', 800, 1200), _tr('Vâng.', 'ja', 'vi'), _end]);
      expect(got(), [('Hello there', null), ('はい。', 'Vâng.')]);
    });

    test('text still being heard keeps the two languages apart', () {
      hear([
        _word('今日', 'ja', 0, 300),
        _word('は', 'ja', 300, 400, sure: false),
        _tr('Hôm nay', 'ja', 'vi', sure: false),
      ]);
      expect(interim, '今日は');
      expect(interimTr, 'Hôm nay');
      expect(lines, isEmpty);
    });
  });

  test('the transcriber puts a late translation on its line', () async {
    final c = _FakeLive();
    final live = LiveTranscriber('soniox', () => c);
    for (var i = 0; i < 20; i++) {
      live.add(_voice);
      await Future<void>.delayed(Duration.zero);
    }
    final said = Segment(
      speaker: 'A',
      text: 'はい。',
      start: 0,
      end: 1,
      lang: 'ja',
    );
    c.onFinal!([said]);
    expect(live.lines.single.translation, isNull);
    c.onTranslation!(said, ' Vâng.');
    expect(live.lines.single.translation, 'Vâng.');
    expect(live.lines.single.lang, 'ja');
    // What is still being heard when it ends is kept with its translation.
    c.onInterimTranslation!('Cảm ơn');
    c.onInterim!('ありがとう');
    expect(live.interimTranslation, 'Cảm ơn');
    await live.finish();
    expect(live.lines.last.text, 'ありがとう');
    expect(live.lines.last.translation, 'Cảm ơn');
    live.cancel();
  });

  Meeting meeting() => Meeting(
    id: 'm',
    title: 'Họp',
    createdAt: DateTime(2026, 12, 25),
    audioFile: 'audio.wav',
    liveStt: 'soniox',
    translatePair: 'vi+ja',
    segments: [
      Segment(
        speaker: 'A',
        text: 'はい。',
        start: 0,
        end: 1,
        translation: 'Vâng.',
        lang: 'ja',
      ),
      Segment(
        speaker: 'A',
        text: 'そうです。',
        start: 1,
        end: 2,
        translation: 'Đúng vậy.',
        lang: 'ja',
      ),
    ],
  );

  test('the translation is saved, kept by edits and exported', () {
    final m = Meeting.fromJson(
      Map<String, dynamic>.from(jsonDecode(jsonEncode(meeting().toJson()))),
    );
    expect(m.translatePair, 'vi+ja');
    expect(m.segments.first.translation, 'Vâng.');
    expect(m.segments.first.withSpeaker('B').translation, 'Vâng.');
    expect(m.segments.first.withText('ええ。').translation, 'Vâng.');
    expect(meetingMarkdown(m), contains('はい。\n_Vâng._\n'));
    mergeWithNext(m, 0);
    expect(m.segments.single.translation, 'Vâng. Đúng vậy.');
    expect(livePerHourOf(m), 0.18);
    m.translatePair = null;
    expect(livePerHourOf(m), 0.12);
  });

  test('a confidential meeting says that Soniox gets the sound', () {
    final s = Settings.instance;
    expect(cloudServices(s, translate: true), contains('Soniox'));
    expect(cloudServices(s), isNot(contains('Soniox')));
  });

  group('live text', () {
    late LiveTranscriber live;
    Future<void> open(
      WidgetTester tester, {
      String show = 'both',
      bool columns = false,
    }) async {
      live = LiveTranscriber('soniox', _FakeLive.new)
        ..lines.addAll([
          ...meeting().segments.take(1),
          Segment(speaker: 'A', text: 'Hello', start: 1.2, end: 2, lang: 'en'),
        ])
        ..interim = 'Xin'
        ..interimTranslation = 'どうぞ';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LiveTranscriptView(
              live: live,
              translate: 'vi+ja',
              show: show,
              columns: columns,
              keepControls: true,
              controlsHeight: 40,
              controls: const SizedBox(),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('stacked: the translation is above the words', (tester) async {
      await open(tester);
      final tr = tester.getRect(find.text('Vâng.'));
      final orig = tester.getRect(find.text('はい。'));
      expect(tr.bottom, lessThanOrEqualTo(orig.top));
      expect(find.textContaining('JA → VI', findRichText: true), findsOne);
      // Same speaker, another language: a paragraph of its own, untranslated.
      expect(find.text('Hello'), findsOneWidget);
      expect(find.text('…'), findsNothing);
      expect(find.text('どうぞ'), findsOneWidget);
    });

    testWidgets('columns: side by side', (tester) async {
      await open(tester, columns: true);
      final tr = tester.getRect(find.text('Vâng.'));
      final orig = tester.getRect(find.text('はい。'));
      expect(orig.right, lessThan(tr.left));
      expect((orig.top - tr.top).abs(), lessThan(4));
    });

    testWidgets('only the translation, or only the words', (tester) async {
      await open(tester, show: 'tr');
      expect(find.text('Vâng.'), findsOneWidget);
      expect(find.text('はい。'), findsNothing);
      await open(tester, show: 'orig');
      expect(find.text('Vâng.'), findsNothing);
      expect(find.text('はい。'), findsOneWidget);
    });
  });

  group('choosing the mode', () {
    RecordMode? chosen;
    var closed = false;
    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      chosen = null;
      closed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) => TextButton(
              onPressed: () async {
                chosen = await showRecordMode(c);
                closed = true;
              },
              child: const Text('GO'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('GO'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    testWidgets('transcript only', (tester) async {
      await open(tester);
      await tester.tap(find.text(t('rec_mode_text')));
      await tester.pumpAndSettle();
      expect(closed, isTrue);
      expect(chosen?.translate, isNull);
      expect(chosen, isNotNull);
    });

    testWidgets('translation asks for the key first', (tester) async {
      await open(tester);
      await tester.tap(find.text(t('rec_mode_tr')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('translate_key')), findsOneWidget);
      await tester.tap(find.text(t('cancel')));
      await tester.pumpAndSettle();
      expect(closed, isFalse);
    });

    testWidgets('with a key it starts; the pair can be changed', (
      tester,
    ) async {
      await Settings.instance.setKey(ApiKey.soniox, 'k');
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('translate_a')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('English').last);
      await tester.pumpAndSettle();
      expect(Settings.instance.translateA, 'en');
      await tester.tap(find.text(t('rec_mode_tr')));
      await tester.pumpAndSettle();
      expect(chosen?.translate, 'vi+en');
    });
  });

  group('while recording', () {
    late Directory dir;
    late _FakeMic mic;
    final calls = <(String, String)>[];
    final sessions = <_FakeLive>[];

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('mn_tr');
      MeetingStore.instance.useRoot(dir);
      ProjectStore.instance.dirOverride = dir;
      await ProjectStore.instance.load(force: true);
      RecordPlatform.instance = mic = _FakeMic();
      KeepAlive.instance = KeepAlive(NoServiceBackend());
      SystemAudio.instance.supportedForTest = false;
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => dir.path,
      );
      calls.clear();
      sessions.clear();
      RecordScreen.connectForTest =
          (provider, key, {language = 'auto', terms = const []}) {
            calls.add((provider, language));
            final c = _FakeLive();
            sessions.add(c);
            return c;
          };
    });
    tearDown(() {
      RecordScreen.connectForTest = null;
      SystemAudio.instance.supportedForTest = null;
      FloatWindow.supportedForTest = null;
      RecordScreen.activeId = null;
      dir.deleteSync(recursive: true);
    });

    Future<void> settle(WidgetTester tester, [int ms = 400]) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        mic.sound.add(_voice);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('Soniox translates whatever the live setting is', (
      tester,
    ) async {
      await Settings.instance.set('liveStt', 'off');
      await Settings.instance.setKey(ApiKey.soniox, 'k');
      final floats = <Object?>[];
      FloatWindow.supportedForTest = true;
      messenger.setMockMethodCallHandler(
        const MethodChannel('meetnote/window'),
        (call) async {
          floats.add(call.arguments);
          return null;
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: RecordScreen(
            setup: RecordSetup(
              meetingType: 'general',
              meetingLang: 'vi+ja',
              outputLang: 'vi',
              source: 'mic',
              translate: 'vi+ja',
            ),
          ),
        ),
      );
      for (var i = 0; i < 40 && calls.isEmpty; i++) {
        await settle(tester, 100);
      }
      await settle(tester);
      expect(calls, [('soniox', 'vi+ja')]);
      final said = Segment(
        speaker: 'A',
        text: 'はい。',
        start: 0,
        end: .3,
        lang: 'ja',
        translation: 'Vâng.',
      );
      sessions.single.onFinal!([said]);
      await settle(tester, 100);
      expect(find.text('Vâng.'), findsOneWidget);
      // The view is chosen where the languages are switched otherwise.
      await tester.tap(find.text(t('view_orig')));
      await settle(tester, 300);
      expect(find.text('Vâng.'), findsNothing);
      expect(Settings.instance.liveView, 'orig');
      // The small window, and back.
      await tester.tap(find.byKey(const ValueKey('float_on')));
      await settle(tester, 300);
      expect(find.byType(AppBar), findsNothing);
      expect(find.text('はい。'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('float_off')));
      await settle(tester, 300);
      expect(find.byType(AppBar), findsOneWidget);
      expect(floats, [true, false]);
      expect(tester.takeException(), isNull);
      final saved = Meeting.fromJson(
        Map<String, dynamic>.from(
          jsonDecode(
            dir
                .listSync(recursive: true)
                .whereType<File>()
                .firstWhere((f) => f.path.endsWith('meeting.json'))
                .readAsStringSync(),
          ) as Map,
        ),
      );
      expect(saved.translatePair, 'vi+ja');
      expect(saved.liveStt, 'soniox');
      expect(saved.meetingLang, 'vi+ja');
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
    });
  });
}
