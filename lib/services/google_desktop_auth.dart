/// Google sign-in for the Windows app. Google Sign-In for Flutter only works
/// on phones, so the computer uses Google's "installed app" flow: open the
/// browser, Google sends the user back to a one-time local address
/// (http://127.0.0.1:port) with a code, and the app trades the code for a
/// refresh token, kept in the system's secure storage.
///
/// It needs a "Desktop app" OAuth client from Google Cloud. Its id and
/// secret come from the build (--dart-define) or from the client JSON file
/// the user picks in the app. Google says a desktop client's secret is not
/// treated as a secret; PKCE protects the code.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

/// A Google OAuth client of type "Desktop app".
class DesktopClient {
  const DesktopClient(this.id, this.secret);
  final String id;
  final String secret;

  bool get valid =>
      id.endsWith('.apps.googleusercontent.com') && secret.isNotEmpty;

  Map<String, String> toJson() => {'id': id, 'secret': secret};

  /// Reads the JSON file Google Cloud offers for download after creating a
  /// client ({"installed": {"client_id": ..., "client_secret": ...}}), or
  /// this app's own {"id", "secret"} form. Null if it is neither.
  static DesktopClient? parse(String text) {
    try {
      final j = jsonDecode(text);
      if (j is! Map) return null;
      final inner = j['installed'] ?? j['web'];
      final DesktopClient c;
      if (inner is Map) {
        c = DesktopClient(
          '${inner['client_id'] ?? ''}'.trim(),
          '${inner['client_secret'] ?? ''}'.trim(),
        );
      } else {
        c = DesktopClient(
          '${j['id'] ?? j['client_id'] ?? ''}'.trim(),
          '${j['secret'] ?? j['client_secret'] ?? ''}'.trim(),
        );
      }
      return c.valid ? c : null;
    } catch (_) {
      return null;
    }
  }
}

/// Client built into the app by CI, from the repository secrets
/// GOOGLE_DESKTOP_CLIENT_ID and GOOGLE_DESKTOP_CLIENT_SECRET.
const builtInDesktopClient = DesktopClient(
  String.fromEnvironment('MEETNOTE_GOOGLE_CLIENT_ID'),
  String.fromEnvironment('MEETNOTE_GOOGLE_CLIENT_SECRET'),
);

class DesktopAuthException implements Exception {
  DesktopAuthException(this.code, [this.detail = '']);

  /// canceled, not_setup, failed
  final String code;
  final String detail;

  @override
  String toString() => 'google_$code: $detail';
}

/// PKCE (RFC 7636): a random verifier and its S256 challenge.
String pkceVerifier([Random? rnd]) {
  final r = rnd ?? Random.secure();
  return base64UrlEncode(List<int>.generate(48, (_) => r.nextInt(256)))
      .replaceAll('=', '');
}

String pkceChallenge(String verifier) =>
    base64UrlEncode(sha256.convert(ascii.encode(verifier)).bytes)
        .replaceAll('=', '');

/// The Google consent page address for [client] and [scope].
Uri authUrl({
  required DesktopClient client,
  required String scope,
  required String redirect,
  required String challenge,
  required String state,
}) => Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
  'client_id': client.id,
  'redirect_uri': redirect,
  'response_type': 'code',
  'scope': scope,
  'code_challenge': challenge,
  'code_challenge_method': 'S256',
  'state': state,
  'access_type': 'offline',
  // Always ask, so Google returns a refresh token even on a reconnect.
  'prompt': 'consent select_account',
});

class DesktopGoogleAuth {
  DesktopGoogleAuth({
    http.Client? client,
    FlutterSecureStorage? storage,
    Future<bool> Function(Uri)? openBrowser,
    String refreshKey = 'googleDesktopRefresh',
    this.service = 'Google Drive',
  }) : _kRefresh = refreshKey,
       _http = client ?? http.Client(),
       _store = storage ?? const FlutterSecureStorage(),
       _open =
           openBrowser ??
           ((u) => launchUrl(u, mode: LaunchMode.externalApplication));

  static final DesktopGoogleAuth instance = DesktopGoogleAuth();

  /// Sign-in for reading Google Calendar, kept apart from Drive's so
  /// disconnecting one leaves the other.
  static final DesktopGoogleAuth calendar = DesktopGoogleAuth(
    refreshKey: 'googleCalendarRefresh',
    service: 'Google Calendar',
  );

  /// The Google service named on the page shown after signing in.
  final String service;

  final http.Client _http;
  final FlutterSecureStorage _store;
  final Future<bool> Function(Uri) _open;

  static const _kClient = 'googleDesktopClient';
  final String _kRefresh;
  static const _tokenUrl = 'https://oauth2.googleapis.com/token';

  String? _access;
  DateTime _expires = DateTime(0);

  /// The client to use: one the user picked wins over the built-in one.
  Future<DesktopClient?> client() async {
    final saved = DesktopClient.parse(await _store.read(key: _kClient) ?? '');
    if (saved != null) return saved;
    return builtInDesktopClient.valid ? builtInDesktopClient : null;
  }

