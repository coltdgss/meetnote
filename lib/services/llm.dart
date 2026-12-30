import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

import '../edition.dart';
import '../models.dart';
import '../settings.dart';
import 'account.dart';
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
    int? maxTokens,
  });

  /// The whole report in one request, or only one [part] of it
  /// (see [reportParts]). A long transcript gets a larger answer budget,
  /// and an answer that is still cut off is asked for once more, shorter
  /// and with twice the budget, instead of failing the meeting.
  Future<Map<String, dynamic>> analyze({
    required String system,
    required String transcript,
    String mode = 'deep',
    ReportPart? part,
    String? context,
  }) async {
    final budget = answerBudget(mode, transcript.length);
    Future<Map<String, dynamic>> ask(int tokens, String? task) =>
        retryTransient(
          () => requestJson(
            system: system,
            user: transcript,
            schema: part?.schema ?? analysisSchema,
            hint: part?.hint ?? schemaHint(),
            mode: mode,
            task: task,
            maxTokens: tokens,
          ),
          attempts: 3,
          delay: const Duration(seconds: 10),
          retryIf: isBusyOrOffline,
        );
    // The part's own task, then what an earlier pass found (the big picture).
    final task = [?part?.task, ?context].join('\n\n');
    final base = task.isEmpty ? null : task;
    final brief = [?base, briefAnswerNote].join('\n\n');
    try {
      return await ask(budget, base);
    } on ApiException catch (e) {
      if (!isCutOff(e)) rethrow;
      // Cut off: first the same answer with room to finish it, so a long
      // meeting keeps its detail; only then a shorter one.
      final more = (budget * 2).clamp(budget, maxAnswerTokens);
      if (more > budget) {
        try {
          return await ask(more, base);
        } on ApiException catch (e2) {
          if (!isCutOff(e2)) rethrow;
        }
      }
      return markShortened(await ask(more, brief));
    } on TimeoutException {
      // The answer took too long to write: ask once for a shorter one,
      // which takes less time, instead of the same long answer again.
      return markShortened(await ask(budget, brief));
    }
  }

  /// Finds names and terms in a transcript, and likely mishearings of them.
  Future<Map<String, dynamic>> extractTerms(String transcript) =>
      retryTransient(
        () => requestJson(
          system: termsSystemPrompt(Settings.instance.effectiveUiLang),
          user: transcript,
          schema: termsSchema,
          hint: termsSchemaHint,
          mode: 'quick',
        ),
        attempts: 2,
        delay: const Duration(seconds: 10),
        retryIf: isBusyOrOffline,
      );

  /// Terms, mishearings, names, notes and topics for one stretch of a
  /// meeting that is still being recorded (see [chunkSchema]).
  Future<Map<String, dynamic>> chunkNotes(String system, String transcript) =>
      retryTransient(
        () => requestJson(
          system: system,
          user: transcript,
          schema: chunkSchema,
          hint: chunkSchemaHint,
          mode: 'quick',
        ),
        attempts: 2,
        delay: const Duration(seconds: 10),
        retryIf: isBusyOrOffline,
      );

  /// The analyzer for the providers in use: the chosen one first, then
  /// every other provider that has a key, so a provider that fails (no
  /// credit, wrong key, quota, overloaded) does not stop the meeting.
  /// [fast] picks the faster model for lighter jobs
  /// (see [Settings.fastModelFor]).
  ///
  /// The commercial edition has one provider, our own server, which picks
  /// the model; [meeting] tells it which meeting the minutes belong to, and
  /// [ofReport] that other parts of its report read the same transcript.
  /// [part] names what is written and [redo] that it is written again, for
  /// counting costs; [onStart] is called when the answer begins to arrive.
  static FallbackAnalyzer fromSettings(
    Settings s, {
    bool fast = false,
    bool ofReport = false,
    Meeting? meeting,
    String? part,
    bool redo = false,
    void Function()? onStart,
  }) {
    if (isPlayEdition) {
      return FallbackAnalyzer([
        (
          managedProvider,
          ManagedAnalyzer(
            fast: fast,
            ofReport: ofReport,
            meeting: meeting,
            part: part,
            redo: redo,
            onStart: onStart,
          ),
        ),
      ]);
    }
    final chain = <(String, Analyzer)>[
      for (final p in s.llmChain)
        (
          p,
          forProvider(
            p,
            s.key(Settings.keyFor(p))!,
            fast ? s.fastModelFor(p) : s.modelFor(p),
            fallbackModel: s.modelFor(p),
            ofReport: ofReport,
          ),
        ),
    ];
    if (chain.isEmpty) throw ApiException('Settings', 'missing_llm_key');
    return FallbackAnalyzer(chain);
  }

  static Analyzer forProvider(
    String p,
    String key,
    String model, {
    String? fallbackModel,
    bool ofReport = false,
  }) => switch (p) {
    'gemini' => GeminiAnalyzer(key, model, fallbackModel: fallbackModel),
    'openai' => OpenAiAnalyzer(key, model),
    'openrouter' => OpenAiAnalyzer.openRouter(key, model),
    _ => ClaudeAnalyzer(key, model, ofReport: ofReport),
  };
}

