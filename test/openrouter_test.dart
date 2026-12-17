import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetnote/services/google_desktop_auth.dart' show pkceChallenge;
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/llm.dart';
import 'package:meetnote/services/openrouter_auth.dart';
import 'package:meetnote/services/usage.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => httpClient = http.Client());

  test('the sign-in page asks for an S256 challenge and names MeetNote', () {
    final u = openRouterAuthUrl(
      challenge: 'abc',
      callback: 'http://localhost:1234/callback',
      state: 'st',
    );
    expect(u.host, 'openrouter.ai');
    expect(u.path, '/auth');
    expect(u.queryParameters['callback_url'], 'http://localhost:1234/callback');
    expect(u.queryParameters['code_challenge_method'], 'S256');
    expect(u.queryParameters['state'], 'st');
    expect(u.queryParameters['key_label'], 'MeetNote');
    // Without a callback OpenRouter shows the code to paste.
    expect(
      openRouterAuthUrl(challenge: 'abc').queryParameters,
      isNot(contains('callback_url')),
    );
  });

  test('the browser comes back with a code, traded for the key', () async {
    Map<String, dynamic>? sent;
    final sign = OpenRouterSignIn(
      client: MockClient((r) async {
        expect(r.url.toString(), 'https://openrouter.ai/api/v1/auth/keys');
        sent = jsonDecode(r.body) as Map<String, dynamic>;
        return http.Response('{"key":"sk-or-v1-user"}', 200);
      }),
      openBrowser: (u) async {
        final q = u.queryParameters;
        final cb = Uri.parse(q['callback_url']!);
        // The user allows MeetNote; OpenRouter sends the browser back.
        final back = Uri(
          path: '/callback',
          queryParameters: {'code': 'the-code', 'state': q['state']},
        );
        Future(() => _browserGet(cb.port, back.toString()));
        return true;
      },
    );
    final key = await sign.signIn();
    expect(key, 'sk-or-v1-user');
    expect(sent!['code'], 'the-code');
    expect(sent!['code_challenge_method'], 'S256');
    // The verifier sent matches the challenge on the sign-in page.
    expect(
      pkceChallenge(sent!['code_verifier'] as String),
      sign.manualUrl.queryParameters['code_challenge'],
    );
  });

  test('a callback with the wrong state is not taken for the answer', () async {
    final sign = OpenRouterSignIn(
      client: MockClient((_) async => http.Response('{"key":"x"}', 200)),
      openBrowser: (u) async {
        final cb = Uri.parse(u.queryParameters['callback_url']!);
        Future(() => _browserGet(cb.port, '/callback?code=c&state=forged'));
        return true;
      },
    );
    await expectLater(sign.signIn(), throwsA(isA<OpenRouterAuthException>()));
  });

  test('a pasted code that OpenRouter rejects is an error', () async {
    final sign = OpenRouterSignIn(
      client: MockClient(
        (_) async => http.Response(
          '{"error":{"message":"Invalid code or code_verifier"}}',
          403,
        ),
      ),
    );
    await expectLater(
      sign.exchange(' code '),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 403)),
    );
  });

  test('OpenRouter analysis: same API as OpenAI, its own address', () async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    Usage.instance.reset();
    await Settings.instance.load();
    late http.Request seen;
    httpClient = MockClient((r) async {
      seen = r;
      final chunks = [
        {
          'choices': [
            {
              'delta': {'content': '{"title":"Họp"}'},
              'finish_reason': 'stop',
            },
          ],
          'usage': {'prompt_tokens': 1000, 'completion_tokens': 100},
        },
      ];
      return http.Response(
        ': OPENROUTER PROCESSING\n\n'
        '${chunks.map((c) => 'data: ${jsonEncode(c)}\n\n').join()}'
        'data: [DONE]\n\n',
        200,
        headers: {'content-type': 'text/event-stream; charset=utf-8'},
      );
    });
    final a = Analyzer.forProvider(
      'openrouter',
      'sk-or',
      'anthropic/claude-sonnet-5.5',
    );
    final r = await a.requestJson(
      system: 's',
      user: 'u',
      schema: const {},
      hint: '',
    );
    expect(r['title'], 'Họp');
    expect(seen.url.host, 'openrouter.ai');
    expect(seen.headers['authorization'], 'Bearer sk-or');
    expect(seen.headers['x-title'], 'MeetNote');
    expect(jsonDecode(seen.body)['model'], 'anthropic/claude-sonnet-5.5');
  });

  test('OpenRouter prices follow the model maker', () {
    expect(
      tokenPrice('openrouter', 'anthropic/claude-sonnet-5.5'),
      tokenPrice('claude', 'claude-sonnet-5.5'),
    );
    expect(
      tokenPrice('openrouter', 'google/gemini-3.8-flash'),
      tokenPrice('gemini', 'gemini-3.8-flash'),
    );
    expect(providerLabel('openrouter'), 'OpenRouter');
    expect(Settings.keyFor('openrouter'), ApiKey.openrouter);
  });

  test('a signed-in OpenRouter key joins the analysis chain', () async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final s = Settings.instance;
    await s.load();
    await s.setKey(ApiKey.openrouter, 'sk-or');
    expect(s.plan, 'paid');
    expect(s.llmChain, contains('openrouter'));
    await s.set('llmProvider', 'openrouter');
    expect(s.effectiveLlm, 'openrouter');
    expect(s.modelFor('openrouter'), Settings.defaultOpenrouterModel);
    await s.setKey(ApiKey.openrouter, '');
  });
}

/// Acts as the browser coming back. A raw socket: flutter_test may replace
/// HttpClient.
Future<void> _browserGet(int port, String pathAndQuery) async {
  final s = await Socket.connect(InternetAddress.loopbackIPv4, port);
  s.write('GET $pathAndQuery HTTP/1.1\r\nHost: localhost\r\n\r\n');
  await s.flush();
  await s.drain<void>();
  s.destroy();
}