  Future<bool> get hasClient async => (await client()) != null;

  /// Saves a client read from a Google Cloud JSON file. False if the file
  /// is not a desktop OAuth client.
  Future<bool> saveClient(String jsonText) async {
    final c = DesktopClient.parse(jsonText);
    if (c == null) return false;
    await _store.write(key: _kClient, value: jsonEncode(c.toJson()));
    return true;
  }

  /// Opens the browser for the user to choose an account and allow
  /// [scope]. Returns an access token. Times out after 5 minutes.
  Future<String> signIn(String scope) async {
    final c = await client();
    if (c == null) throw DesktopAuthException('not_setup');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirect = 'http://127.0.0.1:${server.port}';
    final verifier = pkceVerifier();
    final state = pkceVerifier().substring(0, 16);
    try {
      final url = authUrl(
        client: c,
        scope: scope,
        redirect: redirect,
        challenge: pkceChallenge(verifier),
        state: state,
      );
      if (!await _open(url)) {
        throw DesktopAuthException('failed', 'browser');
      }
      final code = await _waitForCode(server, state).timeout(
        const Duration(minutes: 5),
        onTimeout: () => throw DesktopAuthException('canceled', 'timeout'),
      );
      final j = await _token(c, {
        'grant_type': 'authorization_code',
        'code': code,
        'code_verifier': verifier,
        'redirect_uri': redirect,
      });
      final refresh = j['refresh_token'] as String?;
      if (refresh != null) await _store.write(key: _kRefresh, value: refresh);
      return _remember(j);
    } finally {
      await server.close(force: true);
    }
  }

  Future<String> _waitForCode(HttpServer server, String state) async {
    await for (final req in server) {
      final q = req.uri.queryParameters;
      // Browsers also ask for /favicon.ico.
      if (!q.containsKey('code') && !q.containsKey('error')) {
        req.response.statusCode = 404;
        await req.response.close();
        continue;
      }
      final ok = q['state'] == state && q['code'] != null;
      req.response
        ..statusCode = 200
        ..headers.contentType = ContentType.html;
      req.response.write(_page(ok));
      await req.response.close();
      if (q['error'] == 'access_denied') {
        throw DesktopAuthException('canceled');
      }
      if (!ok) throw DesktopAuthException('failed', q['error'] ?? 'state');
      return q['code']!;
    }
    throw DesktopAuthException('canceled');
  }

  String _page(bool ok) =>
      '<!DOCTYPE html><html><head><meta charset="utf-8"><title>MeetNote</title>'
      '</head><body style="font-family:sans-serif;text-align:center;'
      'padding-top:20vh"><h2>${ok ? 'MeetNote đã kết nối $service' : 'Không kết nối được $service'}</h2>'
      '<p>${ok ? 'Bạn có thể đóng tab này và quay lại MeetNote.' : 'Hãy quay lại MeetNote và thử lại.'}</p>'
      '</body></html>';

  Future<Map<String, dynamic>> _token(
    DesktopClient c,
    Map<String, String> body,
  ) async {
    final res = await _http.post(
      Uri.parse(_tokenUrl),
      body: {'client_id': c.id, 'client_secret': c.secret, ...body},
    );
    final j = (() {
      try {
        return jsonDecode(res.body) as Map<String, dynamic>;
      } catch (_) {
        return <String, dynamic>{};
      }
    })();
    if (res.statusCode >= 400) {
      // A revoked or expired refresh token: the user must sign in again.
      if (j['error'] == 'invalid_grant') {
        await _store.delete(key: _kRefresh);
        throw Exception('drive_signin_needed');
      }
      if (j['error'] == 'invalid_client' ||
          j['error'] == 'unauthorized_client') {
        throw DesktopAuthException('not_setup', res.body);
      }
      throw DesktopAuthException('failed', res.body);
    }
    return j;
  }

  String _remember(Map<String, dynamic> j) {
    final tok = j['access_token'] as String?;
    if (tok == null) throw DesktopAuthException('failed', 'no access token');
    _access = tok;
    final secs = (j['expires_in'] as num?)?.toInt() ?? 3600;
    _expires = DateTime.now().add(Duration(seconds: secs - 120));
    return tok;
  }

  /// A valid access token, refreshed when it has expired.
  Future<String> accessToken({bool force = false}) async {
    if (!force && _access != null && DateTime.now().isBefore(_expires)) {
      return _access!;
    }
    final c = await client();
    final refresh = await _store.read(key: _kRefresh);
    if (c == null || refresh == null) throw Exception('drive_signin_needed');
    return _remember(
      await _token(c, {
        'grant_type': 'refresh_token',
        'refresh_token': refresh,
      }),
    );
  }

  /// Revokes access and forgets the tokens. The picked client is kept.
  Future<void> signOut() async {
    final refresh = await _store.read(key: _kRefresh);
    _access = null;
    await _store.delete(key: _kRefresh);
    if (refresh != null) {
      try {
        await _http.post(
          Uri.parse('https://oauth2.googleapis.com/revoke'),
          body: {'token': refresh},
        );
      } catch (_) {}
    }
  }
}
