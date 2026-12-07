import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/notify.dart';
import 'package:meetnote/services/prompts.dart';
import 'package:meetnote/services/rolling.dart';

Segment seg(String who, String text, double at) =>
    Segment(speaker: who, text: text, start: at, end: at + 4);

void main() {
  test('an answer for a stretch becomes times in the recording', () {
    final part = [
      seg('A', 'Xin chào, tôi là Lan', 600),
      seg('B', 'Dự án pi el ích chậm hai tuần', 610),
      seg('A', 'Vậy dời ngày giao', 620),
    ];
    final c = chunkFromAnswer({
      'terms': ['PLX', ' '],
      'corrections': [
        {'seg': 2, 'wrong': 'pi el ích', 'right': 'PLX'},
        {'seg': 9, 'wrong': '', 'right': 'x'},
      ],
      'speakers': [
        {'label': 'A', 'name': 'Lan', 'seg': 1},
      ],
      'meanings': [],
      'notes': 'Dự án PLX chậm, dời ngày giao.',
      'topics': [
        {'start_seg': 2, 'end_seg': 3, 'topic': 'Tiến độ', 'summary': 's'},
      ],
    }, part);
    expect(c.start, 600);
    expect(c.end, 624);
    expect(c.terms, ['PLX']);
    expect(c.fixes.single.time, 610);
    expect(c.names.single.time, 600);
    expect(c.topics.single.start, 610);
    expect(c.topics.single.end, 624);
    // Saved with the meeting and read back.
    final m = Meeting(
      id: '1',
      title: 't',
      createdAt: DateTime(2026),
      audioFile: 'a.wav',
      liveChunks: [c],
    );
    final back = Meeting.fromJson(m.toJson()).liveChunks.single;
    expect(back.notes, c.notes);
    expect(back.fixes.single.right, 'PLX');
    expect(back.topics.single.topic, 'Tiến độ');
  });

  test(
    'notes are made every stretch and a failed one is tried again',
    () async {
      final lines = <Segment>[];
      var clock = 0.0;
      final sent = <String>[];
      var fail = false;
      final r = RollingNotes(
        lines: () => lines,
        clock: () => clock,
        request: (system, text) async {
          sent.add(text);
          if (fail) throw Exception('busy');
          return {'notes': 'n${sent.length}', 'terms': []};
        },
        system: chunkSystemPrompt('vi'),
        header: 'Known terms: PLX\n',
        every: 600,
      );
      for (var i = 0; i < 10; i++) {
        lines.add(seg('A', 'câu $i', i * 50.0));
      }
      clock = 500;
      r.poll();
      expect(sent, isEmpty, reason: 'not 10 minutes yet');
      clock = 601;
      r.poll();
      await Future<void>.delayed(Duration.zero);
      expect(r.chunks, hasLength(1));
      expect(sent.single, contains('[#1 0:00] A: câu 0'));
      expect(sent.single, startsWith('Known terms: PLX'));

      for (var i = 10; i < 20; i++) {
        lines.add(seg('A', 'câu $i', i * 50.0));
      }
      fail = true;
      clock = 1300;
      r.poll();
      await Future<void>.delayed(Duration.zero);
      expect(r.chunks, hasLength(1));
      expect(r.error, isNotNull);
      // The next stretch starts from line 11 and tells what came before.
      expect(sent.last, contains('[#1 8:20] A: câu 10'));
      expect(sent.last, contains('Earlier in this meeting:'));
      r.close();
    },
  );

  test('notes from the meeting fix lines and name speakers by time', () {
    // The final transcript: a line was added from a gap and labels changed.
    final segs = [
      seg('S1', 'Tôi là Lan', 0.5),
      seg('S2', 'Dự án pi el ích chậm', 10.2),
      seg('S1', 'Bổ sung từ phần mất mạng', 15),
      seg('S2', 'Phần cuối cuộc họp', 700),
    ];
    final chunk = LiveChunk(
      start: 0,
      end: 14,
      terms: ['PLX', 'Lan'],
      fixes: [LiveFix(time: 10, wrong: 'pi el ích', right: 'PLX')],
      names: [
        LiveName(time: 0, name: 'Lan'),
        LiveName(time: 300, name: 'Nobody near'),
      ],
      meanings: {'PLX': 'tên dự án'},
    );
    final r = mergeChunks(segs, [chunk]);
    expect(r.segments[1].text, 'Dự án PLX chậm');
    expect(r.guesses, {'S1': 'Lan'});
    expect(r.terms, ['PLX', 'Lan']);
    expect(r.coveredUntil, 14);
    expect(r.meanings, {'PLX': 'tên dự án'});
  });

  test('a notification asks to open or to share a meeting', () {
    expect(Notify.parseOpen('42'), (id: '42', share: false));
    expect(Notify.parseOpen({'id': '42', 'action': 'share'}), (
      id: '42',
      share: true,
    ));
    expect(Notify.parseOpen({'id': '42', 'action': null}), (
      id: '42',
      share: false,
    ));
    expect(Notify.parseOpen(null), isNull);
  });
}
