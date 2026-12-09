import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetnote/services/google_desktop_auth.dart';

const _id = '123-abc.apps.googleusercontent.com';

void main() {
  test('reads the client JSON file Google Cloud gives', () {
    final c = DesktopClient.parse(
      jsonEncode({
        'installed': {
          'client_id': _id,
          'client_secret': 'GOCSPX-x',
          'redirect_uris': ['http://localhost'],
        },
      }),
    );
    expect(c?.id, _id);
    expect(c?.secret, 'GOCSPX-x');
    expect(DesktopClient.parse('{"installed":{"client_id":"x"}}'), isNull);
    expect(DesktopClient.parse('not json'), isNull);
  });

  test('PKCE challenge matches RFC 7636 example', () {
    expect(
      pkceChallenge('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
      'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
    );
  });

  test('signs in through the local redirect and refreshes later', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final posts = <Map<String, String>>[];
    final mock = MockClient((req) async {
      posts.add(Uri.splitQueryString(req.body));
      final grant = posts.last['grant_type'];
      return http.Response(
        jsonEncode({
          'access_token': grant == 'authorization_code' ? 'a1' : 'a2',
          'expires_in': 3600,
          if (grant == 'authorization_code') 'refresh_token': 'r1',
        }),
        200,
      );
    });
    final auth = DesktopGoogleAuth(
      client: mock,
      openBrowser: (u) async {
        // Act as the browser after the user allows access.
        final q = u.queryParameters;
        expect(q['code_challenge_method'], 'S256');
        expect(q['access_type'], 'offline');
        final back = Uri.parse(q['redirect_uri']!)
            .replace(queryParameters: {'code': 'c1', 'state': q['state']});
        Future(() async {
          // A raw socket: flutter_test may replace HttpClient.
          final s = await Socket.connect(back.host, back.port);
          s.write('GET /?${back.query} HTTP/1.1\r\nHost: x\r\n\r\n');
          await s.flush();
          await s.drain<void>();
          s.destroy();
        });
        return true;
      },
    );
    expect(await auth.hasClient, isFalse);
    await expectLater(
      auth.signIn('scope'),
      throwsA(isA<DesktopAuthException>()),
    );
    expect(
      await auth.saveClient(
        jsonEncode({
          'installed': {'client_id': _id, 'client_secret': 's'},
        }),
      ),
      isTrue,
    );
    expect(await auth.signIn('scope'), 'a1');
    expect(posts.last['code'], 'c1');
    expect(posts.last['code_verifier'], isNotEmpty);
    expect(posts.last['client_id'], _id);
    expect(await auth.accessToken(), 'a1');
    expect(await auth.accessToken(force: true), 'a2');
    expect(posts.last['refresh_token'], 'r1');
  });

  test('a revoked refresh token asks to sign in again', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final auth = DesktopGoogleAuth(
      client: MockClient(
        (_) async => http.Response('{"error":"invalid_grant"}', 400),
      ),
    );
    await auth.saveClient(jsonEncode({'id': _id, 'secret': 's'}));
    await expectLater(
      auth.accessToken(),
      throwsA(predicate((e) => '$e'.contains('drive_signin_needed'))),
    );
  });
}
