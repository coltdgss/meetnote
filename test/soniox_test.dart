import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/projects.dart';
import 'package:meetnote/screens/settings_screen.dart';
import 'package:meetnote/screens/translate_ui.dart';
import 'package:meetnote/services/ai_translator.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/keep_meaning.dart';
import 'package:meetnote/services/live_stt.dart';
import 'package:meetnote/services/live_translate.dart';
import 'package:meetnote/services/project_memory.dart';
import 'package:meetnote/services/stt.dart';
import 'package:meetnote/services/term_pairs.dart';
import 'package:meetnote/services/translator.dart';
import 'package:meetnote/services/usage.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Soniox without a network: [handle] is given its answers.
class _Live extends SonioxLive {
  _Live() : super('k', language: 'vi+ja');
  final _over = Completer<void>();
  int frames = 0;

  /// Frames of voices sent before the meeting went on.
  int intro = 0;
  final texts = <String>[];
  @override
  Future<void> open() async {}
  @override
  void send(Uint8List pcm) => frames++;
  @override
  void introduce(List<(String, Uint8List)> voices, Set<String> taken) {
    super.introduce(voices, taken);
    intro = frames;
    frames = 0;
  }

  @override
  void sendText(String s) => texts.add(s);
  @override
  Future<void> end() async => close();
  @override
  void close() {
    if (!_over.isCompleted) _over.complete();
  }

  @override
  Future<void> get done => _over.future;
}

Map<String, dynamic> _said(
  String text,
  int from,
  int to, {
  String speaker = '1',
  String lang = 'ja',
  bool sure = true,
}) => {
  'text': text,
  'start_ms': from,
  'end_ms': to,
  'is_final': sure,
  'speaker': speaker,
  'language': lang,
  'translation_status': 'original',
};

Map<String, dynamic> _tr(
  String text, {
  String speaker = '1',
  String lang = 'vi',
  bool sure = true,
}) => {
  'text': text,
  'is_final': sure,
  'speaker': speaker,
  'language': lang,
  'translation_status': 'translation',
};

