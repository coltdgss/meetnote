/// Online transcription in the commercial edition. No real key and no real
/// service: a socket on this machine stands in for Soniox. Run with:
/// flutter test --dart-define=MEETNOTE_PLAY=true test/play
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:in_app_purchase/in_app_purchase.dart' show PurchaseDetails;
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/edition.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/legal.dart';
import 'package:meetnote/services/record_habits.dart' show RecordSetup;
import 'package:meetnote/screens/consent_check.dart';
import 'package:meetnote/screens/plan_notice.dart';
import 'package:meetnote/screens/plans_screen.dart';
import 'package:meetnote/screens/usage_ring.dart';
import 'package:meetnote/services/account.dart';
import 'package:meetnote/services/ai_translator.dart';
import 'package:meetnote/services/billing.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/live_stt.dart';
import 'package:meetnote/services/managed_listen.dart';
import 'package:meetnote/services/translator.dart';
import 'package:meetnote/services/wav_writer.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> me(String plan, {bool on = true, int left = 600}) => {
  'plan': plan,
  'minutes_used': 0,
  'minutes_limit': plan == 'free' ? 0 : 600,
  'pro_minutes': 600,
  'plus_minutes': 600,
  'trial_minutes': 120,
  'subscription': plan == 'free'
      ? null
      : {
          'product': 'x',
          'state': 'active',
          'trial': false,
          'expires_at': DateTime.now()
              .add(const Duration(days: 20))
              .millisecondsSinceEpoch,
        },
  'listen': {
    'offered': on,
    'on': on && plan != 'free',
    'left': plan == 'free' ? 0 : left,
    'over_minutes': 60,
    'again_times': 1,
  },
  'flags': {'ai': true, 'sales': true},
};

/// Our server: the plan, and a key for each connection.
class _Server {
  Map<String, dynamic> plan = me('free');
  int status = 200;
  String error = '';

  /// Wants to see that it is the real app before it gives a key.
  bool wantsProof = false;

  /// Whether the plan has online translation.
  bool translate = true;
  Map<String, dynamic> tick = {'left': 500, 'over': 0};
  String host = 'stt-rt.soniox.com';
  final asked = <(String, Map<String, dynamic>)>[];

  Future<http.Response> call(http.Request r) async {
    http.Response json(Object? b, [int s = 200]) => http.Response(
      jsonEncode(b),
      s,
      headers: {'content-type': 'application/json'},
    );
    switch (r.url.path) {
      case '/v1/register':
        return json({'token': 'install-1'});
      case '/v1/me':
        return json(plan);
      case '/v1/check':
        asked.add((r.url.path, jsonDecode(r.body) as Map<String, dynamic>));
        wantsProof = false;
        return json({'ok': true});
      case '/v1/listen' || '/v1/listen/tick':
        asked.add((r.url.path, jsonDecode(r.body) as Map<String, dynamic>));
        if (wantsProof) return json({'error': 'check_app'}, 403);
        if (status != 200) {
          return json({
            'error': {'message': error},
          }, status);
        }
        return r.url.path == '/v1/listen'
            ? json({
                'id': 'l1',
                'key': 'temporary',
                'host': host,
                'max_seconds': 3600,
                'translate': translate,
              })
            : json(tick);
    }
    return json({});
  }

  List<Map<String, dynamic>> of(String path) => [
    for (final (p, b) in asked)
      if (p == path) b,
  ];
}

/// Soniox: answers the end of the sound with one line of words.
class _Speech {
  final hellos = <Map<String, dynamic>>[];
  int bytes = 0;
  late final HttpServer _http;

  Future<void> start() async {
    _http = await HttpServer.bind('127.0.0.1', 0);
    _http.listen((r) async {
      final ws = await WebSocketTransformer.upgrade(r);
      ws.listen((m) {
        if (m is List<int> && m.isNotEmpty) {
          bytes += m.length;
        } else if (m is String && m.contains('api_key')) {
          hellos.add(jsonDecode(m) as Map<String, dynamic>);
        } else if (m is List<int> || m == '') {
          ws.add(
            jsonEncode({
              'tokens': [
                {
                  'text': 'Xin chào',
                  'start_ms': 600,
                  'end_ms': 900,
                  'is_final': true,
                  'speaker': '1',
                  'language': 'vi',
                },
              ],
            }),
          );
          ws.add(jsonEncode({'tokens': <Object>[], 'finished': true}));
          unawaited(ws.close());
        }
      }, onError: (_) {});
    });
  }

