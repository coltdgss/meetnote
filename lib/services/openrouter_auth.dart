/// Sign-in with OpenRouter (OAuth PKCE), so the user gets an analysis key
/// without creating and pasting one. OpenRouter is the one service that lets
/// any app do this without approval: the user logs in, allows MeetNote, and
/// OpenRouter hands the app a key of the user's own. Requests made with it
/// are paid from the user's OpenRouter credit and reach Claude, Gemini and
/// GPT alike. (ChatGPT, Claude and Gemini subscriptions cannot be used by
/// other apps this way; see the "analyse in the chat app" menu instead.)
///
/// The browser comes back to a one-time local address
/// (http://localhost:port/callback) with a code, as in
/// google_desktop_auth.dart. If that does not work (a phone that closed the
/// app in the background), [manualUrl] shows the code on OpenRouter's page
/// for the user to paste, and [exchange] trades it the same way.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'google_desktop_auth.dart' show pkceChallenge, pkceVerifier;
import 'http_util.dart';

class OpenRouterAuthException implements Exception {
  OpenRouterAuthException(this.code, [this.detail = '']);

  /// canceled, failed
  final String code;
  final String detail;

  @override
  String toString() => 'openrouter_$code: $detail';
}

/// The OpenRouter page where the user allows MeetNote. Without [callback]
/// OpenRouter shows the code on the page instead of sending it back.
/// [state] comes back with the code, so a stray request to the local
/// address is not taken for the answer.
Uri openRouterAuthUrl({
  required String challenge,
  String? callback,
  String? state,
}) => Uri.https('openrouter.ai', '/auth', {
  'callback_url': ?callback,
  'state': ?state,
  'code_challenge': challenge,
  'code_challenge_method': 'S256',
  'key_label': 'MeetNote',
});

/// One sign-in attempt: its PKCE verifier lives until the code is traded.
class OpenRouterSignIn {
  OpenRouterSignIn({
    http.Client? client,
    Future<bool> Function(Uri)? openBrowser,
  }) : _http = client,
       _open =
           openBrowser ??
           ((u) => launchUrl(u, mode: LaunchMode.externalApplication));

  final http.Client? _http;
  final Future<bool> Function(Uri) _open;
  final String _verifier = pkceVerifier();
  final String _state = pkceVerifier().substring(0, 16);
  HttpServer? _v4;
  HttpServer? _v6;
  Completer<String>? _code;

  /// Address of the page that shows the code to copy, for when the
  /// browser cannot come back to the app.
  Uri get manualUrl => openRouterAuthUrl(challenge: pkceChallenge(_verifier));

  /// Opens the browser and waits for OpenRouter to send the user back.
  /// Returns the new key. Times out after 10 minutes, the life of a code.
  Future<String> signIn() async {
    // "localhost" may reach the IPv4 or the IPv6 loopback: listen on both.
    _v4 = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = _v4!.port;
    try {
      _v6 = await HttpServer.bind(InternetAddress.loopbackIPv6, port);
    } catch (_) {}
    final code = _code = Completer<String>();
    for (final s in [?_v4, ?_v6]) {
      s.listen(_handle, onError: (_) {});
    }
    try {
      final url = openRouterAuthUrl(
        challenge: pkceChallenge(_verifier),
        callback: 'http://localhost:$port/callback',
        state: _state,
      );
      if (!await _open(url)) {
        throw OpenRouterAuthException('failed', 'browser');
      }
      final c = await code.future.timeout(
        const Duration(minutes: 10),
        onTimeout: () => throw OpenRouterAuthException('canceled', 'timeout'),
      );
      return await exchange(c);
    } finally {
      await close();
    }
  }

  /// Stops waiting for the browser (the user chose to paste the code, or
  /// left the dialog).
  Future<void> close() async {
    final c = _code;
    if (c != null && !c.isCompleted) {
      c.completeError(OpenRouterAuthException('canceled'));
    }
    await _v4?.close(force: true);
    await _v6?.close(force: true);
    _v4 = _v6 = null;
  }

  Future<void> _handle(HttpRequest req) async {
    final q = req.uri.queryParameters;
    // Browsers also ask for /favicon.ico.
    if (req.uri.path != '/callback') {
      req.response.statusCode = 404;
      await req.response.close();
      return;
    }
    final ok = q['state'] == _state && (q['code'] ?? '').isNotEmpty;
    req.response
      ..statusCode = 200
      ..headers.contentType = ContentType.html;
    req.response.write(_page(ok));
    await req.response.close();
    final c = _code;
    if (c == null || c.isCompleted) return;
    if (ok) {
      c.complete(q['code']!);
    } else {
      c.completeError(
        OpenRouterAuthException(
          q.containsKey('code') ? 'failed' : 'canceled',
          q['error'] ?? 'state',
        ),
      );
    }
  }

  String _page(bool ok) =>
      '<!DOCTYPE html><html><head><meta charset="utf-8"><title>MeetNote</title>'
      '</head><body style="font-family:sans-serif;text-align:center;'
      'padding-top:20vh"><h2>${ok ? 'MeetNote đã kết nối OpenRouter' : 'Không kết nối được OpenRouter'}</h2>'
      '<p>${ok ? 'Bạn có thể đóng tab này và quay lại MeetNote.' : 'Hãy quay lại MeetNote và thử lại.'}</p>'
      '</body></html>';

  /// Trades a code (sent back or pasted) for the user's key.
  Future<String> exchange(String code) async {
    final c = code.trim();
    if (c.isEmpty) throw OpenRouterAuthException('failed', 'empty code');
    final client = _http ?? httpClient;
    final r = await client
        .post(
          Uri.parse('https://openrouter.ai/api/v1/auth/keys'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({
            'code': c,
            'code_verifier': _verifier,
            'code_challenge_method': 'S256',
          }),
        )
        .timeout(const Duration(seconds: 30));
    final j = decodeJson('OpenRouter', r);
    final key = j['key'];
    if (key is! String || key.isEmpty) {
      throw OpenRouterAuthException('failed', 'no key');
    }
    return key;
  }
}
