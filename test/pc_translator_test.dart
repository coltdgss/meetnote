import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/legal.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/translate_ui.dart';
import 'package:meetnote/services/keep_meaning.dart';
import 'package:meetnote/services/live_translate.dart';
import 'package:meetnote/services/local_speech.dart';
import 'package:meetnote/services/meeting_alarms.dart';
import 'package:meetnote/services/notify.dart';
import 'package:meetnote/services/pc_translator.dart';
import 'package:meetnote/services/readiness.dart';
import 'package:meetnote/services/tell_language.dart';
import 'package:meetnote/services/term_pairs.dart';
import 'package:meetnote/services/translate_packs.dart';
import 'package:meetnote/services/translator.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A PC's engine without the model: one pack, told terms and context.
class _Pc extends PcTranslator {
  _Pc() : super(server: '/none');
  bool here = false;
  int downloads = 0;
  final asked = <(String, List<(String, String)>, List<String>)>[];
  String Function(String text, List<String> before)? answer;

  @override
  bool get available => true;
  @override
  Future<Set<String>> models() async =>
      here ? {'vi', 'ja', 'en', 'ko'} : const {'en'};
  @override
  Future<void> download(String lang) async {
    downloads++;
    here = true;
  }

  @override
  Future<void> delete(String lang) async => here = false;
  @override
  Future<void> prepare() async {}
  @override
  Future<String> translateIn(
    String text,
    String from,
    String to, {
    List<(String, String)> words = const [],
    List<String> before = const [],
  }) async {
    asked.add((text, words, before));
    return answer?.call(text, before) ?? '$to:$text';
  }

  @override
  Future<void> close() async {}
}

