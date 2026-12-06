import '../settings.dart';
import 'gemini.dart';
import 'http_util.dart';
import 'prompts.dart';
import 'usage.dart';

/// Produces the structured meeting analysis from a transcript.
abstract class Analyzer {
  /// One request that must return a JSON object matching [schema].
  /// [hint] describes the same shape in words, for providers that do not
  /// enforce the schema. [task], when given, follows [user] as a separate
  /// block, so requests that share the transcript share a cacheable prefix.
  Future<Map<String, dynamic>> requestJson({
    required String system,
    required String user,
    required Map<String, dynamic> schema,
    required String hint,
    String mode = 'deep',
    String? task,
  });

  /// The whole report in one request, or only one [part] of it
  /// (see [reportParts]).
  Future<Map<String, dynamic>> analyze({
    required String system,
    required String transcript,
    String mode = 'deep',
    ReportPart? part,
  }) => retryTransient(
    () => requestJson(
      system: system,
      user: transcript,
      schema: part?.schema ?? analysisSchema,
      hint: part?.hint ?? schemaHint(),
      mode: mode,
      task: part?.task,
    ),
    attempts: 3,
    delay: const Duration(seconds: 10),
    retryIf: isBusyOrOffline,
  );

  /// Finds names and terms in a transcript, and likely mishearings of them.
  Future<Map<String, dynamic>> extractTerms(String transcript) =>
      retryTransient(
        () => requestJson(
          system: termsSystemPrompt,
          user: transcript,
          schema: termsSchema,
          hint: termsSchemaHint,
          mode: 'quick',
        ),
        attempts: 2,
        delay: const Duration(seconds: 10),
        retryIf: isBusyOrOffline,
      );

  /// The analyzer for the provider in use. [fast] picks the faster model
  /// for lighter jobs (see [Settings.fastModelFor]).
  static Analyzer fromSettings(Settings s, {bool fast = false}) {
    final key = s.key(s.llmKey);
    if (key == null) throw ApiException('Settings', 'missing_llm_key');
    final p = s.effectiveLlm;
    final model = fast ? s.fastModelFor(p) : s.modelFor(p);
    return switch (p) {
      'gemini' => GeminiAnalyzer(key, model),
      'openai' => OpenAiAnalyzer(key, model),
      _ => ClaudeAnalyzer(key, model),
    };
  }
}

/// Claude Messages API (raw HTTP: there is no official Dart SDK) with
/// structured outputs, so the reply always matches [analysisSchema].
class ClaudeAnalyzer extends Analyzer {
  ClaudeAnalyzer(this.apiKey, this.model);
  final String apiKey;
  final String model;
  static const provider = 'Claude';

  /// Models that accept the server-side refusal fallback.
  static const _fallbackModels = {
    'claude-opus-5-5',
    'claude-opus-5',
    'claude-sonnet-5-5',
    'claude-fable-5-2',
    'claude-fable-5-1',
  };

  @override
  Future<Map<String, dynamic>> requestJson({
    required String system,
    required String user,
    required Map<String, dynamic> schema,
    required String hint,
    String mode = 'deep',
    String? task,
  }) async {
    final budget = modeBudget(mode);
    final useFallback = _fallbackModels.contains(model);
    final res = await postJson(
      provider,
      Uri.parse('https://api.anthropic.com/v1/messages'),
      {
        'x-api-key': apiKey,
        'anthropic-version': '2026-10-21',
        if (useFallback) 'anthropic-beta': 'server-side-fallback-2026-07-01',
      },
      {
        'model': model,
        'max_tokens': budget.maxTokens,
        'system': system,
        'output_config': {
          'effort': budget.effort,
          'format': {'type': 'json_schema', 'schema': schema},
        },
        if (useFallback) 'fallbacks': 'default',
        'messages': [
          {
            'role': 'user',
            'content': [
              // Cached, so the other parts of the same report and a later
              // re-analysis read the transcript at a tenth of the price.
              {
                'type': 'text',
                'text': user,
                'cache_control': {'type': 'ephemeral'},
              },
              if (task != null) {'type': 'text', 'text': task},
            ],
          },
        ],
      },
    );
    await _recordUsage(
      'claude',
      model,
      res['usage'],
      'input_tokens',
      'output_tokens',
    );
    final stop = res['stop_reason'];
    if (stop == 'refusal') {
      throw ApiException(
        provider,
        'The model declined to process this transcript',
      );
    }
    if (stop == 'max_tokens') {
      throw ApiException(provider, 'The answer was cut off (max_tokens)');
    }
    final text = ((res['content'] as List?) ?? [])
        .where((b) => (b as Map)['type'] == 'text')
        .map((b) => (b as Map)['text'] as String)
        .join();
    return extractJsonObject(provider, text);
  }
}

