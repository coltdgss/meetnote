import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  ApiException(this.provider, this.message, [this.status]);
  final String provider;
  final String message;
  final int? status;

  @override
  String toString() =>
      '$provider${status != null ? ' (HTTP $status)' : ''}: $message';
}

/// Shared client (replaceable in tests). Long timeouts because transcription
/// and analysis can be slow.
http.Client httpClient = http.Client();

const _timeout = Duration(minutes: 10);

Map<String, dynamic> decodeJson(String provider, http.Response r) {
  if (r.statusCode < 200 || r.statusCode >= 300) {
    throw ApiException(provider, _errorText(r.body), r.statusCode);
  }
  try {
    return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  } catch (_) {
    throw ApiException(provider, 'Invalid JSON response', r.statusCode);
  }
}

String _errorText(String body) {
  try {
    final j = jsonDecode(body);
    if (j is Map) {
      final e = j['error'];
      if (e is Map && e['message'] != null) return '${e['message']}';
      if (e is String) return e;
      if (j['message'] != null) return '${j['message']}';
    }
  } catch (_) {}
  return body.length > 300 ? '${body.substring(0, 300)}…' : body;
}

Future<Map<String, dynamic>> postJson(
  String provider,
  Uri url,
  Map<String, String> headers,
  Object body,
) async {
  final r = await httpClient
      .post(
        url,
        headers: {'content-type': 'application/json', ...headers},
        body: jsonEncode(body),
      )
      .timeout(_timeout);
  return decodeJson(provider, r);
}

Future<Map<String, dynamic>> getJson(
  String provider,
  Uri url,
  Map<String, String> headers,
) async {
  final r = await httpClient.get(url, headers: headers).timeout(_timeout);
  return decodeJson(provider, r);
}

/// Streams a file as the request body so long recordings are not held in memory.
Future<http.Response> postFile(
  Uri url,
  Map<String, String> headers,
  File file,
) async {
  final req = http.StreamedRequest('POST', url)
    ..headers.addAll(headers)
    ..contentLength = await file.length();
  file.openRead().listen(
    req.sink.add,
    onDone: req.sink.close,
    onError: req.sink.addError,
  );
  final streamed = await httpClient.send(req).timeout(_timeout);
  return http.Response.fromStream(streamed);
}

/// Pulls the first JSON object out of a model reply, tolerating ``` fences.
Map<String, dynamic> extractJsonObject(String provider, String text) {
  var t = text.trim();
  final fence = RegExp(r'```(?:json)?\s*([\s\S]*?)```').firstMatch(t);
  if (fence != null) t = fence.group(1)!.trim();
  final start = t.indexOf('{');
  final end = t.lastIndexOf('}');
  if (start < 0 || end <= start) {
    throw ApiException(provider, 'The model did not return JSON');
  }
  try {
    return jsonDecode(t.substring(start, end + 1)) as Map<String, dynamic>;
  } catch (_) {
    throw ApiException(
      provider,
      'The model returned JSON that could not be read (output may be cut off)',
    );
  }
}

String mimeForPath(String path) {
  final ext = path.split('.').last.toLowerCase();
  return switch (ext) {
    'mp3' => 'audio/mpeg',
    'wav' => 'audio/wav',
    'ogg' || 'opus' => 'audio/ogg',
    'flac' => 'audio/flac',
    'aac' => 'audio/aac',
    'webm' => 'audio/webm',
    _ => 'audio/mp4', // m4a and mp4
  };
}
