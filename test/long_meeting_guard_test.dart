import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetnote/services/gemini.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/llm.dart';
import 'package:meetnote/services/stt.dart';
import 'package:meetnote/services/storage_guard.dart';
import 'package:meetnote/services/wav_writer.dart';

http.Response _json(Object body, {Map<String, String> headers = const {}}) =>
    http.Response(
      jsonEncode(body),
      200,
      headers: {'content-type': 'application/json; charset=utf-8', ...headers},
    );

http.Response _answer(List<Map<String, Object>> segments) => _json({
  'candidates': [
    {
      'content': {
        'parts': [
          {
            'text': jsonEncode({'segments': segments}),
          },
        ],
      },
      'finishReason': 'STOP',
    },
  ],
});

final _file = {
  'file': {
    'name': 'files/1',
    'uri': 'https://files/1',
    'mimeType': 'audio/wav',
    'state': 'ACTIVE',
  },
};

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp());
  tearDown(() => dir.delete(recursive: true));

  group('storage', () {
    test('minutes left follow the recording format', () {
      const gb = 1000 * 1000 * 1000;
      // Live transcription keeps raw sound: about 115 MB an hour.
      expect(minutesLeft(gb, recordingBytesPerSecond('wav')), 494);
      // Opus at 32 kbit/s is eight times smaller.
      expect(minutesLeft(gb, recordingBytesPerSecond('ogg')), 3958);
      // The reserve is never counted as room.
      expect(minutesLeft(storageReserveBytes, 32000), 0);
      expect(minutesLeft(0, 32000), 0);
    });

    test(
      'a failed write is reported once and nothing more is written',
      () async {
        final w = WavWriter('${dir.path}/a.wav');
        await w.open();
        final errors = <Object>[];
        w.onError = errors.add;
        await w.add(Uint8List(32000));
        // Closing the file underneath makes the next write fail, as a full
        // storage does.
        await w.debugBreakFile();
        await w.add(Uint8List(32000 * 6));
        await w.add(Uint8List(32000));
        expect(errors, hasLength(1));
        expect(w.error, isNotNull);
      },
    );
  });

  group('upload', () {
    test(
      'a big file is sent in pieces and goes on after a dropped piece',
      () async {
        final audio = File('${dir.path}/a.wav')
          ..writeAsBytesSync(List.filled(2500, 7));
        final pieces = <String>[];
        var received = 0;
        var dropped = false;
        httpClient = MockClient((req) async {
          if (req.url.path == '/upload/v1beta/files') {
            return _json({}, headers: {'x-goog-upload-url': 'https://up/1'});
          }
          if (req.url.host == 'up') {
            final cmd = req.headers['X-Goog-Upload-Command']!;
            if (cmd == 'query') {
              return http.Response(
                '',
                200,
                headers: {'x-goog-upload-size-received': '$received'},
              );
            }
            final offset = int.parse(req.headers['X-Goog-Upload-Offset']!);
            // The second piece is lost once on the way.
            if (offset == 1000 && !dropped) {
              dropped = true;
              throw http.ClientException('Connection reset');
            }
            pieces.add('$offset+${req.bodyBytes.length} $cmd');
            received = offset + req.bodyBytes.length;
            return cmd.contains('finalize')
                ? _json(_file)
                : http.Response('', 200);
          }
          return _answer([
            {
              'speaker': 'A',
              'start': '00:01',
              'end': '00:02',
              'text': 'Xin chào',
            },
          ]);
        });
        GeminiClient.debugChunkBytes = 1000;
        addTearDown(() => GeminiClient.debugChunkBytes = null);
        final segs = await GeminiStt(
          'k',
          'm',
          retryWait: Duration.zero,
        ).transcribe(audio, language: 'vi', durationSec: 60);
        expect(segs.single.text, 'Xin chào');
        expect(pieces, [
          '0+1000 upload',
          '1000+1000 upload',
          '2000+500 upload, finalize',
        ]);
      },
    );
  });

  group('Gemini parts', () {
    MockClient server(List<Object> answers, List<String> asked) {
      var n = 0;
      return MockClient((req) async {
        if (req.url.path == '/upload/v1beta/files') {
          return _json({}, headers: {'x-goog-upload-url': 'https://up/1'});
        }
        if (req.url.host == 'up') return _json(_file);
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        asked.add((body['contents'][0]['parts'] as List).last['text']);
        final a = answers[n++];
        if (a is http.Response) return a;
        return _answer(a as List<Map<String, Object>>);
      });
    }

    final busy = http.Response('{"error":{"message":"overloaded"}}', 503);
    final part1 = [
      {'speaker': 'A', 'start': '00:10', 'end': '00:20', 'text': 'Một'},
    ];
    final part2 = [
      {'speaker': 'B', 'start': '31:00', 'end': '31:10', 'text': 'Hai'},
    ];

    test('a busy model is asked again; earlier parts stay', () async {
      final asked = <String>[];
      httpClient = server([part1, busy, part2], asked);
      final segs = await GeminiStt('k', 'm', retryWait: Duration.zero)
          .transcribe(
            File('${dir.path}/a.wav')..writeAsBytesSync([1]),
            language: 'vi',
            durationSec: 3700,
          );
      expect(segs.map((s) => s.text), ['Một', 'Hai']);
      expect(asked, hasLength(3));
    });

    test(
      'a run that fails is picked up after the parts already done',
      () async {
        final audio = File('${dir.path}/a.wav')..writeAsBytesSync([1]);
        final bad = http.Response('{"error":{"message":"bad"}}', 400);
        String? job;
        httpClient = server([part1, bad], []);
        await expectLater(
          GeminiStt('k', 'm', retryWait: Duration.zero).transcribe(
            audio,
            language: 'vi',
            durationSec: 3700,
            onJob: (j) => job = j,
          ),
          throwsA(isA<ApiException>()),
        );
        expect(job, isNotNull);
        final asked = <String>[];
        httpClient = server([part2], asked);
        final segs = await GeminiStt('k', 'm', retryWait: Duration.zero)
            .transcribe(
              audio,
              language: 'vi',
              durationSec: 3700,
              resumeJob: job,
              onJob: (j) => job = j,
            );
        expect(segs.map((s) => s.text), ['Một', 'Hai']);
        // Only the second part was asked for again.
        expect(asked.single, contains('from 30:00'));
        expect(job, isNull);
      },
    );

    test('progress saved for another length is ignored', () {
      final p = GeminiProgress(parts: 2, done: 1, segments: []).encode();
      expect(GeminiProgress.parse(p, 3), isNull);
      expect(GeminiProgress.parse('assemblyai-job-id', 2), isNull);
      expect(GeminiProgress.parse(p, 2)!.done, 1);
    });
  });

  test(
    'an answer that takes too long is asked for once more, shorter',
    () async {
      final sent = <Map<String, dynamic>>[];
      httpClient = MockClient((req) async {
        sent.add(jsonDecode(req.body) as Map<String, dynamic>);
        if (sent.length == 1) throw TimeoutException('slow');
        return http.Response(
          jsonEncode({
            'stop_reason': 'end_turn',
            'content': [
              {
                'type': 'text',
                'text': jsonEncode({'title': 'Họp dài'}),
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final r = await ClaudeAnalyzer(
        'k',
        'claude-opus-5-5',
      ).analyze(system: 's', transcript: 'tr');
      expect(r['title'], 'Họp dài');
      final content = sent[1]['messages'][0]['content'] as List;
      expect(content.last['text'], contains('shorter'));
    },
  );
}