  Future<void> stop() => _http.close(force: true);
}

/// Real sockets, which flutter_test takes away.
class _Net extends HttpOverrides {
  @override
  String findProxyFromEnvironment(Uri url, Map<String, String>? env) =>
      'DIRECT';
}

/// The app's connection, except that the socket goes to [_speech].
class _Line extends ManagedSonioxLive {
  _Line({super.part})
    : super(
        meeting: 'm1',
        position: () => 12,
        language: 'vi+ja',
        terms: const ['hợp đồng'],
      );
  static final asked = <Uri>[];
  @override
  Uri get url {
    asked.add(super.url);
    return Uri.parse('ws://127.0.0.1:${_speech._http.port}');
  }
}

class _Device extends LiveConnection {
  final _over = Completer<void>();
  int frames = 0;
  @override
  bool get canStall => false;
  @override
  Future<void> open() async {}
  @override
  void send(Uint8List pcm) => frames++;
  @override
  Future<void> end() async => close();
  @override
  void close() {
    if (!_over.isCompleted) _over.complete();
  }

  @override
  Future<void> get done => _over.future;
}

class _Store implements PlanStore {
  @override
  Stream<List<PurchaseDetails>> get purchases => const Stream.empty();
  @override
  Future<List<PlanOffer>> offers({
    bool launch = false,
    bool trial = true,
    Map<String, int> terms = const {},
  }) async => [
    for (final tier in [PlanTier.plus, PlanTier.premium])
      PlanOffer(
        tier: tier,
        period: PlanPeriod.monthly,
        price: r'$9.99',
        micros: 9990000,
        currency: 'USD',
        trialDays: 7,
        introCount: 0,
        laterPrice: null,
      ),
  ];
  @override
  Future<List<PackOffer>> packs(Map<String, int> sizes) async => [];
  @override
  Future<void> restore() async {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

late _Server _server;
late _Speech _speech;
Map<String, String> secrets = {};

Future<void> start(Map<String, dynamic> plan, [Map<String, Object>? p]) async {
  SharedPreferences.setMockInitialValues({
    'uiLang': 'en',
    'onlineListen': true,
    'liveStt': 'local',
    ...?p,
  });
  secrets = {};
  _server = _Server()..plan = plan;
  httpClient = MockClient((r) => _server.call(r));
  Account.instance.reset();
  await Settings.instance.load();
  await Account.instance.load();
  await Account.instance.refresh();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (!isPlayEdition) {
    test('the commercial edition', () {}, skip: 'needs MEETNOTE_PLAY=true');
    return;
  }

  setUpAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (c) async {
            final a = (c.arguments as Map?) ?? {};
            switch (c.method) {
              case 'read':
                return secrets[a['key']];
              case 'write':
                secrets['${a['key']}'] = '${a['value']}';
              case 'readAll':
                return secrets;
            }
            return null;
          },
        );
  });
  setUp(() async {
    _speech = _Speech();
    await _speech.start();
    HttpOverrides.global = _Net();
  });
  tearDown(() => _speech.stop());

  group('who hears online', () {
    test(
      'Plus and Premium, Free on the device; only Premium translates',
      () async {
        final s = Settings.instance;
        for (final (plan, live) in [
          ('free', 'local'),
          ('plus', 'soniox'),
          ('pro', 'soniox'),
        ]) {
          await start(me(plan));
          applyTranslateEngine();
          expect(s.liveChoice, live, reason: plan);
          expect(s.effectiveLive, live, reason: plan);
          expect(s.cloudLive, live == 'local' ? isNull : 'soniox');
          expect(s.translatesWhileHearing, plan == 'pro', reason: plan);
          expect(TranslateEngine.instance.streams, plan == 'pro');
          // What is imported stays on the device.
          expect(s.effectiveStt, 'local');
          expect(s.hasKey(ApiKey.soniox), isFalse);
        }
      },
    );

    test('no minutes, switched off or not running: on the device', () async {
      final s = Settings.instance;
      await start(me('pro', left: 0));
      expect(s.liveChoice, 'local');
      await start(me('pro', on: false));
      expect(s.liveChoice, 'local');
      await start(me('pro'), {'onlineListen': false});
      expect(s.liveChoice, 'local');
      await start(me('pro'), {'liveStt': 'off'});
      expect(s.liveChoice, 'off');
      expect(s.effectiveLive, isNull);
    });

    test('a plan that comes or goes changes the translator', () async {
      await start(me('free'));
      applyTranslateEngine();
      Account.instance.addListener(applyTranslateEngine);
      addTearDown(() => Account.instance.removeListener(applyTranslateEngine));
      _server.plan = me('pro');
      await Account.instance.refresh();
      expect(TranslateEngine.instance.streams, isTrue);
      _server.plan = me('plus');
      await Account.instance.refresh();
      expect(TranslateEngine.instance.streams, isFalse);
      _server.plan = me('free');
      await Account.instance.refresh();
      expect(TranslateEngine.instance.streams, isFalse);
    });
  });

  test('the sound goes to Soniox with the key of one connection', () async {
    await start(me('plus'));
    final c = _Line()..translate = ('vi', 'ja');
    final lines = <String>[];
    c.onFinal = (l) => lines.addAll(l.map((x) => x.text));
    await c.open();
    c.send(Uint8List(3200));
    await c.end();
    await pumpEventQueue();
    expect(
      _Line.asked.last,
      Uri.parse('wss://stt-rt.soniox.com/transcribe-websocket'),
    );
    expect(_speech.hellos.single['api_key'], 'temporary');
    expect(_speech.hellos.single['translation'], isNotNull);
    expect(_speech.bytes, 3200);
    expect(lines, ['Xin chào']);
    expect(_server.of('/v1/listen').single, {
      'meeting': 'm1',
      'seconds': 12,
      'translate': true,
    });
    // Told once that it is over, whoever closes it.
    c.close();
    await pumpEventQueue();
    expect(_server.of('/v1/listen/tick').single['done'], isTrue);
  });

  test('with Plus Soniox hears and is not asked to translate', () async {
    await start(me('plus'));
    _server.translate = false;
    final c = _Line()..translate = ('vi', 'ja');
    await c.open();
    await c.end();
    expect(c.translates, isFalse);
    expect(_speech.hellos.single['translation'], isNull);
  });

  test('a server that names another address gets no sound', () async {
    await start(me('plus'));
    for (final h in [
      'evil.example',
      'stt-rt.soniox.com.evil.example',
      'soniox.com',
    ]) {
      _server.host = h;
      await expectLater(_Line().open(), throwsFormatException);
    }
    expect(_speech.hellos, isEmpty);
  });

  test(
    'another device of the plan is online: this one goes on by itself',
    () async {
      await start(me('plus'));
      _server
        ..status = 409
        ..error = 'other_device';
      await expectLater(
        _Line().open(),
        throwsA(
          isA<LiveRefused>().having(
            (e) => e.why,
            'why',
            contains('other_device'),
          ),
        ),
      );
      expect(_speech.hellos, isEmpty);
    },
  );

  test(
    'shows that it is the real app when the server asks, and goes on',
    () async {
      await start(me('plus'));
      _server.wantsProof = true;
      final line = _Line();
      await line.open();
      line.close();
      expect(_server.of('/v1/check').single['nonce'], hasLength(32));
      expect(_server.of('/v1/listen'), hasLength(2));
    },
  );

  test('shows it ahead of time, once a day at most', () async {
    await start(me('plus'));
    _server.plan = {...me('plus'), 'app_check': true};
    await Account.instance.refresh();
    await pumpEventQueue();
    await Account.instance.refresh();
    await pumpEventQueue();
    expect(_server.of('/v1/check'), hasLength(1));
  });

  test('no minutes left: the device hears the rest, without a gap', () async {
    await start(me('plus'));
    _server
      ..status = 402
      ..error = 'quota_reached';
    final devices = <_Device>[];
    final live = LiveTranscriber(
      'soniox',
      _Line.new,
      standIn: () {
        devices.add(_Device());
        return devices.last;
      },
    );
    addTearDown(live.dispose);
    for (var i = 0; i < 30; i++) {
      live.add(
        Uint8List.view(
          Int16List.fromList([
            for (var k = 0; k < 1600; k++) k % 80 < 40 ? 6000 : -6000,
          ]).buffer,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(live.refused, contains('quota_reached'));
    expect(live.onDevice, isTrue);
    expect(devices, hasLength(1));
    // What was said while the server was asked is heard too.
    expect(devices.single.frames, 30);
    expect(_server.of('/v1/listen'), hasLength(1), reason: 'asked once');
  });

  group('hearing a part again', () {
    late Directory dir;
    late String path;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('listen');
      path = '${dir.path}/a.wav';
      final w = WavWriter(path);
      await w.open();
      w.add(Uint8List(liveSampleRate * 2 * 4));
      await w.close();
    });
    tearDown(() => dir.delete(recursive: true));

    test('sends that part only, and tells that it worked', () async {
      await start(me('pro'));
      final got = await hearPart(_Line(part: (1.5, 2.5)), path, 1, 3, pace: 20);
      await pumpEventQueue();
      expect(_speech.bytes, liveSampleRate * 2 * 2);
      expect(got.single.text, 'Xin chào');
      expect(got.single.start, closeTo(1.6, .01));
      expect(_server.of('/v1/listen').single['again'], {
        'from': 1.5,
        'to': 2.5,
      });
      final end = _server.of('/v1/listen/tick').single;
      expect((end['done'], end['ok']), (true, true));
    });

    test('a second time is refused', () async {
      await start(me('pro'));
      _server
        ..status = 409
        ..error = 'heard_again_before';
      await expectLater(
        hearPart(_Line(part: (1, 2)), path, 1, 2, pace: 20),
        throwsA(
          isA<LiveRefused>().having(
            (e) => e.why,
            'why',
            contains('heard_again_before'),
          ),
        ),
      );
      expect(_speech.hellos, isEmpty);
    });
  });

  test('people are told where the sound goes', () async {
    expect(
      playOnlineAnnouncements.keys,
      unorderedEquals(playAnnouncements.keys),
    );
    await start(me('pro'));
    expect(cloudServices(Settings.instance), hasLength(2));
    await start(me('free'));
    expect(cloudServices(Settings.instance), ['Meet Note AI']);
    final privacy = File(LegalDoc.privacy.asset('en')).readAsStringSync();
    final terms = File(LegalDoc.terms.asset('en')).readAsStringSync();
    expect(privacy, contains('Soniox, Inc.'));
    expect(terms, contains('Soniox'));
    // Said by the edition before this one.
    for (final no in ['we never receive audio', 'It does not send audio']) {
      expect(privacy, isNot(contains(no)));
    }
    for (final l in languageCodes) {
      await Settings.instance.set('uiLang', l);
      for (final k in ['legal_4_b', 'legal_ok_4', 'legal_intro_first']) {
        expect(t(k), contains('Soniox'), reason: '$l $k');
      }
    }
  });

  testWidgets('the question before recording fits large text', (tester) async {
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => start(me('pro')));
    for (final l in languageCodes) {
      await tester.runAsync(() => Settings.instance.set('uiLang', l));
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          locale: localeOf(l),
          supportedLocales: [for (final c in languageCodes) localeOf(c)],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(c)
                .copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: Builder(
            builder: (c) => TextButton(
              onPressed: () => confirmRecordingConsent(
                c,
                RecordSetup(
                  meetingLang: 'vi',
                  meetingType: 'auto',
                  outputLang: 'vi',
                  source: 'mic',
                ),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('consent_online'), skipOffstage: false),
        findsOneWidget,
        reason: l,
      );
      expect(tester.takeException(), isNull, reason: l);
    }
  });

  testWidgets('the plans say it, also to who has none yet', (tester) async {
    for (final offered in [true, false]) {
      await tester.runAsync(() => start(me('free', on: offered)));
      Billing.makeStore = _Store.new;
      Billing.instance.reset();
      await tester.runAsync(Billing.instance.start);
      await tester.pumpWidget(
        MaterialApp(key: UniqueKey(), home: const PlansScreen()),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(t('plan_f_online'), skipOffstage: false),
        offered ? findsWidgets : findsNothing,
      );
    }
  });

  test('used up in the meeting: how long it still goes on', () async {
    await start(me('plus', left: 1));
    _server.tick = {'left': 0, 'over': 4};
    final told = <int>[];
    final c = _Line()..onOver = told.add;
    await c.open();
    c.tellForTest();
    await pumpEventQueue();
    expect(told, [56]);
    _server.tick = {'left': 12, 'over': 0};
    c.tellForTest();
    await pumpEventQueue();
    expect(told, hasLength(1));
    c.close();
  });

  testWidgets('the ring shows how much is used, and what is owed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    Future<void> have(Map<String, dynamic> plan) async {
      _server.plan = plan;
      await tester.runAsync(Account.instance.refresh);
      await tester.pumpAndSettle();
    }

    await tester.runAsync(() => start(me('free')));
    await tester.pumpWidget(
      MaterialApp(
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c)
              .copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: Scaffold(appBar: AppBar(actions: const [UsageRing()])),
      ),
    );
    final ring = find.byKey(const ValueKey('usage_ring'));
    expect(ring, findsNothing, reason: 'Free has no allowance');

    await have({
      ...me('plus'),
      'minutes_limit': 540,
      'minutes_used': 270,
      'debt_minutes': 60,
      'owed_minutes': 0,
      'resets_at': DateTime(2027, 2).millisecondsSinceEpoch,
    });
    expect(find.byTooltip('Usage limit: 50% used'), findsOneWidget);
    await tester.tap(ring);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('usage_sheet')), findsOneWidget);
    expect(find.text('270 of 540 AI minutes left'), findsOneWidget);
    expect(find.textContaining('60 minutes taken off'), findsOneWidget);
    expect(find.textContaining('accuracy may be lower'), findsOneWidget);

    // It follows while it is open: used up, and 25 minutes past the end.
    await have({
      ...me('plus', left: 0),
      'minutes_used': 600,
      'owed_minutes': 25,
    });
    expect(find.text('100% used'), findsOneWidget);
    expect(find.textContaining('25 minutes past the limit'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('no whole ring while something is left', () {
    PlanState s(int used, {int extra = 0}) => PlanState.fromJson({
      ...me('plus'),
      'minutes_used': used,
      'extra_minutes': extra,
    });
    expect(usedText(s(0)), '0% used');
    expect(usedText(s(1)), '1% used');
    expect(usedText(s(599)), '99% used');
    expect(usedText(s(600)), '100% used');
    // Extra minutes bought on top count.
    expect(usedText(s(600, extra: 200)), '75% used');
  });

  testWidgets('a plan that changed is said once, with what it brings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final nav = GlobalKey<NavigatorState>();
    await tester.runAsync(
      () => start(me('free'), {'legalAccepted': legalVersion}),
    );
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c)
              .copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: const Scaffold(),
      ),
    );
    final notice = find.byKey(const ValueKey('plan_notice'));
    Future<void> turns(Map<String, dynamic> plan) async {
      _server.plan = plan;
      await tester.runAsync(Account.instance.refresh);
      await tester.pumpAndSettle();
    }

    Future<void> ok() async {
      await tester.tap(find.byKey(const ValueKey('plan_notice_ok')));
      await tester.pumpAndSettle();
      // What was said is written down, outside the test's own clock.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();
    }

    PlanNotice.instance.attach(nav);
    await tester.pumpAndSettle();
    expect(notice, findsNothing, reason: 'nothing changed yet');

    await turns(me('plus'));
    expect(notice, findsOneWidget);
    expect(find.text('You are now on Plus'), findsOneWidget);
    expect(find.text(t('plan_f_online')), findsOneWidget);
    await ok();
    await turns(me('plus'));
    expect(notice, findsNothing, reason: 'said once');

    await turns(me('pro'));
    expect(find.text('You are now on Premium'), findsOneWidget);
    // Ends while it is still open: that is said next.
    await turns(me('free'));
    await ok();
    expect(find.text('You are now on Free'), findsOneWidget);
    expect(find.text(t('plan_now_free')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await ok();
    expect(notice, findsNothing);
  });
}