/// Tries each analysis provider in turn until one answers. A provider that
/// just failed for a lasting reason (credit, key, daily quota) is tried last
/// for a while, so the next meeting starts with one that works.
class FallbackAnalyzer extends Analyzer {
  FallbackAnalyzer(List<(String, Analyzer)> chain)
    : chain = _healthyFirst(chain);

  /// (provider id, analyzer), in the order they are tried.
  final List<(String, Analyzer)> chain;

  /// The provider that gave the last answer.
  String? used;

  /// Providers that failed before [used] answered, with their errors.
  final failed = <String, Object>{};

  /// When each provider last failed for a lasting reason.
  static final failedAt = <String, DateTime>{};

  /// How long a failed provider waits at the end of the line.
  static const penalty = Duration(minutes: 30);

  static List<(String, Analyzer)> _healthyFirst(List<(String, Analyzer)> c) {
    bool bad((String, Analyzer) e) {
      final at = failedAt[e.$1];
      return at != null && DateTime.now().difference(at) < penalty;
    }

    return [...c.where((e) => !bad(e)), ...c.where(bad)];
  }

  Future<T> _run<T>(Future<T> Function(Analyzer a) call) async {
    failed.clear();
    for (final (i, (p, a)) in chain.indexed) {
      try {
        final r = await call(a);
        used = p;
        failedAt.remove(p);
        return r;
      } catch (e) {
        // No network: every provider would fail the same way, and the
        // meeting is retried by itself once the phone is back online.
        if (isOffline(e)) rethrow;
        failed[p] = e;
        if (isLasting(e)) failedAt[p] = DateTime.now();
        if (i == chain.length - 1) {
          if (failed.length == 1) rethrow;
          throw AllProvidersFailed(Map.of(failed));
        }
      }
    }
    throw ApiException('Settings', 'missing_llm_key');
  }

  @override
  Future<Map<String, dynamic>> requestJson({
    required String system,
    required String user,
    required Map<String, dynamic> schema,
    required String hint,
    String mode = 'deep',
    String? task,
    int? maxTokens,
  }) => _run(
    (a) => a.requestJson(
      system: system,
      user: user,
      schema: schema,
      hint: hint,
      mode: mode,
      task: task,
      maxTokens: maxTokens,
    ),
  );

  @override
  Future<Map<String, dynamic>> analyze({
    required String system,
    required String transcript,
    String mode = 'deep',
    ReportPart? part,
    String? context,
  }) => _run(
    (a) => a.analyze(
      system: system,
      transcript: transcript,
      mode: mode,
      part: part,
      context: context,
    ),
  );

  @override
  Future<Map<String, dynamic>> extractTerms(String transcript) =>
      _run((a) => a.extractTerms(transcript));

  @override
  Future<Map<String, dynamic>> chunkNotes(String system, String transcript) =>
      _run((a) => a.chunkNotes(system, transcript));
}

/// Every analysis provider with a key failed; [errors] in the order tried.
class AllProvidersFailed implements Exception {
  AllProvidersFailed(this.errors);
  final Map<String, Object> errors;

  @override
  String toString() => errors.values.join('\n');
}

/// No connection at all (not a slow or busy server).
bool isOffline(Object e) =>
    e is SocketException ||
    e is HandshakeException ||
    (e is http.ClientException && e is! TimeoutException);

/// A failure that will repeat for a while: wrong key, no credit or a used-up
/// daily quota.
bool isLasting(Object e) {
  if (e is! ApiException) return false;
  if (isDailyQuota(e)) return true;
  final s = e.status;
  if (s == 401 || s == 402 || s == 403) return true;
  final m = e.message.toLowerCase();
  return m.contains('credit') ||
      m.contains('balance') ||
      m.contains('billing') ||
      m.contains('insufficient_quota') ||
      m.contains('exceeded your current quota') ||
      m.contains('api key not valid') ||
      m.contains('api_key_invalid');
}

