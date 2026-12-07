import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetnote/screens/widgets.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/key_check.dart';
import 'package:meetnote/settings.dart';

void main() {
  tearDown(() => httpClient = http.Client());

  test(
    'each provider is checked with its own header and a free request',
    () async {
      final seen = <String, Map<String, String>>{};
      httpClient = MockClient((r) async {
        seen[r.url.host] = r.headers;
        expect(r.method, 'GET');
        return http.Response('{}', 200);
      });
      for (final k in ApiKey.values) {
        await checkApiKey(k, '  secret-${k.name}\n');
      }
      expect(
        seen['generativelanguage.googleapis.com']!['x-goog-api-key'],
        'secret-gemini',
      );
      expect(seen['api.assemblyai.com']!['authorization'], 'secret-assemblyai');
      expect(seen['api.anthropic.com']!['x-api-key'], 'secret-anthropic');
      expect(seen['api.openai.com']!['authorization'], 'Bearer secret-openai');
      expect(seen['api.soniox.com']!['authorization'], 'Bearer secret-soniox');
    },
  );

  test('a rejected key is reported as a bad key', () async {
    // Gemini answers a wrong key with HTTP 400, not 401/403.
    httpClient = MockClient(
      (_) async => http.Response(
        '{"error":{"message":"API key not valid. Please pass a valid API key."}}',
        400,
      ),
    );
    Object? err;
    try {
      await checkApiKey(ApiKey.gemini, 'wrong');
    } catch (e) {
      err = e;
    }
    expect(err, isA<ApiException>());
    expect(errorKind('$err'), 'bad_key');
    expect(errorKind('Claude (HTTP 401): invalid x-api-key'), 'bad_key');
  });
}
