import '../settings.dart';
import 'http_util.dart';

/// Checks an API key with a free, read-only request to its provider (a list
/// of models or of past transcripts), so a wrong key shows up in Settings
/// and not after a whole meeting has been recorded. Throws [ApiException]
/// (HTTP 401/403 for a rejected key) or a network error.
Future<void> checkApiKey(ApiKey k, String key) async {
  final v = key.trim();
  switch (k) {
    case ApiKey.gemini:
      await getJson(
        'Gemini',
        Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models?pageSize=1',
        ),
        {'x-goog-api-key': v},
      );
    case ApiKey.assemblyai:
      await getJson(
        'AssemblyAI',
        Uri.parse('https://api.assemblyai.com/v2/transcript?limit=1'),
        {'authorization': v},
      );
    case ApiKey.anthropic:
      await getJson(
        'Claude',
        Uri.parse('https://api.anthropic.com/v1/models?limit=1'),
        {'x-api-key': v, 'anthropic-version': '2023-06-01'},
      );
    case ApiKey.openai:
      await getJson('OpenAI', Uri.parse('https://api.openai.com/v1/models'), {
        'authorization': 'Bearer $v',
      });
    case ApiKey.openrouter:
      // Details of the key itself (credit left, limit): free and read-only.
      await getJson(
        'OpenRouter',
        Uri.parse('https://openrouter.ai/api/v1/key'),
        {'authorization': 'Bearer $v'},
      );
    case ApiKey.soniox:
      await getJson('Soniox', Uri.parse('https://api.soniox.com/v1/models'), {
        'authorization': 'Bearer $v',
      });
  }
}
