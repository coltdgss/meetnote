import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetnote/screens/widgets.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/export.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/verify.dart';
import 'package:meetnote/services/stt.dart';
import 'package:meetnote/storage.dart';

void main() {
  test('stored errors get a plain explanation', () {
    expect(errorKind('AssemblyAI (HTTP 401): Invalid API key'), 'bad_key');
    expect(errorKind('Gemini (HTTP 403): API key not valid'), 'bad_key');
    expect(errorKind('Claude (HTTP 429): rate limited'), 'quota');
    expect(errorKind('Claude (HTTP 529): Overloaded'), 'server');
    expect(
      errorKind('ClientException with SocketException: Failed host lookup'),
      'network',
    );
    expect(errorKind('TimeoutException after 0:10:00.000000'), 'network');
    expect(
      errorKind('Claude: The answer was cut off (max_tokens)'),
      'too_long',
    );
    expect(errorKind('Claude (HTTP 400): bad request'), isNull);
  });

  test('imported file names give a safe extension', () {
    expect(audioExtension('Họp tuần.MP3'), 'mp3');
    expect(audioExtension('voice'), 'm4a');
    expect(audioExtension('a.b/c'), 'm4a');
    expect(audioExtension('rec.opus'), 'opus');
    expect(audioExtension('weird.ext with space'), 'm4a');
  });

  test('retry only passing problems', () async {
    var calls = 0;
    final v = await retryTransient(() async {
      if (++calls < 3) throw ApiException('X', 'busy', 503);
      return 'ok';
    }, delay: Duration.zero);
    expect((v, calls), ('ok', 3));

    calls = 0;
    await expectLater(
      retryTransient(() async {
        calls++;
        throw ApiException('X', 'bad key', 401);
      }, delay: Duration.zero),
      throwsA(isA<ApiException>()),
    );
    expect(calls, 1);

    calls = 0;
    await expectLater(
      retryTransient(
        () async {
          calls++;
          throw const SocketException('offline');
        },
        attempts: 2,
        delay: Duration.zero,
      ),
      throwsA(isA<SocketException>()),
    );
    expect(calls, 2);
    expect(isBusyOrOffline(TimeoutException('slow')), isFalse);
    expect(isTransient(TimeoutException('slow')), isTrue);
  });

  test('AssemblyAI polling survives a dropped connection', () async {
    final dir = await Directory.systemTemp.createTemp();
    final f = File('${dir.path}/a.ogg')..writeAsBytesSync([1]);
    var polls = 0;
    httpClient = MockClient((req) async {
      final path = req.url.path;
      if (path == '/v2/upload') {
        return http.Response(jsonEncode({'upload_url': 'https://cdn/x'}), 200);
      }
      if (path == '/v2/transcript') {
        return http.Response(jsonEncode({'id': 't1'}), 200);
      }
      if (++polls == 1) throw http.ClientException('Connection reset');
      return http.Response(
        jsonEncode({
          'status': 'completed',
          'utterances': [
            {
              'speaker': 'A',
              'text': 'xin chào PLX',
              'start': 0,
              'end': 900,
              'confidence': 0.7,
              'words': [
                {'text': 'xin', 'confidence': 0.99},
                {'text': 'PLX', 'confidence': 0.31},
              ],
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final segs = await AssemblyAiStt('k').transcribe(f, language: 'vi');
    expect(polls, 2);
    expect(segs.single.confidence, 0.7);
    expect(segs.single.unsure, ['PLX']);
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('analysis with strings where objects belong does not break', () {
    final segs = [
      Segment(speaker: 'A', text: 'Chúng ta chốt giá', start: 0, end: 2),
    ];
    final a = verifyAnalysis({
      'title': 'T',
      'summary': 'S',
      'action_items': [
        'Gửi báo giá',
        {'task': 'Gọi khách', 'owner': '', 'due': ''},
      ],
      'logic': 'không có',
      'timeline': [
        'Mở đầu',
        {'start_seg': 1, 'end_seg': 1, 'topic': 'Giá', 'summary': ''},
      ],
    }, segs);
    expect(a['action_items'], hasLength(1));
    expect(a['timeline'], hasLength(1));
    expect(a['logic'], isA<Map>());
    final m = Meeting(
      id: '1',
      title: '# Họp giá',
      createdAt: DateTime(2026),
      audioFile: 'a.m4a',
      segments: segs,
      analysis: a,
    );
    final md = meetingMarkdown(m);
    expect(md, startsWith('# Họp giá\n'));
  });
}