class GeminiAnalyzer extends Analyzer {
  GeminiAnalyzer(this.apiKey, this.model);
  final String apiKey;
  final String model;

  @override
  Future<Map<String, dynamic>> requestJson({
    required String system,
    required String user,
    required Map<String, dynamic> schema,
    required String hint,
    String mode = 'deep',
    String? task,
  }) => GeminiClient(apiKey).generateJson(
    model: model,
    system: '$system\n\n$hint',
    parts: [
      {'text': user},
      if (task != null) {'text': task},
    ],
  );
}

class OpenAiAnalyzer extends Analyzer {
  OpenAiAnalyzer(this.apiKey, this.model);
  final String apiKey;
  final String model;
  static const provider = 'OpenAI';

  @override
  Future<Map<String, dynamic>> requestJson({
    required String system,
    required String user,
    required Map<String, dynamic> schema,
    required String hint,
    String mode = 'deep',
    String? task,
  }) async {
    final res = await postJson(
      provider,
      Uri.parse('https://api.openai.com/v1/chat/completions'),
      {'authorization': 'Bearer $apiKey'},
      {
        'model': model,
        'response_format': {'type': 'json_object'},
        'messages': [
          {'role': 'system', 'content': '$system\n\n$hint'},
          {'role': 'user', 'content': task == null ? user : '$user\n\n$task'},
        ],
      },
    );
    await _recordUsage(
      'openai',
      model,
      res['usage'],
      'prompt_tokens',
      'completion_tokens',
    );
    final choice = ((res['choices'] as List?) ?? []).firstOrNull as Map?;
    final text = choice?['message']?['content'] as String? ?? '';
    if (choice?['finish_reason'] == 'length') {
      throw ApiException(provider, 'The answer was cut off (length)');
    }
    return extractJsonObject(provider, text);
  }
}

Future<void> _recordUsage(
  String provider,
  String model,
  Object? usage,
  String inKey,
  String outKey,
) {
  final u = usage is Map ? usage : const {};
  int n(Object? v) => (v as num?)?.toInt() ?? 0;
  return Usage.instance.record(
    provider,
    model: model,
    // Cached and cache-write tokens are billed too; counting them at the
    // full input price keeps the estimate on the safe side.
    inTok:
        n(u[inKey]) +
        n(u['cache_read_input_tokens']) +
        n(u['cache_creation_input_tokens']),
    outTok: n(u[outKey]),
  );
}

/// For providers without schema enforcement here, describe the shape in words.
String schemaHint() => '''
Reply with one JSON object only, with exactly these keys:
{"title":"","summary":"",
 "key_points":[{"text":"","seg":0,"quote":""}],
 "decisions":[{"text":"","seg":0,"quote":""}],
 "action_items":[{"task":"","owner":"","due":"","seg":0,"quote":""}],
 "logic":{"score":0,"overall":"",
   "arguments":[{"seg":0,"speaker":"","claim":"","quote":"","evidence":"","verdict":"strong|weak|unsupported","comment":""}],
   "contradictions":[{"seg":0,"quote":"","description":""}],
   "fallacies":[{"seg":0,"speaker":"","type":"","quote":"","explanation":""}],
   "gaps":[""],"open_questions":[""]},
 "recommendations":[""],
 "timeline":[{"start_seg":0,"end_seg":0,"topic":"","summary":""}]}''';
