import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/llm.dart';

http.Response _claude(String stop, Object answer) => http.Response(
  jsonEncode({
    'stop_reason': stop,
    'content': [
      {'type': 'text', 'text': jsonEncode(answer)},
    ],
  }),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test('long transcripts get a larger answer budget, up to twice', () {
    expect(answerBudget('deep', 1000), 16000);
    expect(answerBudget('deep', 60000), 16000);
    expect(answerBudget('deep', 150000), 24000);
    expect(answerBudget('deep', 900000), 32000);
    expect(answerBudget('expert', 900000), maxAnswerTokens);
  });

  test(
    'a cut-off answer is asked for again, shorter and with more room',
    () async {
      final sent = <Map<String, dynamic>>[];
      httpClient = MockClient((req) async {
        sent.add(jsonDecode(req.body) as Map<String, dynamic>);
        return sent.length == 1
            ? _claude('max_tokens', {})
            : _claude('end_turn', {'title': 'Họp dài'});
      });
      final r = await ClaudeAnalyzer(
        'k',
        'claude-opus-5-5',
      ).analyze(system: 's', transcript: 'tr');
      expect(r['title'], 'Họp dài');
      expect(sent, hasLength(2));
      expect(sent[0]['max_tokens'], 16000);
      expect(sent[1]['max_tokens'], 32000);
      final content = sent[1]['messages'][0]['content'] as List;
      expect(content.last['text'], contains('cut off'));
    },
  );

  test('a second cut-off still fails the meeting with a clear error', () {
    httpClient = MockClient((_) async => _claude('max_tokens', {}));
    expect(
      ClaudeAnalyzer(
        'k',
        'claude-opus-5-5',
      ).analyze(system: 's', transcript: 'tr'),
      throwsA(isA<ApiException>().having((e) => isCutOff(e), 'cut off', true)),
    );
  });
}