/// Claude Messages API (raw HTTP: there is no official Dart SDK) with
/// structured outputs, so the reply always matches its schema.
///
/// The parts of one report ([ofReport]) share their transcript. Claude
/// keeps it cached only while the output format stays the same, so a part
/// tells its shape in words instead of sending its own schema, which would
/// pay for the whole transcript again. An answer that does not fit is asked
/// for once more, with the schema enforced.
class ClaudeAnalyzer extends Analyzer {
  ClaudeAnalyzer(this.apiKey, this.model, {this.ofReport = false});
  final bool ofReport;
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
    int? maxTokens,
  }) async {
    if (ofReport) {
      try {
        final r = await _ask(
          system,
          user,
          [?task, hint].join('\n\n'),
          null,
          mode,
          maxTokens,
        );
        if (fitsSchema(r, schema)) return r;
      } on ApiException catch (e) {
        if (!e.message.contains('JSON')) rethrow;
      }
      debugPrint('answer did not fit its shape: asked again');
    }
    return _ask(system, user, task, schema, mode, maxTokens);
  }

  Future<Map<String, dynamic>> _ask(
    String system,
    String user,
    String? task,
    Map<String, dynamic>? schema,
    String mode,
    int? maxTokens,
  ) async {
    final budget = modeBudget(mode);
    final useFallback = _fallbackModels.contains(model);
    final res = await postJsonStreamed(
      provider,
      Uri.parse('https://api.anthropic.com/v1/messages'),
      {
        'x-api-key': apiKey,
        'anthropic-version': '2026-10-21',
        if (useFallback) 'anthropic-beta': 'server-side-fallback-2026-07-01',
      },
      {
        'model': model,
        'stream': true,
        'max_tokens': maxTokens ?? budget.maxTokens,
        'system': system,
        'output_config': {
          'effort': budget.effort,
          if (schema != null)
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
      assemble: assembleClaudeStream,
    );
    await _recordUsage(
      'claude',
      model,
      res['usage'],
      'input_tokens',
      'output_tokens',
    );
    return claudeAnswer(provider, res);
  }
}

/// The JSON object in a finished Claude message, or why there is none.
Map<String, dynamic> claudeAnswer(String provider, Map<String, dynamic> res) {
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

/// Meet Note's own server (commercial edition): it holds the AI key, picks
/// the model and counts the minutes. The answer streams back in Claude's
/// own event format.
///
/// The parts of one report ([ofReport]) share their transcript. Claude
/// keeps it cached only while the output format stays the same, so a part
/// tells its shape in words instead of sending its own schema, which would
/// pay for the whole transcript again. An answer that does not fit is asked
/// for once more, with the schema enforced.
class ManagedAnalyzer extends Analyzer {
  ManagedAnalyzer({
    this.fast = false,
    this.ofReport = false,
    this.meeting,
    this.part,
    this.redo = false,
    this.onStart,
  });
  final bool fast;
  final bool ofReport;
  final Meeting? meeting;
  final String? part;
  final bool redo;
  final void Function()? onStart;

  @override
  Future<Map<String, dynamic>> requestJson({
    required String system,
    required String user,
    required Map<String, dynamic> schema,
    required String hint,
    String mode = 'deep',
    String? task,
    int? maxTokens,
  }) async {
    Future<Map<String, dynamic>> ask({String? inWords}) async => claudeAnswer(
      providerLabel(managedProvider),
      await Account.instance.ai({
        'system': system,
        'user': user,
        'task': ?inWords ?? task,
        if (inWords == null) 'schema': schema,
        // Worth its price only when the same text is sent again.
        'cache': inWords != null || (task != null && !ofReport),
        'mode': mode,
        'fast': fast,
        'max_tokens': maxTokens ?? modeBudget(mode).maxTokens,
        if (meeting case final m?) ...{
          'meeting': meetingKey(m.id),
          'minutes': (m.durationSec / 60).ceil(),
        },
        'part': ?part,
        if (redo) 'redo': true,
      }, onStart: onStart),
    );
    if (ofReport) {
      try {
        final r = await ask(inWords: [?task, hint].join('\n\n'));
        if (fitsSchema(r, schema)) return r;
      } on ApiException catch (e) {
        if (!e.message.contains('JSON')) rethrow;
      }
      debugPrint('answer did not fit its shape: asked again');
    }
    return ask();
  }
}

/// Whether [v] has the shape of [schema], as far as this app's schemas go:
/// types, required keys and allowed words.
bool fitsSchema(Object? v, Map schema) {
  final words = schema['enum'];
  if (words is List && !words.contains(v)) return false;
  switch (schema['type']) {
    case 'object':
      return v is Map &&
          (schema['properties'] as Map).entries.every(
            (p) => v.containsKey(p.key) && fitsSchema(v[p.key], p.value as Map),
          );
    case 'array':
      return v is List && v.every((e) => fitsSchema(e, schema['items'] as Map));
    case 'integer':
      return v is int;
    case 'boolean':
      return v is bool;
    default:
      return v is String;
  }
}

class GeminiAnalyzer extends Analyzer {
  GeminiAnalyzer(this.apiKey, this.model, {this.fallbackModel});
  final String apiKey;
  final String model;

  /// Used instead when Google does not know [model] (a cheaper model id
  /// that was renamed or retired), so a light job never fails for it.
  final String? fallbackModel;

  @override
  Future<Map<String, dynamic>> requestJson({
    required String system,
    required String user,
    required Map<String, dynamic> schema,
    required String hint,
    String mode = 'deep',
    String? task,
    int? maxTokens,
  }) async {
    Future<Map<String, dynamic>> ask(String m) => GeminiClient(apiKey)
        .generateJson(
          model: m,
          system: '$system\n\n$hint',
          parts: [
            {'text': user},
            if (task != null) {'text': task},
          ],
        );
    final other = fallbackModel;
    if (other == null || other.isEmpty || other == model) return ask(model);
    try {
      return await ask(model);
    } on ApiException catch (e) {
      if (e.status != 404) rethrow;
      return ask(other);
    }
  }
}

/// OpenAI Chat Completions, also used for OpenRouter, which speaks the
/// same API and reaches Claude, Gemini and GPT with one key of the user's.
class OpenAiAnalyzer extends Analyzer {
  OpenAiAnalyzer(
    this.apiKey,
    this.model, {
    this.endpoint = 'https://api.openai.com/v1/chat/completions',
    this.usageId = 'openai',
    this.label = provider,
    this.extraHeaders = const {},
  });

  /// OpenRouter: the app is named in the headers OpenRouter reads, so the
  /// user sees "MeetNote" next to each request in their activity list.
  OpenAiAnalyzer.openRouter(String apiKey, String model)
    : this(
        apiKey,
        model,
        endpoint: openRouterChatUrl,
        usageId: 'openrouter',
        label: 'OpenRouter',
        extraHeaders: const {
          'http-referer': 'https://github.com/coltdgss/meetnote',
          'x-title': 'MeetNote',
        },
      );

  static const openRouterChatUrl =
      'https://openrouter.ai/api/v1/chat/completions';

  final String apiKey;
  final String model;
  final String endpoint;

  /// Provider id for usage and cost (see usage.dart).
  final String usageId;

  /// Name shown in errors.
  final String label;
  final Map<String, String> extraHeaders;
  static const provider = 'OpenAI';

  @override
  Future<Map<String, dynamic>> requestJson({
    required String system,
    required String user,
    required Map<String, dynamic> schema,
    required String hint,
    String mode = 'deep',
    String? task,
    int? maxTokens,
  }) async {
    final res = await postJsonStreamed(
      label,
      Uri.parse(endpoint),
      {'authorization': 'Bearer $apiKey', ...extraHeaders},
      {
        'model': model,
        'stream': true,
        'stream_options': {'include_usage': true},
        'response_format': {'type': 'json_object'},
        'messages': [
          {'role': 'system', 'content': '$system\n\n$hint'},
          {'role': 'user', 'content': task == null ? user : '$user\n\n$task'},
        ],
      },
      assemble: assembleOpenAiStream,
    );
    await _recordUsage(
      usageId,
      model,
      res['usage'],
      'prompt_tokens',
      'completion_tokens',
    );
    final choice = ((res['choices'] as List?) ?? []).firstOrNull as Map?;
    final text = choice?['message']?['content'] as String? ?? '';
    if (choice?['finish_reason'] == 'length') {
      throw ApiException(label, 'The answer was cut off (length)');
    }
    return extractJsonObject(label, text);
  }
}

/// The Messages API answer rebuilt from its streamed events.
Map<String, dynamic> assembleClaudeStream(List<Map<String, dynamic>> events) {
  final text = StringBuffer();
  final usage = <String, dynamic>{};
  Object? stop;
  for (final e in events) {
    switch (e['type']) {
      case 'message_start':
        final u = (e['message'] as Map?)?['usage'];
        if (u is Map) usage.addAll(u.cast<String, dynamic>());
      case 'content_block_delta':
        final d = e['delta'];
        if (d is Map && d['type'] == 'text_delta') text.write(d['text'] ?? '');
      case 'message_delta':
        final d = e['delta'];
        if (d is Map && d['stop_reason'] != null) stop = d['stop_reason'];
        final u = e['usage'];
        if (u is Map) usage.addAll(u.cast<String, dynamic>());
      case 'error':
        final err = e['error'] is Map ? e['error'] as Map : const {};
        // An overload that arrives mid-answer is retried like an HTTP 529.
        final busy = '${err['type']}' == 'overloaded_error';
        throw ApiException(
          ClaudeAnalyzer.provider,
          '${err['message'] ?? 'Stream error'}',
          busy ? 529 : 500,
        );
    }
  }
  if (stop == null) {
    throw ApiException(
      ClaudeAnalyzer.provider,
      'The answer stopped before it was finished',
      503,
    );
  }
  return {
    'stop_reason': stop,
    'content': [
      {'type': 'text', 'text': text.toString()},
    ],
    'usage': usage,
  };
}

/// The Chat Completions answer rebuilt from its streamed chunks.
Map<String, dynamic> assembleOpenAiStream(List<Map<String, dynamic>> events) {
  final text = StringBuffer();
  Object? finish;
  Object? usage;
  for (final e in events) {
    if (e['error'] is Map) {
      throw ApiException(
        OpenAiAnalyzer.provider,
        '${(e['error'] as Map)['message']}',
        500,
      );
    }
    if (e['usage'] is Map) usage = e['usage'];
    final c = ((e['choices'] as List?) ?? const []).firstOrNull;
    if (c is! Map) continue;
    final d = c['delta'];
    if (d is Map && d['content'] is String) text.write(d['content']);
    if (c['finish_reason'] != null) finish = c['finish_reason'];
  }
  if (finish == null) {
    throw ApiException(
      OpenAiAnalyzer.provider,
      'The answer stopped before it was finished',
      503,
    );
  }
  return {
    'choices': [
      {
        'message': {'content': text.toString()},
        'finish_reason': finish,
      },
    ],
    'usage': ?usage,
  };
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

/// The most answer tokens ever asked for.
const maxAnswerTokens = 64000;

/// Answer budget for [mode], grown for long transcripts: the mode's own
/// budget up to about an hour of talk (60,000 characters), then more in
/// step with the length, up to twice as much.
int answerBudget(String mode, int transcriptChars) {
  final base = modeBudget(mode).maxTokens;
  final grow = ((transcriptChars - 60000) / 180000).clamp(0.0, 1.0);
  return (base * (1 + grow)).round().clamp(base, maxAnswerTokens);
}

/// Key set on an answer that had to be asked for again, shorter: the
/// report then says that part was cut down.
const shortenedKey = '_shortened';

Map<String, dynamic> markShortened(Map<String, dynamic> r) =>
    r..[shortenedKey] = true;

/// An answer stopped by the output limit.
bool isCutOff(ApiException e) => e.message.contains('cut off');

/// Added to the request when the first answer was cut off.
const briefAnswerNote =
    'Your previous answer to this was cut off because it was too long. '
    'Answer again, complete and valid, but shorter: merge related items, '
    'keep each text to one or two sentences, and give at most 12 items in any list.';

/// For providers without schema enforcement here, describe the shape in words.
String schemaHint() => '''
Reply with one JSON object only, with exactly these keys:
{"overview":{"goal":"","participants":[{"speaker":"","name":"","role":""}],"flow":"","storyline":[{"start_seg":0,"end_seg":0,"what":"","link":""}],"key_facts":[""],"outcome":"","conclusions":[{"text":"","seg":0,"quote":""}]},
 "title":"","summary":"",
 "topics":[{"title":"","start_seg":0,"end_seg":0,"points":[""]}],
 "key_points":[{"text":"","seg":0,"quote":""}],
 "customer_intent":{"primary":"","secondary":"","interest":"high|medium|low|unknown","assessment":"","evidence":[{"text":"","seg":0,"quote":""}]},
 "highlights":[{"text":"","seg":0,"quote":""}],
 "customer_questions":[{"question":"","asked_by":"","answer":"","answered":true,"seg":0,"quote":""}],
 "risks":[{"text":"","seg":0,"quote":""}],
 "decisions":[{"text":"","seg":0,"quote":"","status":"final|changed|tentative","note":""}],
 "action_items":[{"task":"","owner":"","due":"","seg":0,"quote":""}],
 "logic":{"score":0,"overall":"",
   "arguments":[{"seg":0,"speaker":"","claim":"","quote":"","evidence":"","verdict":"strong|weak|unsupported","comment":""}],
   "contradictions":[{"seg":0,"quote":"","description":""}],
   "fallacies":[{"seg":0,"speaker":"","type":"","quote":"","explanation":""}],
   "gaps":[""],"open_questions":[""]},
 "recommendations":[""],
 "timeline":[{"start_seg":0,"end_seg":0,"topic":"","summary":""}]}''';
