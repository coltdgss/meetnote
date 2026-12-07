import 'dart:io';

import 'http_util.dart';
import 'usage.dart';

/// Minimal Gemini API client: file upload and generateContent.
class GeminiClient {
  GeminiClient(this.apiKey);
  final String apiKey;

  static const _base = 'https://generativelanguage.googleapis.com';
  static const provider = 'Gemini';

  Map<String, String> get _auth => {'x-goog-api-key': apiKey};

  /// Uploads an audio file with the resumable Files API and waits until it is ACTIVE.
  /// Returns {uri, mimeType}.
  Future<({String uri, String mimeType})> uploadFile(File file) async {
    final mime = mimeForPath(file.path);
    final size = await file.length();
    final uploadUrl = await retryTransient(() async {
      final start = await httpClient
          .post(
            Uri.parse('$_base/upload/v1beta/files'),
            headers: {
              ..._auth,
              'X-Goog-Upload-Protocol': 'resumable',
              'X-Goog-Upload-Command': 'start',
              'X-Goog-Upload-Header-Content-Length': '$size',
              'X-Goog-Upload-Header-Content-Type': mime,
              'content-type': 'application/json',
            },
            body: '{"file":{"display_name":"meeting-audio"}}',
          )
          .timeout(const Duration(minutes: 1));
      final url = start.headers['x-goog-upload-url'];
      if (start.statusCode >= 300 || url == null) {
        decodeJson(provider, start); // throws with the API's message
        throw ApiException(
          provider,
          'Upload could not start',
          start.statusCode,
        );
      }
      return url;
    }, attempts: 3);
    final info = await _sendChunks(uploadUrl, file, size);
    var state = info['state'];
    final name = info['name'] as String;
    for (var i = 0; state == 'PROCESSING' && i < 120; i++) {
      await Future.delayed(const Duration(seconds: 3));
      final f = await retryTransient(
        () => getJson(provider, Uri.parse('$_base/v1beta/$name'), _auth),
      );
      state = f['state'];
    }
    if (state != 'ACTIVE') {
      throw ApiException(provider, 'Uploaded file is not ready (state $state)');
    }
    return (
      uri: info['uri'] as String,
      mimeType: (info['mimeType'] as String?) ?? mime,
    );
  }

  /// Size of one upload piece: a multiple of 256 KiB, as Google asks.
  static const uploadChunk = 8 * 1024 * 1024;

  /// A smaller piece size for tests.
  static int? debugChunkBytes;

  /// Sends [file] in pieces. A piece that fails (dropped connection,
  /// timeout, server error) is sent again from where Google says the upload
  /// stopped, so one network hiccup does not restart a 300 MB upload.
  Future<Map<String, dynamic>> _sendChunks(
    String uploadUrl,
    File file,
    int size,
  ) async {
    final wait = debugChunkBytes == null
        ? const Duration(seconds: 3)
        : Duration.zero;
    var offset = 0;
    var failures = 0;
    while (true) {
      final chunk = debugChunkBytes ?? uploadChunk;
      final end = offset + chunk < size ? offset + chunk : size;
      final last = end == size;
      try {
        final r = await postFile(
          Uri.parse(uploadUrl),
          {
            'X-Goog-Upload-Offset': '$offset',
            'X-Goog-Upload-Command': last ? 'upload, finalize' : 'upload',
          },
          file,
          start: offset,
          end: end,
        );
        if (last) {
          return decodeJson(provider, r)['file'] as Map<String, dynamic>;
        }
        // A piece in the middle is answered with an empty body.
        if (r.statusCode >= 300) decodeJson(provider, r);
        offset = end;
        failures = 0;
      } catch (e) {
        if (!isTransient(e) || ++failures > 5) rethrow;
        await Future.delayed(wait * failures);
        offset = await _receivedBytes(uploadUrl) ?? offset;
      }
    }
  }

