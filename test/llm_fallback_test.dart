import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/llm.dart';
import 'package:meetnote/services/usage.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _json = {'content-type': 'application/json; charset=utf-8'};

http.Response _claudeNoCredit() => http.Response(
  jsonEncode({
    'type': 'error',
    'error': {
      'type': 'invalid_request_error',
      'message': 'Your credit balance is too low to access the Anthropic API.',
    },
  }),
  400,
  headers: _json,
);

http.Response _gemini(Object answer) => http.Response(
  jsonEncode({
    'candidates': [
      {
        'content': {
          'parts': [
            {'text': jsonEncode(answer)},
          ],
        },
        'finishReason': 'STOP',
      },
    ],
  }),
  200,
  headers: _json,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> loadWith(
    Map<String, Object> prefs, [
    Map<String, String> keys = const {},
  ]) async {
    SharedPreferences.setMockInitialValues(prefs);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => call.method == 'read'
              ? keys[(call.arguments as Map)['key']]
              : null,
        );
    Usage.instance.reset();
    await Settings.instance.load();
  }

  setUp(() => FallbackAnalyzer.failedAt.clear());

  FallbackAnalyzer chain() => FallbackAnalyzer([
    ('claude', ClaudeAnalyzer('k1', 'claude-opus-5-5')),
    ('gemini', GeminiAnalyzer('k2', 'gemini-3.8-flash')),
  ]);

  test('Claude out of credit: Gemini writes the report instead', () async {
    await loadWith({});
    final hosts = <String>[];
    httpClient = MockClient((req) async {
      hosts.add(req.url.host);
      return req.url.host == 'api.anthropic.com'
          ? _claudeNoCredit()
          : _gemini({'title': 'Họp'});
    });
    final ai = chain();
    final r = await ai.analyze(system: 's', transcript: 'tr');
    expect(r['title'], 'Họp');
    expect(ai.used, 'gemini');
    expect(ai.failed.keys, ['claude']);
    expect(hosts, ['api.anthropic.com', 'generativelanguage.googleapis.com']);

    // The next meeting starts with the AI that worked.
    hosts.clear();
    final next = chain();
    expect(next.chain.map((e) => e.$1), ['gemini', 'claude']);
    await next.analyze(system: 's', transcript: 'tr');
    expect(hosts, ['generativelanguage.googleapis.com']);
    expect(next.failed, isEmpty);
  });

  test('no network: stops at once instead of trying every AI', () async {
    await loadWith({});
    var calls = 0;
    httpClient = MockClient((req) async {
      calls++;
      throw const SocketException('Failed host lookup');
    });
    await expectLater(
      chain().requestJson(system: 's', user: 'u', schema: {}, hint: ''),
      throwsA(isA<SocketException>()),
    );
    expect(calls, 1);
  });

  test('every AI fails: the error names each of them', () async {
    await loadWith({});
    httpClient = MockClient(
      (req) async => req.url.host == 'api.anthropic.com'
          ? _claudeNoCredit()
          : http.Response(
              jsonEncode({
                'error': {'message': 'API key not valid.'},
              }),
              400,
              headers: _json,
            ),
    );
    final ai = chain();
    await expectLater(
      ai.requestJson(system: 's', user: 'u', schema: {}, hint: ''),
      throwsA(
        isA<AllProvidersFailed>().having(
          (e) => '$e',
          'text',
          allOf(contains('Claude'), contains('Gemini'), contains('credit')),
        ),
      ),
    );
    expect(FallbackAnalyzer.failedAt.keys, containsAll(['claude', 'gemini']));
  });

  test(
    'order: chosen AI first, then Gemini, OpenAI, Claude with keys',
    () async {
      await loadWith(
        {'plan': 'paid', 'llmProvider': 'openai'},
        {'key_anthropic': 'a', 'key_gemini': 'g'},
      );
      final s = Settings.instance;
      // OpenAI has no key: Gemini goes first, not Claude.
      expect(s.llmChain, ['gemini', 'claude']);
      expect(s.effectiveLlm, 'gemini');
      await s.set('llmProvider', 'claude');
      expect(s.llmChain, ['claude', 'gemini']);
      await s.setBool('llmAutoSwitch', false);
      expect(s.llmChain, ['claude']);
      await s.setBool('llmAutoSwitch', true);
      await s.set('plan', 'free');
      expect(s.llmChain, ['gemini']);
    },
  );

  test(
    'live transcription: the cheapest service with a key stands in',
    () async {
      await loadWith(
        {'plan': 'paid', 'liveStt': 'gemini', 'liveLocalDefault': true},
        {'key_soniox': 's', 'key_assemblyai': 'a'},
      );
      final s = Settings.instance;
      // Keys from earlier tests stay in the shared settings.
      await s.setKey(ApiKey.gemini, '');
      await s.setKey(ApiKey.anthropic, '');
      // Gemini was chosen but has no key: Soniox is the cheapest with one.
      expect(s.effectiveLive, 'soniox');
      await s.set('liveStt', 'assemblyai');
      expect(s.effectiveLive, 'assemblyai');
      await s.set('liveStt', 'off');
      expect(s.effectiveLive, isNull);
      await s.set('liveStt', 'gemini');
      await s.set('plan', 'free');
      expect(s.effectiveLive, isNull);
    },
  );

  test(
    'on device is the live default; old Gemini default moves once',
    () async {
      await loadWith({'plan': 'paid'}, {});
      expect(Settings.instance.liveStt, 'local');
      expect(Settings.instance.effectiveLive, 'local');
      await loadWith({'plan': 'paid', 'liveStt': 'gemini'}, {});
      expect(Settings.instance.liveStt, 'local');
      // Chosen again after the move: kept.
      await loadWith({
        'plan': 'paid',
        'liveStt': 'gemini',
        'liveLocalDefault': true,
      }, {});
      expect(Settings.instance.liveStt, 'gemini');
      await loadWith({'plan': 'paid', 'liveStt': 'soniox'}, {});
      expect(Settings.instance.liveStt, 'soniox');
    },
  );

  test('a cheaper Gemini model Google does not know falls back', () async {
    final models = <String>[];
    httpClient = MockClient((req) async {
      final m = RegExp(r'models/([^:]+):').firstMatch(req.url.path)!.group(1)!;
      models.add(m);
      if (m == 'gone-lite') {
        return http.Response('{"error":{"message":"not found"}}', 404);
      }
      return http.Response(
        jsonEncode({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': '{"ok":true}'},
                ],
              },
              'finishReason': 'STOP',
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final r = await GeminiAnalyzer(
      'k',
      'gone-lite',
      fallbackModel: 'gemini-3.8-flash',
    ).requestJson(system: 's', user: 'u', schema: const {}, hint: '');
    expect(r['ok'], true);
    expect(models, ['gone-lite', 'gemini-3.8-flash']);
  });
}
