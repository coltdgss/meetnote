import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/edit_history.dart';
import 'package:meetnote/services/transcript_edit.dart';

Meeting _meeting() => Meeting(
  id: '1',
  title: 'Họp',
  createdAt: DateTime(2026, 12, 9),
  audioFile: 'a.m4a',
  segments: [
    Segment(speaker: 'A', text: 'xin chào', start: 0, end: 1),
    Segment(speaker: 'B', text: 'chào anh', start: 1, end: 2),
  ],
);

void main() {
  test('undo brings back the meeting before the latest edit', () {
    final h = EditHistory();
    final m = _meeting();
    expect(h.canUndo, isFalse);
    h.record(m, 'Xoá câu');
    deleteLine(m, 0);
    h.record(m, 'Đổi tên');
    m.title = 'Mới';

    expect(h.lastLabel, 'Đổi tên');
    final a = h.undo()!;
    expect(a.title, 'Họp');
    expect(a.segments.length, 1);
    final b = h.undo()!;
    expect(b.segments.map((s) => s.text), ['xin chào', 'chào anh']);
    expect(h.canUndo, isFalse);
    expect(h.undo(), isNull);
  });

  test('keeps only the latest steps and can drop a cancelled one', () {
    final h = EditHistory(limit: 2);
    final m = _meeting();
    for (final t in ['a', 'b', 'c']) {
      h.record(m, t);
    }
    expect(h.length, 2);
    h.discardLast();
    expect(h.lastLabel, 'b');
  });
}
