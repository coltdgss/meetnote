import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/live_translate.dart';
import 'package:meetnote/services/local_speech.dart';
import 'package:meetnote/services/pipeline.dart';
import 'package:meetnote/services/stt.dart';
import 'package:meetnote/services/term_pairs.dart';
import 'package:meetnote/services/translator.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers with [text], or fails.
class _Stt implements SpeechToText {
  _Stt(this.text);
  final String? text;

  @override
  Future<List<Segment>> transcribe(
    File audio, {
    required String language,
    List<String> keyterms = const [],
    void Function(String)? onProgress,
    String? resumeJob,
    void Function(String? job)? onJob,
    double durationSec = 0,
  }) async {
    if (text == null) throw const TooSlow();
    return [Segment(speaker: 'A', text: text!, start: 0, end: 4)];
  }
}

/// Writes the language in front, and takes it off again on the way back.
class _Translate extends TranslateEngine {
  final have = {'en', 'vi', 'ja'};
  bool broken = false, hangs = false;
  int closed = 0;

  @override
  bool get available => true;
  @override
  Future<Set<String>> models() async => {...have};
  @override
  Future<void> download(String lang) async {}
  @override
  Future<void> delete(String lang) async {}
  @override
  Future<Map<String, double>> identify(String text) async => {};
  @override
  Future<String> translate(String text, String from, String to) async {
    if (hangs) await Completer<void>().future;
    if (broken) throw Exception('no model');
    return text.startsWith('$from:') ? text.substring(3) : '$to:$text';
  }

  @override
  Future<void> close() async => closed++;
}

const _nano = LocalModelKind.cohereNano;
const _light = LocalModelKind.transducer;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir, packs;
  final store = MeetingStore.instance;
  final before = (LocalPacks.rootDir, Pipeline.hearAgainWith);
  var asked = <LocalModel>[];
  String? answer;

  void install(LocalModelKind kind) {
    final p = localPacks.firstWhere((p) => p.kind == kind);
    File('${packs.path}/${p.id}/.ready').createSync(recursive: true);
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'liveStt': 'local',
      'autoGlossary': false,
      'voiceMatch': false,
      'calendarLink': false,
      'liveLocalDefault': true,
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (c) async => null,
        );
    await Settings.instance.load();
    dir = Directory.systemTemp.createTempSync('again');
    packs = Directory.systemTemp.createTempSync('packs');
    store.useRoot(dir);
    LocalPacks.rootDir = () async => packs;
    LocalPacks.onWindows = false;
    LocalPacks.strongPhone = true;
    File('${packs.path}/silero_vad.onnx').writeAsBytesSync(Uint8List(643854));
    install(_light);
    asked = [];
    answer = 'câu chép lại rõ hơn hẳn lúc họp';
    Pipeline.hearAgainWith = (m) {
      asked.add(m);
      return _Stt(answer);
    };
  });
  tearDown(() {
    LocalPacks.strongPhone = false;
    LocalPacks.rootDir = before.$1;
    Pipeline.hearAgainWith = before.$2;
    dir.deleteSync(recursive: true);
    packs.deleteSync(recursive: true);
  });

  Future<Meeting> finish({
    String live = 'local',
    bool tried = false,
    String? translation,
  }) async {
    final m = Meeting(
      id: 'm',
      title: 'T',
      createdAt: DateTime(2026, 12, 26),
      audioFile: 'audio.wav',
      durationSec: 4,
      meetingLang: 'vi',
      liveStt: live,
      livePending: true,
      heardAgain: tried,
      segments: [
        Segment(
          speaker: 'A',
          text: 'câu lúc họp',
          start: 0,
          end: 4,
          translation: translation,
        ),
      ],
    );
    await store.save(m);
    File('${dir.path}/m/audio.wav').writeAsBytesSync(Uint8List(44 + 4 * 32000));
    await Pipeline.instance.process('m');
    return (await store.load('m'))!;
  }

  test('a phone hears the meeting again with the better pack', () async {
    install(_nano);
    final m = await finish();
    expect(asked.single.kind, _nano);
    expect(asked.single.language, 'vi');
    expect(m.segments.single.text, answer);
    expect(m.livePending, isFalse);
    expect(m.heardAgain, isTrue);
  });

  test('during the meeting the light pack is used', () async {
    install(_nano);
    final p = LocalPacks.instance;
    expect((await p.modelFor('vi', live: true))!.kind, _light);
    expect((await p.modelFor('vi'))!.kind, _nano);
    // Nothing else knows Japanese here: better this one than none.
    expect((await p.modelFor('ja', live: true))!.kind, _nano);
    expect(await p.modelForAfterwards('ja'), isNull);
  });

  test('the live lines stay when that fails or makes no sense', () async {
    install(_nano);
    for (final bad in [null, 'ừ']) {
      answer = bad;
      final m = await finish();
      expect(m.segments.single.text, 'câu lúc họp', reason: '$bad');
      expect(m.livePending, isFalse);
    }
  });

  group('a meeting translated live', () {
    late _Translate engine;
    setUp(() async {
      final was = TranslateEngine.instance;
      addTearDown(() => TranslateEngine.instance = was);
      TranslateEngine.instance = engine = _Translate();
      await Settings.instance.set('translateTo', 'ja');
      install(_nano);
    });

    void stays(Meeting m) {
      expect(m.segments.single.text, 'câu lúc họp');
      expect(m.segments.single.translation, '会議中の文');
      expect(m.livePending, isFalse);
    }

    test('is heard again and the new lines are translated', () async {
      final m = await finish(translation: '会議中の文');
      expect(asked, hasLength(1));
      expect(m.segments.single.text, answer);
      expect(m.segments.single.translation, 'ja:$answer');
      expect(m.segments.single.lang, 'vi');
      expect(engine.closed, 1);
    });

    test('keeps glossary terms and corrected words', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (c) async => dir.path,
          );
      final s = Settings.instance;
      await s.setBool('autoGlossary', true);
      await s.learnFix('báo dá', 'báo giá');
      await savePairs([
        const TermPair(words: {'vi': 'báo giá', 'ja': '見積書'}),
      ]);
      answer = 'gửi báo dá cho khách';
      final m = await finish(translation: '会議中の文');
      final l = m.segments.single;
      expect(l.text, 'gửi báo giá cho khách');
      expect(l.original, 'gửi báo dá cho khách');
      expect(l.translation, contains('見積書'));
      expect(l.translationDoubt, isFalse);
    });

    test('stays as it was when the translation fails', () async {
      engine.broken = true;
      stays(await finish(translation: '会議中の文'));
      expect(asked, hasLength(1));
    });

    test('is not heard for nothing when a pack is gone', () async {
      engine.have.remove('ja');
      final m = await finish(translation: '会議中の文');
      stays(m);
      expect(asked, isEmpty);
      expect(m.heardAgain, isFalse);
    });
  });

  test('translating a finished meeting ends at its limit', () async {
    final was = TranslateEngine.instance;
    addTearDown(() => TranslateEngine.instance = was);
    TranslateEngine.instance = _Translate()..hangs = true;
    await expectLater(
      translateLines(
        [Segment(speaker: 'A', text: 'xin chào', start: 0, end: 1)],
        spoken: ['vi'],
        reader: 'ja',
        other: null,
        limit: const Duration(milliseconds: 50),
      ),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('not without the pack, a second time, on a PC or online', () async {
    await finish();
    install(_nano);
    await finish(tried: true);
    await finish(live: 'soniox');
    LocalPacks.onWindows = true;
    await finish();
    expect(asked, isEmpty);
  });
}
