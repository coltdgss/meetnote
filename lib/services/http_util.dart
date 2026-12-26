import 'dart:async';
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
    var text = _errorText(r.body);
    // Google names the quota in the error details, not in the message.
    if (r.statusCode == 429 && r.body.contains('PerDay')) {
      text = '$text $dailyQuotaTag';
    }
    throw ApiException(provider, text, r.statusCode);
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

/// Streams a file (or bytes [start]..[end] of it) as the request body so
/// long recordings are not held in memory. The wait grows with the size,
/// so a big file on a slow mobile connection is not cut off at 10 minutes.
Future<http.Response> postFile(
  Uri url,
  Map<String, String> headers,
  File file, {
  int? start,
  int? end,
}) async {
  final from = start ?? 0;
  final to = end ?? await file.length();
  final req = http.StreamedRequest('POST', url)
    ..headers.addAll(headers)
    ..contentLength = to - from;
  file
      .openRead(from, to)
      .listen(req.sink.add, onDone: req.sink.close, onError: req.sink.addError);
  final wait = uploadTimeout(to - from);
  final streamed = await httpClient.send(req).timeout(wait);
  return http.Response.fromStream(streamed).timeout(wait);
}

/// How long sending [bytes] may take: ten minutes, plus one second for
/// every 100 kB (a slow 0.8 Mbit/s upload).
Duration uploadTimeout(int bytes) =>
    _timeout + Duration(seconds: bytes ~/ 100000);

/// Marks an error for a quota that only resets the next day.
const dailyQuotaTag = '[daily_quota]';

/// A used-up daily quota: retrying today only fails again.
bool isDailyQuota(Object e) =>
    e is ApiException && e.message.contains(dailyQuotaTag);

/// Whether [e] is a passing problem worth retrying: no network for a
/// moment, a timeout, rate limiting or a server error.
bool isTransient(Object e) =>
    e is SocketException ||
    e is TimeoutException ||
    e is http.ClientException ||
    e is HandshakeException ||
    (e is ApiException &&
        e.status != null &&
        (e.status == 429 || e.status! >= 500) &&
        !isDailyQuota(e));

/// Overloaded or rate-limited model APIs (HTTP 429, 5xx, e.g. 529) and a
/// dropped connection; not a 10-minute timeout, which would only repeat.
bool isBusyOrOffline(Object e) =>
    e is SocketException ||
    e is HandshakeException ||
    (e is http.ClientException && e is! TimeoutException) ||
    (e is ApiException &&
        e.status != null &&
        (e.status == 429 || e.status! >= 500) &&
        !isDailyQuota(e));

/// Runs an idempotent request again after a short wait when it fails for a
/// passing reason, so one dropped connection during a long wait does not
/// lose a transcription.
Future<T> retryTransient<T>(
  Future<T> Function() request, {
  int attempts = 5,
  Duration delay = const Duration(seconds: 5),
  bool Function(Object) retryIf = isTransient,
}) async {
  for (var i = 1; ; i++) {
    try {
      return await request();
    } catch (e) {
      if (i >= attempts || !retryIf(e)) rethrow;
      await Future.delayed(delay * i);
    }
  }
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

/// Longest wait for the first piece of a streamed answer (a model may think
/// for a while before it writes anything).
const streamFirstByte = Duration(minutes: 10);

/// Longest pause between two pieces of a streamed answer.
const streamIdle = Duration(minutes: 3);

/// Posts [body] asking for a streamed (server-sent events) answer and
/// returns the same object the provider would send without streaming,
/// built by [assemble] from the events.
///
/// A long answer arrives piece by piece, so the connection is never idle
/// for minutes: mobile networks drop idle connections, and a report for a
/// long meeting can take longer than any single wait. There is no limit on
/// the total time, only on silence. A server that answers with plain JSON
/// is read as before.
Future<Map<String, dynamic>> postJsonStreamed(
  String provider,
  Uri url,
  Map<String, String> headers,
  Object body, {
  required Map<String, dynamic> Function(List<Map<String, dynamic>> events)
  assemble,

  /// Called once when the first piece of the answer is here.
  void Function()? onStart,
}) async {
  final req = http.Request('POST', url)
    ..headers.addAll({'content-type': 'application/json', ...headers})
    ..body = jsonEncode(body);
  final res = await httpClient.send(req).timeout(streamFirstByte);
  final type = res.headers['content-type'] ?? '';
  if (res.statusCode < 200 ||
      res.statusCode >= 300 ||
      !type.contains('text/event-stream')) {
    final r = await http.Response.fromStream(res).timeout(streamIdle);
    return decodeJson(provider, r);
  }
  final events = <Map<String, dynamic>>[];
  final data = StringBuffer();
  void dispatch() {
    final d = data.toString().trim();
    data.clear();
    if (d.isEmpty || d == '[DONE]') return;
    try {
      final j = jsonDecode(d);
      if (j is Map<String, dynamic>) {
        if (events.isEmpty) onStart?.call();
        events.add(j);
      }
    } catch (_) {
      throw ApiException(provider, 'Invalid streamed response');
    }
  }

  await for (final line
      in res.stream
          .timeout(streamIdle)
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
    if (line.isEmpty) {
      dispatch();
    } else if (line.startsWith('data:')) {
      if (data.isNotEmpty) data.write('\n');
      data.write(line.substring(5).trimLeft());
    }
  }
  dispatch();
  return assemble(events);
}
