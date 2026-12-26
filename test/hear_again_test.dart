import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/local_speech.dart';
import 'package:meetnote/services/pipeline.dart';
import 'package:meetnote/services/stt.dart';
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

  test('lines translated during the meeting keep their translation', () async {
    install(_nano);
    final m = await finish(translation: '会議中の文');
    expect(asked, isEmpty);
    expect(m.segments.single.text, 'câu lúc họp');
    expect(m.segments.single.translation, '会議中の文');
    expect(m.livePending, isFalse);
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
