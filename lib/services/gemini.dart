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
    final start = await httpClient.post(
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
    );
    final uploadUrl = start.headers['x-goog-upload-url'];
    if (start.statusCode >= 300 || uploadUrl == null) {
      decodeJson(provider, start); // throws with the API's message
      throw ApiException(provider, 'Upload could not start', start.statusCode);
    }
    final r = await postFile(Uri.parse(uploadUrl), {
      'X-Goog-Upload-Offset': '0',
      'X-Goog-Upload-Command': 'upload, finalize',
    }, file);
    final info = decodeJson(provider, r)['file'] as Map<String, dynamic>;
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

  /// Calls generateContent asking for JSON, and returns the parsed object.
  Future<Map<String, dynamic>> generateJson({
    required String model,
    required List<Map<String, dynamic>> parts,
    String? system,
    int maxOutputTokens = 65536,
  }) async {
    final Map<String, dynamic> res;
    try {
      res = await postJson(
        provider,
        Uri.parse('$_base/v1beta/models/$model:generateContent'),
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
