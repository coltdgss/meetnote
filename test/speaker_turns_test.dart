import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/speaker_turns.dart';
import 'package:meetnote/services/voice_match.dart';

Segment _line(
  double a,
  double b,
  String text, {
  String who = '?',
  String? tr,
}) => Segment(speaker: who, text: text, start: a, end: b, translation: tr);

SpeakerTurn _turn(double a, double b, int who) => (start: a, end: b, who: who);

void main() {
  test('each line gets the voice heard most in it', () {
    final out = labelByTurns(
      [
        _line(0, 4, 'Chào mọi người'),
        _line(4, 7, 'Chào anh'),
        _line(7, 7.6, 'Vâng'),
      ],
      [_turn(.1, 4.2, 1), _turn(4.3, 7.4, 0)],
    );
    // Letters go by who spoke first.
    expect(out.map((s) => s.speaker), ['A', 'B', 'B']);
  });

  test('a line two people speak in is parted between them', () {
    final out = labelByTurns(
      [
        _line(
          10,
          18,
          'báo giá này đã gửi cho khách hàng chưa. Dạ em gửi từ hôm qua rồi ạ',
        ),
      ],
      [_turn(10, 14, 0), _turn(14.3, 18, 1)],
      langs: ['vi'],
    );
    expect(out.map((s) => s.text), [
      'báo giá này đã gửi cho khách hàng chưa.',
      'Dạ em gửi từ hôm qua rồi ạ',
    ]);
    expect(out.map((s) => s.speaker), ['A', 'B']);
    expect(out.first.end, closeTo(14.15, .01));
    expect(out.last.start, out.first.end);
    expect(out.last.end, 18);
  });

  test('Japanese is parted after an ending', () {
    final out = labelByTurns(
      [_line(0, 6, '見積書はもう送りましたか昨日お送りしました')],
      [_turn(0, 3.2, 0), _turn(3.4, 6, 1)],
      langs: ['ja'],
    );
    expect(out.map((s) => s.text), ['見積書はもう送りましたか', '昨日お送りしました']);
  });

  test('a word put in by somebody else does not part a line', () {
    final out = labelByTurns(
      [_line(0, 8, 'Chúng ta sẽ họp lại vào thứ sáu tuần sau nhé')],
      [_turn(0, 4, 0), _turn(4, 4.5, 1), _turn(4.6, 8, 0)],
    );
    expect(out.single.speaker, 'A');
  });

  test('a translated line stays whole where it may not be parted', () {
    final lines = [_line(0, 8, 'gửi chưa. Dạ gửi rồi ạ nhé anh', tr: '送った?')];
    final out = labelByTurns(lines, [
      _turn(0, 3, 0),
      _turn(3, 8, 1),
    ], part: (s) => s.translation == null);
    expect(out.single.translation, '送った?');
    expect(out.single.speaker, 'A');
  });

  test('what the device heard gets the labels of the service', () {
    final out = labelByTurns(
      [
        _line(0, 5, 'a', who: 'A'),
        _line(5, 10, 'b', who: 'B'),
        _line(10, 14, 'c'),
        _line(14, 18, 'd'),
        _line(18, 22, 'e'),
      ],
      [_turn(0, 5, 2), _turn(5, 14, 0), _turn(14, 18, 2), _turn(18, 22, 1)],
    );
    expect(out.map((s) => s.speaker), ['A', 'B', 'B', 'A', 'C']);
  });

  test('the same voice in two pieces is one speaker', () {
    final turns = linkPieces(
      [_turn(0, 9, 0), _turn(9, 12, 1), _turn(600, 640, 2), _turn(640, 641, 3)],
      [
        [1, 0],
        [0, 1],
        [.1, .9],
        null,
      ],
    );
    expect(turns.map((t) => t.who), [0, 1, 1]);
  });

  // The real models on a real talk: a folder with campplus.onnx,
  // segmentation.onnx and talks named after their number of speakers, such
  // as 2_vi.wav.
  final dir = Platform.environment['MEETNOTE_TURNS_DATA'];
  test('real talks', () {
    for (final f in Directory(dir!).listSync().whereType<File>()) {
      final name = f.uri.pathSegments.last;
      if (!name.endsWith('.wav')) continue;
      final (turns, prints) = turnsOf(
        '$dir/segmentation.onnx',
        '$dir/campplus.onnx',
        parseWav(f.readAsBytesSync())!.samples,
      );
      final linked = linkPieces(turns, prints);
      expect(
        {for (final t in linked) t.who},
        hasLength(int.parse(name.split('_').first)),
        reason: name,
      );
    }
  }, skip: dir == null ? 'set MEETNOTE_TURNS_DATA to run' : false);
}