  /// How many bytes of an interrupted upload Google already has.
  Future<int?> _receivedBytes(String uploadUrl) async {
    try {
      final r = await httpClient
          .post(
            Uri.parse(uploadUrl),
            headers: {'X-Goog-Upload-Command': 'query'},
          )
          .timeout(const Duration(seconds: 30));
      return int.tryParse(r.headers['x-goog-upload-size-received'] ?? '');
    } catch (_) {
      return null;
    }
  }

  /// Calls generateContent asking for JSON, and returns the parsed object.
  Future<Map<String, dynamic>> generateJson({
    required String model,
    required List<Map<String, dynamic>> parts,
    String? system,
    int maxOutputTokens = 65536,
  }) async {
    final Map<String, dynamic> res;
    try {
      res = await postJsonStreamed(
        provider,
        Uri.parse('$_base/v1beta/models/$model:streamGenerateContent?alt=sse'),
        _auth,
        {
          if (system != null)
            'systemInstruction': {
              'parts': [
                {'text': system},
              ],
            },
          'contents': [
            {'role': 'user', 'parts': parts},
          ],
          'generationConfig': {
            'responseMimeType': 'application/json',
            'maxOutputTokens': maxOutputTokens,
          },
        },
        assemble: assembleGeminiStream,
      );
    } on ApiException catch (e) {
      if (isDailyQuota(e)) await Usage.instance.markFreeQuotaUsed();
      rethrow;
    }
    final u = res['usageMetadata'];
    if (u is Map) {
      int n(Object? v) => (v as num?)?.toInt() ?? 0;
      await Usage.instance.record(
        'gemini',
        model: model,
        inTok: n(u['promptTokenCount']),
        // Thinking tokens are billed as output.
        outTok: n(u['candidatesTokenCount']) + n(u['thoughtsTokenCount']),
      );
    } else {
      await Usage.instance.record('gemini', model: model);
    }
    final candidates = (res['candidates'] as List?) ?? [];
    if (candidates.isEmpty) {
      final block = res['promptFeedback']?['blockReason'];
      throw ApiException(
        provider,
        'No answer${block != null ? ' ($block)' : ''}',
      );
    }
    final c = candidates.first as Map<String, dynamic>;
    final text = ((c['content']?['parts'] as List?) ?? [])
        .map((p) => (p as Map)['text'] ?? '')
        .join();
    if (c['finishReason'] == 'MAX_TOKENS') {
      throw ApiException(
        provider,
        'The answer was cut off because the meeting is too long for one request',
      );
    }
    return extractJsonObject(provider, text);
  }
}

/// The generateContent answer rebuilt from its streamed pieces.
Map<String, dynamic> assembleGeminiStream(List<Map<String, dynamic>> events) {
  final text = StringBuffer();
  Object? finish;
  Object? usage;
  Object? feedback;
  var any = false;
  for (final e in events) {
    if (e['error'] is Map) {
      final err = e['error'] as Map;
      throw ApiException(
        GeminiClient.provider,
        '${err['message']}',
        (err['code'] as num?)?.toInt() ?? 500,
      );
    }
    if (e['usageMetadata'] is Map) usage = e['usageMetadata'];
    if (e['promptFeedback'] is Map) feedback = e['promptFeedback'];
    final c = ((e['candidates'] as List?) ?? const []).firstOrNull;
    if (c is! Map) continue;
    any = true;
    for (final p in (c['content']?['parts'] as List?) ?? const []) {
      // Thought summaries are not part of the answer.
      if (p is Map && p['thought'] != true) text.write(p['text'] ?? '');
    }
    if (c['finishReason'] != null) finish = c['finishReason'];
  }
  if (any && finish == null) {
    throw ApiException(
      GeminiClient.provider,
      'The answer stopped before it was finished',
      503,
    );
  }
  return {
    'candidates': [
      if (any)
        {
          'content': {
            'parts': [
              {'text': text.toString()},
            ],
          },
          'finishReason': finish,
        },
    ],
    'usageMetadata': ?usage,
    'promptFeedback': ?feedback,
  };
}
