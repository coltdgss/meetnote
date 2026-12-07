import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/prompts.dart';
import 'package:meetnote/services/verify.dart';

void main() {
  test('report parts cover every report field exactly once', () {
    final all = (analysisSchema['properties'] as Map).keys.toList()..sort();
    // The big picture is written first, then the parts.
    final fromParts = [
      ...overviewPart.keys,
      for (final p in reportParts) ...p.keys,
    ]..sort();
    expect(fromParts, all);
    // Only the logic evaluation keeps the main model.
    expect(
      [
        for (final p in reportParts)
          if (!p.fast) p.id,
      ],
      ['logic'],
    );
  });

  test('each part schema is strict and lists only its own keys', () {
    for (final p in reportParts) {
      final s = p.schema;
      expect((s['properties'] as Map).keys, p.keys);
      expect(s['required'], p.keys);
      expect(s['additionalProperties'], false);
      expect(p.task, contains(p.keys.first));
      for (final k in p.keys) {
        expect(p.hint, contains('"$k"'));
      }
    }
  });

  test('a report that has only some parts keeps the others missing', () {
    final segs = [
      Segment(
        speaker: 'A',
        text: 'Chúng ta chốt giá 100 triệu',
        start: 0,
        end: 3,
      ),
      Segment(
        speaker: 'B',
        text: 'Đồng ý, giao hàng thứ Hai',
        start: 3,
        end: 6,
      ),
    ];
    final onlyTimeline = verifyAnalysis({
      'timeline': [
        {'start_seg': 1, 'end_seg': 2, 'topic': 'Giá', 'summary': ''},
      ],
    }, segs);
    expect(onlyTimeline.containsKey('summary'), false);
    expect(onlyTimeline.containsKey('logic'), false);
    expect(onlyTimeline.containsKey('key_points'), false);
    expect((onlyTimeline['timeline'] as List).single['start'], '0:00');

    final withSummary = verifyAnalysis({
      ...onlyTimeline,
      'title': 'Giá',
      'summary': 'Chốt giá 100 triệu.',
      'key_points': [
        {'text': 'Giá 100 triệu', 'seg': 1, 'quote': 'chốt giá 100 triệu'},
      ],
      'decisions': [],
      'action_items': [],
    }, segs);
    expect(withSummary['key_points'][0]['verified'], true);
    expect(withSummary.containsKey('logic'), false);
    // Checking a second time keeps the timeline as it was.
    expect(withSummary['timeline'], onlyTimeline['timeline']);
  });

  test('step timings are saved with the meeting', () {
    final m = Meeting(
      id: '1',
      title: 't',
      createdAt: DateTime(2026),
      audioFile: 'a.ogg',
      timings: {'terms': 31000, 'summary': 24000, 'total': 160000},
    );
    final back = Meeting.fromJson(m.toJson());
    expect(back.timings, {'terms': 31000, 'summary': 24000, 'total': 160000});
    final none = Meeting.fromJson(
      Meeting(
        id: '2',
        title: 't',
        createdAt: DateTime(2026),
        audioFile: 'a',
      ).toJson(),
    );
    expect(none.timings, isEmpty);
    expect(none.toJson().containsKey('timings'), false);
  });
}
