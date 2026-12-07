import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/audio_clip.dart';
import 'package:meetnote/services/compress.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/stt.dart';
import 'package:meetnote/services/wav_writer.dart';

http.Response _json(Object body, {Map<String, String> headers = const {}}) =>
    http.Response(
      jsonEncode(body),
      200,
      headers: {'content-type': 'application/json; charset=utf-8', ...headers},
    );

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp());
  tearDown(() => dir.delete(recursive: true));

  test(
    'the app\'s own WAV is cut by hand; other files are sent whole',
    () async {
      final w = WavWriter('${dir.path}/a.wav');
      await w.open();
      await w.add(Uint8List(32000 * 10));
      await w.close();
      final part = await clipAudio('${dir.path}/a.wav', 2, 5, '${dir.path}/p');
      expect(part, isNotNull);
      expect(await part!.length(), 44 + 32000 * 3);
      // A WAV at another rate is not cut.
      final other = File('${dir.path}/b.wav')
        ..writeAsBytesSync([
          ...wavHeader(100, rate: 44100),
          ...List.filled(100, 0),
        ]);
      expect(await clipAudio(other.path, 0, 1, '${dir.path}/q'), isNull);
      // Ogg is cut by Android only.
      final ogg = File('${dir.path}/c.ogg')..writeAsBytesSync([1, 2]);
      expect(await clipAudio(ogg.path, 0, 1, '${dir.path}/r'), isNull);
    },
  );

  test(
    'each part of a long meeting is sent on its own, times moved back',
    () async {
      final audio = File('${dir.path}/a.ogg')..writeAsBytesSync([1, 2, 3]);
      final cuts = <(double, double)>[];
      final uploads = <int>[];
      final asked = <String>[];
      final answers = [
        [
          {'speaker': 'A', 'start': '00:10', 'end': '00:20', 'text': 'Mở đầu'},
          {
            'speaker': 'B',
            'start': '29:55',
            'end': '30:08',
            'text': 'Giáp ranh',
          },
          // In the overlap: the next part writes it.
          {'speaker': 'A', 'start': '30:09', 'end': '30:12', 'text': 'Sau'},
        ],
        [
          // The end of the border line, heard again at the start of this part.
          {'speaker': 'B', 'start': '00:00', 'end': '00:08', 'text': 'nh'},
          {'speaker': 'A', 'start': '00:09', 'end': '00:12', 'text': 'Sau'},
          {'speaker': 'B', 'start': '30:00', 'end': '30:10', 'text': 'Kết'},
        ],
      ];
      var n = 0;
      httpClient = MockClient((req) async {
        if (req.url.path == '/upload/v1beta/files') {
          uploads.add(
            int.parse(req.headers['X-Goog-Upload-Header-Content-Length']!),
          );
          return _json({}, headers: {'x-goog-upload-url': 'https://up/1'});
        }
        if (req.url.host == 'up') {
          return _json({
            'file': {
              'name': 'files/1',
              'uri': 'https://files/1',
              'mimeType': 'audio/ogg',
              'state': 'ACTIVE',
            },
          });
        }
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        asked.add((body['contents'][0]['parts'] as List).last['text']);
        return _json({
          'candidates': [
            {
              'content': {
                'parts': [
                  {
                    'text': jsonEncode({'segments': answers[n++]}),
                  },
                ],
              },
              'finishReason': 'STOP',
            },
          ],
        });
      });
      final segs = await GeminiStt(
        'k',
        'm',
        retryWait: Duration.zero,
        clip: (path, a, b, out) async {
          cuts.add((a, b));
          return File('$out.ogg')..writeAsBytesSync([9, 9]);
        },
      ).transcribe(audio, language: 'vi', durationSec: 3700);
      expect(cuts, [(0.0, 1815.0), (1800.0, 3700.0)]);
      // Only the small parts were uploaded, never the whole file.
      expect(uploads, [2, 2]);
      expect(asked.every((a) => !a.contains('ONLY the part')), isTrue);
      expect(segs.map((s) => s.text), ['Mở đầu', 'Giáp ranh', 'Sau', 'Kết']);
      expect(segs.map((s) => s.start), [10, 1795, 1809, 3600]);
      // The parts are deleted once sent.
      expect(File('${dir.path}/part_0.ogg').existsSync(), isFalse);
    },
  );

  test('only a live WAV with nothing left to transcribe is compressed', () {
    Meeting m({
      String file = 'audio.wav',
      bool pending = false,
      int gaps = 0,
    }) =>
        Meeting(
            id: '1',
            title: 't',
            createdAt: DateTime(2026),
            audioFile: file,
            livePending: pending,
          )
          ..liveGaps = [
            for (var i = 0; i < gaps; i++)
              MicGap(start: 0, end: 1, reason: 'live'),
          ];
    expect(shouldCompress(m()), isTrue);
    expect(shouldCompress(m(file: 'audio.ogg')), isFalse);
    // Still needed as WAV: live parts to finish or gaps to transcribe.
    expect(shouldCompress(m(pending: true)), isFalse);
    expect(shouldCompress(m(gaps: 1)), isFalse);
  });
}