const _end = {'text': '<end>', 'is_final': true};

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final s = Settings.instance;
  late Directory dir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'uiLang': 'vi', 'plan': 'paid'});
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    dir = Directory.systemTemp.createTempSync('mn_sx');
    ProjectStore.instance.dirOverride = dir;
    await ProjectStore.instance.load(force: true);
    await s.load();
    s
      ..termPairs = []
      ..translateNoticeSeen = true;
    await s.set('translateBy', 'device');
  });
  tearDown(() async {
    for (final k in [ApiKey.soniox, ApiKey.anthropic]) {
      await s.setKey(k, '');
    }
    await s.set('translateBy', 'device');
    SonioxLive.translateRefused = false;
    TranslateEngine.instance = TranslateEngine.device;
    httpClient = http.Client();
    dir.deleteSync(recursive: true);
  });

  group('whole recording', () {
    late List<http.Request> asked;
    late File audio;
    setUp(() {
      asked = [];
      audio = File('${dir.path}/secret project.wav')..writeAsBytesSync([1, 2]);
    });

    void answer({
      bool refuseStrict = false,
      String status = 'completed',
      bool unknownJob = false,
    }) {
      httpClient = MockClient((r) async {
        asked.add(r);
        final path = r.url.path;
        if (r.method == 'DELETE') return http.Response('', 204);
        if (path == '/v1/files') return _json({'id': 'f1'}, 201);
        if (path == '/v1/transcriptions') {
          final body = jsonDecode(r.body) as Map;
          if (refuseStrict && body['language_hints_strict'] == true) {
            return _json({'message': 'not for these languages'}, 400);
          }
          return _json({'id': 't1', 'status': 'queued'}, 201);
        }
        if (path.endsWith('/transcript')) {
          return _json({
            'tokens': [
              for (final t in [
                _said('Xin', 0, 200, lang: 'vi'),
                _said(' chào', 200, 500, lang: 'vi'),
                _said('はい', 600, 900, speaker: '2'),
              ])
                {...t, 'confidence': 0.9},
            ],
          });
        }
        if (unknownJob && path.endsWith('/old')) {
          return _json({'message': 'not found'}, 404);
        }
        return _json({
          'status': status,
          'file_id': 'f1',
          'audio_duration_ms': 3600000,
          'error_message': status == 'error' ? 'bad sound' : null,
        });
      });
    }

    SonioxStt stt() => SonioxStt('k', pollEvery: Duration.zero);
    List<String> deleted() => [
      for (final r in asked)
        if (r.method == 'DELETE') r.url.path,
    ];

    test('is sent, read by speaker, paid for and deleted', () async {
      answer();
      final before = Usage.instance.spentToday;
      final jobs = <String?>[];
      final got = await stt().transcribe(
        audio,
        language: 'vi+ja',
        keyterms: ['ブリッジSE'],
        onJob: jobs.add,
      );
      expect([for (final l in got) l.text], ['Xin chào', 'はい']);
      expect(got[0].speaker, isNot(got[1].speaker));
      expect(got[1].start, 0.6);
      final upload = asked.first;
      expect(upload.headers['authorization'], 'Bearer k');
      // The name of the file may say what the meeting is about.
      expect(
        utf8.decode(upload.bodyBytes, allowMalformed: true),
        isNot(contains('secret')),
      );
      final body = jsonDecode(
        asked.firstWhere((r) => r.url.path == '/v1/transcriptions').body,
      ) as Map;
      expect(body['language_hints'], ['vi', 'ja']);
      expect(body['language_hints_strict'], true);
      expect(body['context'], {
        'terms': ['ブリッジSE'],
      });
      expect(jobs, ['t1', null]);
      expect(deleted(), ['/v1/transcriptions/t1', '/v1/files/f1']);
      expect(Usage.instance.spentToday - before, closeTo(0.10, 0.0001));
    });

    test('languages it cannot be held to are only hinted', () async {
      answer(refuseStrict: true);
      expect(await stt().transcribe(audio, language: 'vi'), hasLength(2));
    });

    test('a job begun before is only waited for', () async {
      answer();
      await stt().transcribe(audio, language: 'vi', resumeJob: 't1');
      expect(asked.any((r) => r.method == 'POST'), isFalse);
    });

    test('a job that is gone is sent again', () async {
      answer(unknownJob: true);
      final got = await stt().transcribe(
        audio,
        language: 'vi',
        resumeJob: 'old',
      );
      expect(got, hasLength(2));
      expect(asked.any((r) => r.url.path == '/v1/files'), isTrue);
    });

    test('a failed job is told, and leaves nothing there', () async {
      answer(status: 'error');
      final jobs = <String?>[];
      await expectLater(
        stt().transcribe(audio, language: 'vi', onJob: jobs.add),
        throwsA(
          isA<ApiException>().having(
            (e) => '$e',
            'text',
            contains('bad sound'),
          ),
        ),
      );
      expect(jobs.last, isNull);
      expect(deleted(), contains('/v1/files/f1'));
    });
  });

  test('the glossary is listened for in the languages spoken', () async {
    await savePairs([
      const TermPair(
        words: {'vi': 'kỹ sư cầu nối', 'ja': 'ブリッジSE', 'en': 'bridge SE'},
      ),
    ]);
    final m = Meeting(
      id: 'm',
      createdAt: DateTime(2026),
      title: '',
      audioFile: 'a.wav',
      meetingLang: 'vi+ja',
    );
    expect(glossaryWords(s, m), ['kỹ sư cầu nối', 'ブリッジSE']);
  });

  group('translated while heard', () {
    late _Live c;
    late LiveTranscriber live;
    late List<_Live> made;
    // Three seconds of voice, for the lines to be about something.
    final voice = Uint8List.view(
      Int16List.fromList([
        for (var i = 0; i < 1600; i++) i % 80 < 40 ? 6000 : -6000,
      ]).buffer,
    );
    setUp(() async {
      made = [];
      live = LiveTranscriber('soniox', () {
        made.add(_Live()..translate = ('vi', 'ja'));
        return made.last;
      });
      for (var i = 0; i < 30; i++) {
        live.add(voice);
      }
      await Future<void>.delayed(Duration.zero);
      c = made.single;
    });
    tearDown(() => live.dispose());

    test('is asked for with the glossary, both ways', () {
      c.translateTerms = [('kỹ sư cầu nối', 'ブリッジSE')];
      expect(c.config['translation'], {
        'type': 'two_way',
        'language_a': 'vi',
        'language_b': 'ja',
      });
      expect((c.config['context'] as Map)['translation_terms'], [
        {'source': 'kỹ sư cầu nối', 'target': 'ブリッジSE'},
        {'source': 'ブリッジSE', 'target': 'kỹ sư cầu nối'},
      ]);
      expect(SonioxLive('k').config.containsKey('translation'), isFalse);
    });

    test('runs along before the sentence ends, then stays with its line', () {
      expect(live.translates, isTrue);
      c.handle({
        'tokens': [
          _said('明日の', 0, 400),
          _said('会議', 400, 800, sure: false),
          _tr('Cuộc họp'),
          _tr(' ngày', sure: false),
        ],
      });
      expect(live.lines, isEmpty);
      expect(live.interim, '明日の会議');
      expect(live.interimTranslation, 'Cuộc họp ngày');
      c.handle({
        'tokens': [_said('会議です', 400, 900), _tr(' ngày mai'), _end],
      });
      expect(live.lines.single.text, '明日の会議です');
      expect(live.lines.single.lang, 'ja');
      expect(live.lines.single.translation, 'Cuộc họp ngày mai');
      expect(live.interimTranslation, isEmpty);
    });

    test('words of it that come late join the line they belong to', () {
      c.handle({
        'tokens': [_said('はい', 0, 400), _end, _tr('Vâng')],
      });
      expect(live.lines.single.translation, 'Vâng');
      c.handle({
        'tokens': [_tr(', đúng vậy')],
      });
      expect(live.lines.single.translation, 'Vâng, đúng vậy');
      // Another speaker has begun meanwhile.
      c.handle({
        'tokens': [
          _said('Tốt', 1000, 1300, speaker: '2', lang: 'vi'),
          _tr(' ạ'),
          _tr('いいです', speaker: '2', lang: 'ja'),
          _end,
        ],
      });
      expect(live.lines.first.translation, 'Vâng, đúng vậy ạ');
      expect(live.lines.last.translation, 'いいです');
    });

    test('a number lost in it is marked', () {
      c.handle({
        'tokens': [_said('予算は350万円です', 0, 900), _tr('Ngân sách là yên'), _end],
      });
      expect(live.lines.single.translationDoubt, isTrue);
    });

    test('a service only busy is asked to translate again', () {
      runZonedGuarded(() {
        SonioxLive('k').handle({
          'error_code': 503,
          'error_message': 'translation service unavailable',
        });
      }, (_, _) {});
      expect(SonioxLive.translateRefused, isFalse);
    });

    test('someone who talks on gets lines of the usual length', () {
      // Heard and translated piece by piece, with no pause.
      const pieces = [
        ('Tuần này chúng ta cần chốt báo giá cho khách hàng', '今週は見積もりを'),
        (' ở Tokyo và gửi hợp đồng cho phòng pháp chế xem,', '確定し、契約書を'),
        (' còn phần thiết kế thì anh Nam sẽ gửi lại vào thứ sáu', '設計は金曜日に'),
        (' để bên sản xuất kịp đặt linh kiện trước cuối tháng.', '月末までに'),
      ];
      var ms = 0;
      for (final (said, translated) in pieces) {
        c.handle({
          'tokens': [
            for (final w in RegExp(r'\s*\S+').allMatches(said))
              _said(w[0]!, ms, ms += 200, lang: 'vi'),
            _tr(translated, lang: 'ja'),
          ],
        });
      }
      c.handle({
        'tokens': [_end],
      });
      expect(live.lines, hasLength(2));
      expect(live.lines.first.text, endsWith('xem,'));
      expect(live.lines.first.translation, '今週は見積もりを確定し、契約書を');
      expect(live.lines.last.translation, '設計は金曜日に月末までに');
      expect(live.lines.last.start, closeTo(live.lines.first.end, .01));
      expect(live.lines.every((l) => l.speaker == 'A'), isTrue);
    });

    test('going over to the other language begins a line', () {
      c.handle({
        'tokens': [
          _said('Tôi xin phép', 0, 400, lang: 'vi'),
          _said(' trình bày', 400, 800, lang: 'vi'),
          _said('本日は', 900, 1200),
          _said('どうぞよろしく', 1200, 1500),
        ],
      });
      expect(live.lines.single.text, 'Tôi xin phép trình bày');
      // Its translation comes late, and is told by its language.
      c.handle({
        'tokens': [_tr('説明いたします', lang: 'ja')],
      });
      expect(live.lines.single.translation, '説明いたします');
      c.handle({
        'tokens': [
          _said('お願いします', 1500, 1900),
          _tr('Hôm nay mong được giúp đỡ'),
          _end,
        ],
      });
      expect(live.lines, hasLength(2));
      expect(live.lines.last.text, '本日はどうぞよろしくお願いします');
      expect(live.lines.last.lang, 'ja');
      expect(live.lines.last.translation, 'Hôm nay mong được giúp đỡ');
      expect(live.lines.last.start, closeTo(.9, .01));
    });

    test('a borrowed word stays in its line', () {
      c.handle({
        'tokens': [
          _said('Anh gửi', 0, 300, lang: 'vi'),
          _said('稟議書', 300, 600),
          _said(' cho sếp nhé', 600, 900, lang: 'vi'),
          _tr('稟議書を上司に送って', lang: 'ja'),
          _end,
        ],
      });
      expect(live.lines.single.text, 'Anh gửi稟議書 cho sếp nhé');
      expect(live.lines.single.lang, 'vi');
      expect(live.lines.single.translation, '稟議書を上司に送って');
    });

    test('the same people keep their labels after a new connection', () async {
      c.handle({
        'tokens': [
          _said('はい', 0, 1900),
          _end,
          _said('Vâng', 2000, 3000, speaker: '2', lang: 'vi'),
          _end,
        ],
      });
      // B spoke too little to be known again.
      expect(live.lines.map((l) => l.speaker), ['A', 'B']);
      for (var i = 0; i < 25; i++) {
        live.add(voice);
      }
      c.handle({
        'tokens': [_said('Đồng ý', 3000, 5200, speaker: '2', lang: 'vi'), _end],
      });
      c.close();
      await Future<void>.delayed(const Duration(milliseconds: 2100));
      live.add(voice);
      await Future<void>.delayed(Duration.zero);
      final d = made.last;
      expect(d, isNot(c));
      // B first (spoke last): 2.0 s and a pause; then A: 1.7 s and a pause.
      expect(d.intro, inInclusiveRange(46, 49));
      expect(d.texts.single, '{"type":"finalize"}');
      d.handle({
        'tokens': [
          _said('Đồng ý', 0, 1900, lang: 'vi', speaker: '1'),
          _tr('はい', lang: 'ja', speaker: '1'),
          _end,
          _said('はい', 2700, 4200, speaker: '2'),
          {'text': '<fin>', 'is_final': true},
        ],
      });
      expect(live.lines, hasLength(3));
      expect(live.interim, isEmpty);
      final at = live.lines.last.end;
      d.handle({
        'tokens': [
          _said('では', 5000, 5400, speaker: '2'),
          _end,
          _said('Vâng', 5500, 5900, speaker: '1', lang: 'vi'),
          _end,
          _said('Chào', 6000, 6400, speaker: '3', lang: 'vi'),
          _end,
        ],
      });
      expect(live.lines.skip(3).map((l) => l.speaker), ['A', 'B', 'C']);
      expect(live.lines[3].start, inInclusiveRange(at, at + 1));
    });

    test('what the meeting is about goes along', () {
      c.topic = 'Bàn giao dự án';
      expect((c.config['context'] as Map)['general'], [
        {'key': 'setting', 'value': 'business meeting'},
        {'key': 'topic', 'value': 'Bàn giao dự án'},
      ]);
    });

    test('lost, the sound without an answer is sent again', () async {
      c.handle({
        'tokens': [_said('はい', 0, 1000), _tr('Vâng'), _end],
      });
      c.close();
      await Future<void>.delayed(Duration.zero);
      expect(live.connected, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 2100));
      live.add(voice);
      await Future<void>.delayed(Duration.zero);
      expect(made, hasLength(2));
      // From second 1 to 3, and the new tenth.
      expect(made.last.frames, 21);
      expect(live.gaps, isEmpty);
      made.last.handle({
        'tokens': [_said('会議です', 0, 900), _tr('Họp'), _end],
      });
      expect(live.lines.last.start, closeTo(1, .01));
      expect(live.lines, hasLength(2));
    });

    test('no answer while people speak: replaced within seconds', () async {
      for (var i = 0; i < 100; i++) {
        live.add(voice);
      }
      await Future<void>.delayed(Duration.zero);
      expect(made, hasLength(1));
      for (var i = 0; i < 30; i++) {
        live.add(voice);
      }
      await Future<void>.delayed(Duration.zero);
      expect(made, hasLength(2));
      expect(live.gaps, isEmpty);
      expect(made.last.frames, greaterThan(100));
      // The sound sent again all at once is not taken for silence.
      live.add(voice);
      await Future<void>.delayed(Duration.zero);
      expect(made, hasLength(2));
    });

    test('turned back into the language it was said in: dropped', () {
      c.handle({
        'tokens': [
          _said('Chúng tôi sẽ gửi báo giá', 0, 800, sure: false),
          _tr('Chúng tôi gửi báo giá', sure: false),
        ],
      });
      expect(live.interim, isNotEmpty);
      expect(live.interimTranslation, isEmpty);
      c.handle({
        'tokens': [
          _said('Chúng tôi sẽ gửi báo giá', 0, 900),
          _tr('Chúng tôi gửi báo giá'),
          _end,
          _tr(' hôm nay'),
        ],
      });
      expect(live.lines.single.translation, isNull);
      expect(live.lines.single.lang, isNull);
      expect(live.takeUntranslated(), [same(live.lines.single)]);
      expect(live.takeUntranslated(), isEmpty);
    });

    test('dropped too when the wrong words come late', () {
      c.handle({
        'tokens': [_said('Chúng tôi đồng ý', 0, 900), _end, _tr('Tôi đồng ý')],
      });
      expect(live.lines.single.translation, isNull);
      expect(live.takeUntranslated(), hasLength(1));
    });

    test('dropped or missing, the analysis AI translates it', () async {
      await s.setKey(ApiKey.soniox, 'k');
      await s.setKey(ApiKey.anthropic, 'k');
      await s.set('llmProvider', 'claude');
      await s.set('liveStt', 'soniox');
      await s.set('translateBy', 'live');
      applyTranslateEngine();
      httpClient = MockClient(
        (_) async => _json({
          'stop_reason': 'end_turn',
          'content': [
            {
              'type': 'text',
              'text': jsonEncode({'translation': '見積書を送ります'}),
            },
          ],
        }),
      );
      final tr = LiveTranslator(
        live,
        spoken: () => ['vi', 'ja'],
        reader: () => 'vi',
        other: () => null,
        terms: () => const [],
      );
      addTearDown(tr.close);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      c.handle({
        'tokens': [
          _said('Chúng tôi sẽ gửi báo giá', 0, 900),
          _tr('Chúng tôi gửi báo giá'),
          _end,
        ],
      });
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(live.lines.single.translation, '見積書を送ります');
      expect(live.lines.single.lang, 'vi');
      c.handle({
        'tokens': [_said('Chúng tôi đồng ý', 1000, 1900, lang: 'vi'), _end],
      });
      await tr.settle();
      expect(live.lines.last.translation, '見積書を送ります');
    });

    test('says who is speaking before the line ends', () {
      c.handle({
        'tokens': [_said('はい', 0, 300, speaker: '7', sure: false)],
      });
      expect(live.interimSpeaker, 'A');
    });

    test('refused, the transcript goes on without it', () {
      runZonedGuarded(() {
        SonioxLive('k').handle({
          'error_code': 400,
          'error_message': 'Invalid translation config',
        });
      }, (_, _) {});
      final next = SonioxLive('k')..translate = ('vi', 'ja');
      expect(next.translates, isFalse);
      expect(next.config.containsKey('translation'), isFalse);
    });

    test('the live translator leaves its lines alone', () async {
      await s.setKey(ApiKey.soniox, 'k');
      await s.set('liveStt', 'soniox');
      await s.set('translateBy', 'live');
      applyTranslateEngine();
      httpClient = MockClient((_) async => fail('nothing is to be sent'));
      final tr = LiveTranslator(
        live,
        spoken: () => ['vi', 'ja'],
        reader: () => 'vi',
        other: () => null,
        terms: () => const [],
      );
      addTearDown(tr.close);
      c.handle({
        'tokens': [_said('はい', 0, 400), _end],
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(live.lines.single.translation, isNull);
    });
  });

  test('the language is told from the writing, or not at all', () {
    const two = ['vi', 'ja'];
    expect(writtenIn('Chúng tôi sẽ gửi báo giá', two), 'vi');
    expect(writtenIn('明日の会議です', two), 'ja');
    expect(writtenIn('Anh 田中 đã gửi báo giá hôm qua rồi', two), 'vi');
    expect(writtenIn('Zoom', two), isNull);
    expect(writtenIn('2026', two), isNull);
    expect(writtenIn('資料', ['ja', 'zh']), isNull);
    expect(writtenIn('we will send it to you', ['en', 'de']), 'en');
  });

  test('two languages are translated between, never three', () {
    expect(streamPair(['vi', 'ja'], 'vi', null), ('vi', 'ja'));
    expect(streamPair(['ja'], 'vi', null), ('ja', 'vi'));
    expect(streamPair(['vi'], 'vi', 'ja'), ('vi', 'ja'));
    expect(streamPair(['vi', 'ja'], 'en', null), isNull);
    expect(streamPair(['vi'], 'vi', null), isNull);
  });

  test('translating costs more, by the hour', () {
    expect(livePerHour('soniox'), 0.12);
    expect(livePerHour('soniox', translated: true), 0.18);
  });

  group('who translates', () {
    test('the device, unless the user chose otherwise and it can', () async {
      applyTranslateEngine();
      expect(TranslateEngine.instance, same(TranslateEngine.device));
      await s.set('translateBy', 'live');
      await s.set('liveStt', 'soniox');
      applyTranslateEngine();
      expect(TranslateEngine.instance.byAi, isFalse); // no key
      await s.setKey(ApiKey.soniox, 'k');
      applyTranslateEngine();
      expect(TranslateEngine.instance.streams, isTrue);
      expect(TranslateEngine.instance.needsPacks, isFalse);
      await s.set('liveStt', 'local');
      applyTranslateEngine();
      expect(TranslateEngine.instance.streams, isFalse);
    });

    test('the AI is told the terms and what was said before', () async {
      await s.setKey(ApiKey.anthropic, 'k');
      await s.set('llmProvider', 'claude');
      await s.set('translateBy', 'ai');
      applyTranslateEngine();
      expect(TranslateEngine.instance.byAi, isTrue);
      late String sent;
      httpClient = MockClient((r) async {
        sent = r.body;
        return _json({
          'stop_reason': 'end_turn',
          'content': [
            {
              'type': 'text',
              'text': jsonEncode({'translation': ' Vâng. '}),
            },
          ],
        });
      });
      final got = await TranslateEngine.instance.translateIn(
        'はい',
        'ja',
        'vi',
        words: [('ブリッジSE', 'kỹ sư cầu nối')],
        before: ['よろしいですか'],
      );
      expect(got, 'Vâng.');
      expect(sent, contains('ブリッジSE = kỹ sư cầu nối'));
      expect(sent, contains('よろしいですか'));
    });
  });

  testWidgets('the running translation is picked only where Soniox hears', (
    tester,
  ) async {
    await s.setKey(ApiKey.anthropic, 'k');
    await s.set('liveStt', 'local');
    await s.set('translateBy', 'device');
    Future<void> show() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ListenableBuilder(
                listenable: s,
                builder: (_, _) => const TranslateSettings(),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    await show();
    final pick = find.byKey(const ValueKey('translate_by_live'));
    await tester.ensureVisible(pick);
    await tester.tap(pick);
    await tester.pump();
    expect(s.translateBy, 'device');
    await s.setKey(ApiKey.soniox, 'k');
    await s.set('liveStt', 'soniox');
    await tester.pump();
    await tester.tap(pick);
    await tester.pump();
    expect(s.translateBy, 'live');
    expect(tester.takeException(), isNull);
  });

  testWidgets('on-device hearing is said, with a way to the service', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await s.setKey(ApiKey.soniox, 'k');
    await s.set('sttProvider', 'soniox');
    await s.set('liveStt', 'local');
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () => openSettingsPage(c, 'ai'),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('heard_on_device')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('hear_with_service')));
    await tester.pumpAndSettle();
    expect(s.liveStt, 'soniox');
    expect(find.byKey(const ValueKey('heard_on_device')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