Segment _seg(String text, double start) =>
    Segment(speaker: 'A', text: text, start: start, end: start + 2);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('prompt', () {
    test('has the terms and the lines before', () {
      final p = pcPrompt(
        'Mười kỹ sư cầu nối',
        'ja',
        words: [('kỹ sư cầu nối', 'ブリッジSE')],
        before: ['Chào chị', 'はい'],
      );
      expect(p, contains('kỹ sư cầu nối translates to ブリッジSE'));
      expect(p, contains('Chào chị\nはい'));
      expect(p, contains('into Japanese'));
      expect(p, endsWith('[Source Text]\nMười kỹ sư cầu nối'));
    });

    test('Chinese is written as in Taiwan', () {
      expect(pcPrompt('Chào', 'zh'), contains('into Traditional Chinese.'));
    });
  });

  test('what cannot be the translation is told', () {
    expect(pcPlausible('はい', 'Vâng ạ', 'vi'), isTrue);
    expect(pcPlausible('Chào chị nhé', 'はい', 'ja'), isTrue);
    expect(pcPlausible('OK Zoom', 'OK Zoom', 'ja'), isTrue);
    // Not translated at all.
    expect(pcPlausible('見積書は今週中にいただけますか', '見積書は今週中にいただけますか', 'vi'), isFalse);
    expect(
      pcPlausible(
        'Bên em gửi báo giá trong tuần này',
        'Bên em gửi báo giá trong tuần này',
        'ja',
      ),
      isFalse,
    );
    // Round and round.
    expect(pcPlausible('はい', 'vâng ' * 60, 'vi'), isFalse);
  });

  test('languages are told by common words', () {
    String best(String s) {
      final r = tellLanguage(s).entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      return r.first.key;
    }

    expect(best('We will send it to you this week'), 'en');
    expect(best('ban minh gui cho anh nhe'), 'vi');
    expect(best('wir haben das nicht'), 'de');
    expect(best('我們開會吧'), 'zh');
    expect(best('検収対応済'), 'ja');
    expect(tellLanguage('123'), isEmpty);
  });

  group('translating', () {
    const pairs = [
      TermPair(words: {'vi': 'kỹ sư cầu nối', 'ja': 'ブリッジSE'}),
    ];

    test('hands over terms and context, once', () async {
      final e = _Pc()..answer = (_, _) => 'ブリッジSEを20人';
      final r = await translateKeeping(
        e,
        'Kỹ sư cầu nối 20 người',
        'vi',
        'ja',
        terms: pairs,
        before: ['Chào chị'],
      );
      expect(r.text, 'ブリッジSEを20人');
      expect(r.doubt, isFalse);
      expect(e.asked.single.$2, [('Kỹ sư cầu nối', 'ブリッジSE')]);
      expect(e.asked.single.$3, ['Chào chị']);
    });

    test('a lost number is asked again without context, else shown', () async {
      final e = _Pc()..answer = (_, before) => before.isEmpty ? '20人です' : '人です';
      var r = await translateKeeping(e, '20 người', 'vi', 'ja', before: ['a']);
      expect((r.text, r.doubt), ('20人です', false));
      e.answer = (_, _) => '人です';
      r = await translateKeeping(e, '20 người', 'vi', 'ja', before: ['a']);
      expect((r.text, r.doubt), ('人です [20]', true));
    });

    test('the lines before: three at most, not from long ago', () {
      final lines = [
        _seg('một', 0),
        for (var i = 0; i < 4; i++) _seg('câu $i', 100.0 + i * 3),
      ];
      expect(linesBefore(lines, 4), ['câu 0', 'câu 1', 'câu 2']);
      expect(linesBefore(lines, 1), isEmpty);
      expect(linesBefore(lines, 0), isEmpty);
      expect(linesBefore(lines, -1), isEmpty);
    });
  });

  group('server', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('mn_pc'));
    tearDown(() => dir.deleteSync(recursive: true));

    /// Stands in for llama-server: answers with the port's own key only.
    Future<PcTranslator> fake(String body) async {
      final py = File('${dir.path}/server.py')..writeAsStringSync(body);
      final sh = File('${dir.path}/server.sh')
        ..writeAsStringSync('#!/bin/sh\nexec python3 "${py.path}" "\$@"\n');
      Process.runSync('chmod', ['+x', sh.path]);
      return PcTranslator(
        server: sh.path,
        model: () async => File('${dir.path}/model.gguf'),
      );
    }

    test('starts, answers with the key, and is started again after a '
        'crash', () async {
      final e = await HttpOverrides.runWithHttpOverrides(
        () => fake('''
import json, os, sys
from http.server import BaseHTTPRequestHandler, HTTPServer
port = int(sys.argv[sys.argv.index('--port') + 1])
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        self.send_response(200); self.end_headers()
    def do_POST(self):
        q = json.loads(self.rfile.read(int(self.headers.get('content-length') or 0) or 0) or '{}') if self.headers.get('content-length') else self.chunks()
        ok = self.headers['authorization'] == 'Bearer ' + os.environ['LLAMA_API_KEY']
        text = q['messages'][0]['content']
        if 'boom' in text: os._exit(1)
        self.send_response(200 if ok else 401); self.end_headers()
        self.wfile.write(json.dumps({'choices': [{'finish_reason': 'stop',
          'message': {'content': 'はい、' + str(os.getpid())}}]}).encode())
    def chunks(self):
        b = b''
        while True:
            n = int(self.rfile.readline(), 16)
            b += self.rfile.read(n); self.rfile.readline()
            if n == 0: return json.loads(b)
HTTPServer(('127.0.0.1', port), H).serve_forever()
'''),
        _Real(),
      );
      await HttpOverrides.runWithHttpOverrides(() async {
        addTearDown(e.close);
        final first = await e.translate('Vâng ạ', 'vi', 'ja');
        expect(first, startsWith('はい、'));
        // The same one goes on.
        expect(await e.translate('Vâng ạ', 'vi', 'ja'), first);
        await expectLater(e.translate('boom', 'vi', 'ja'), throwsA(anything));
        await Future<void>.delayed(const Duration(milliseconds: 200));
        final second = await e.translate('Vâng ạ', 'vi', 'ja');
        expect(second, isNot(first));
      }, _Real());
    });

    test('one that does not come up says why', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final e = await fake('import sys; sys.exit("no model")');
        await expectLater(
          e.translate('Vâng', 'vi', 'ja'),
          throwsA(predicate((x) => '$x'.contains('no model'))),
        );
        await e.close();
      }, _Real());
    });
  }, skip: Platform.isWindows);

  group('interface', () {
    late _Pc engine;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
            (call) async =>
                call.method == 'readAll' ? <String, String>{} : null,
          );
      await Settings.instance.load();
      Settings.instance
        ..uiLang = 'vi'
        ..legalAccepted = legalVersion
        ..translateNoticeSeen = true
        ..liveTranslate = true
        ..quickLang = 'vi+ja';
      TranslateEngine.instance = engine = _Pc();
    });
    tearDown(() => TranslateEngine.instance = MlKitEngine());

    testWidgets('one pack for all languages, no word of Google', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(500, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: TranslateSettings()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(GoogleAttribution), findsNothing);
      expect(find.textContaining('Google'), findsNothing);
      expect(find.textContaining('Hy-MT3'), findsWidgets);
      final get = find.byKey(const ValueKey('translate_pack_get'));
      expect(
        find.descendant(of: get, matching: find.textContaining('1348 MB')),
        findsOneWidget,
      );
      await tester.tap(get);
      await tester.pumpAndSettle();
      expect(engine.downloads, 1);
      expect(get, findsNothing);
      expect(TranslatePacks.instance.has('ko'), isTrue);

      // Gone again, with a question first.
      final here = find.byKey(const ValueKey('translate_pack_here'));
      await tester.tap(
        find.descendant(of: here, matching: find.byType(IconButton)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, t('delete')));
      await tester.pumpAndSettle();
      expect(engine.here, isFalse);
      expect(here, findsNothing);
      expect(get, findsOneWidget);
    });

    testWidgets('how far the download is, and a way out', (tester) async {
      engine.progress.value = .42;
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: TranslatePackCard(lang: 'vi+ja')),
        ),
      );
      await tester.pumpAndSettle();
      // Nothing is being downloaded: no bar.
      expect(find.text('42%'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a meeting keeps saying who translated it', (tester) async {
      final m = Meeting(
        id: 'a',
        title: 'a',
        createdAt: DateTime(2026),
        audioFile: 'a.wav',
        translatedOnPc: true,
      );
      expect(
        Meeting.fromJson(jsonDecode(jsonEncode(m.toJson()))).translatedOnPc,
        isTrue,
      );
      await tester.pumpWidget(
        const MaterialApp(home: Material(child: TranslateCredit(byPc: false))),
      );
      expect(find.byType(GoogleAttribution), findsOneWidget);
    });
  });

  group('reminders on Windows', () {
    final now = DateTime(2026, 12, 28, 9);

    test('the plan has the time, the links and the start button', () {
      final soon = MeetingPrep(id: 'p 1', name: 'Họp <A> & B')
        ..startAt = now.add(const Duration(hours: 1))
        ..remind = 10;
      final plan = MeetingAlarms.windowsPlan([soon], now).single;
      expect(
        plan['at'],
        now.add(const Duration(minutes: 50)).millisecondsSinceEpoch,
      );
      expect(plan['link'], 'meetnote:prep/p%201');
      expect(plan['title'], 'Họp <A> & B');
      expect(plan['buttonLink'], 'meetnote:prepRecord/p%201');
    });

    test('links open the right thing, others nothing', () {
      final opened = <String>[];
      Notify.onOpen = (id, {share = false}) => opened.add('open $id $share');
      Notify.onPrep = (id, {record = false}) => opened.add('prep $id $record');
      addTearDown(() {
        Notify.onOpen = null;
        Notify.onPrep = null;
      });
      for (final l in [
        'meetnote:prep/p%201',
        'meetnote:prepRecord/p1',
        'meetnote:meeting/m1',
        'meetnote:share/m1/',
        'meetnote:delete/m1',
        'meetnote:meeting/a/b',
        'meetnote:meeting/%zz',
      ]) {
        Notify.openedForTest(l);
      }
      expect(opened, [
        'prep p 1 false',
        'prep p1 true',
        'open m1 false',
        'open m1 true',
      ]);
    });
  });

  test('a strong PC is told of the most accurate pack', () {
    final win = LocalPacks.onWindows, ram = LocalPacks.ramMb;
    addTearDown(() {
      LocalPacks.onWindows = win;
      LocalPacks.ramMb = ram;
    });
    LocalPacks.onWindows = true;
    LocalPacks.ramMb = 16000;
    final nano = localPacks.first;
    final light = {
      for (final p in localPacks)
        if (p != nano) p.id,
    };
    List<String> tips(Set<String> installed) => [
      for (final x in readyTips(
        ReadyState(
          liveStt: 'local',
          isFree: true,
          langs: const ['vi+ja'],
          installed: installed,
        ),
      ))
        x.id,
    ];
    final id = 'pack_better_${nano.id}';
    expect(tips(light), contains(id));
    expect(tips({...light, nano.id}), isNot(contains(id)));
    // First the light one, so that something works.
    expect(tips({}), isNot(contains(id)));
    LocalPacks.ramMb = 4000;
    expect(tips(light), isNot(contains(id)));
    LocalPacks.ramMb = 16000;
    LocalPacks.onWindows = false;
    expect(tips(light), isNot(contains(id)));
  });
}

/// The test binding blocks HTTP; this lets the local server be reached.
class _Real extends HttpOverrides {}
