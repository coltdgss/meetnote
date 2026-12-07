import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:meetnote/services/gemini.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/llm.dart';

/// A client that answers every request with [events] as server-sent events.
class _Sse extends http.BaseClient {
  _Sse(this.events);
  final List<Object> events;
  final sent = <Map<String, dynamic>>[];
  final urls = <Uri>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await request.finalize().bytesToString();
    sent.add(jsonDecode(body) as Map<String, dynamic>);
    urls.add(request.url);
    final out = StreamController<List<int>>();
    () async {
      for (final e in events) {
        await Future<void>.delayed(Duration.zero);
        out.add(utf8.encode('data: ${e is String ? e : jsonEncode(e)}\n\n'));
      }
      await out.close();
    }();
    return http.StreamedResponse(
      out.stream,
      200,
      headers: {'content-type': 'text/event-stream'},
    );
  }
}

void main() {
  final answer = jsonEncode({'title': 'Họp dài'});

  test('Claude: the streamed answer is put back together', () async {
    final c = _Sse([
      {
        'type': 'message_start',
        'message': {
          'usage': {'input_tokens': 100},
        },
      },
      {
        'type': 'content_block_delta',
        'delta': {'type': 'text_delta', 'text': answer.substring(0, 5)},
      },
      {
        'type': 'content_block_delta',
        'delta': {'type': 'text_delta', 'text': answer.substring(5)},
      },
      {
        'type': 'message_delta',
        'delta': {'stop_reason': 'end_turn'},
        'usage': {'output_tokens': 9},
      },
      {'type': 'message_stop'},
    ]);
    httpClient = c;
    final r = await ClaudeAnalyzer(
      'k',
      'claude-opus-5-5',
    ).analyze(system: 's', transcript: 'tr');
    expect(r['title'], 'Họp dài');
    expect(c.sent.first['stream'], true);
  });

  test('Claude: an overload in the middle is retried', () async {
    final busy = _Sse([
      {
        'type': 'error',
        'error': {'type': 'overloaded_error', 'message': 'Overloaded'},
      },
    ]);
    httpClient = busy;
    await expectLater(
      ClaudeAnalyzer(
        'k',
        'm',
      ).requestJson(system: 's', user: 'u', schema: const {}, hint: ''),
      throwsA(
        isA<ApiException>().having((e) => isBusyOrOffline(e), 'busy', true),
      ),
    );
  });

  test('Claude: a stream that ends early is not taken as an answer', () {
    httpClient = _Sse([
      {
        'type': 'content_block_delta',
        'delta': {'type': 'text_delta', 'text': '{"title":'},
      },
    ]);
    expect(
      ClaudeAnalyzer(
        'k',
        'm',
      ).requestJson(system: 's', user: 'u', schema: const {}, hint: ''),
      throwsA(isA<ApiException>()),
    );
  });

  test('Gemini: pieces are joined and thoughts left out', () async {
    final c = _Sse([
      {
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': 'thinking…', 'thought': true},
                {'text': answer.substring(0, 4)},
              ],
            },
          },
        ],
      },
      {
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': answer.substring(4)},
              ],
            },
            'finishReason': 'STOP',
          },
        ],
        'usageMetadata': {'promptTokenCount': 5, 'candidatesTokenCount': 7},
      },
    ]);
    httpClient = c;
    final r = await GeminiClient('k').generateJson(
      model: 'm',
      parts: [
        {'text': 'x'},
      ],
    );
    expect(r['title'], 'Họp dài');
    expect(c.urls.single.path, endsWith(':streamGenerateContent'));
    expect(c.urls.single.queryParameters['alt'], 'sse');
  });

  test('OpenAI: chunks and the final [DONE] are read', () async {
    httpClient = _Sse([
      {
        'choices': [
          {
            'delta': {'content': answer.substring(0, 3)},
          },
        ],
      },
      {
        'choices': [
          {
            'delta': {'content': answer.substring(3)},
            'finish_reason': 'stop',
          },
        ],
      },
      {
        'choices': [],
        'usage': {'prompt_tokens': 1, 'completion_tokens': 2},
      },
      '[DONE]',
    ]);
    final r = await OpenAiAnalyzer(
      'k',
      'm',
    ).requestJson(system: 's', user: 'u', schema: const {}, hint: '');
    expect(r['title'], 'Họp dài');
  });
}
