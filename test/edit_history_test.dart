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

  test('undo keeps a report that arrived after the edit', () {
    final h = EditHistory();
    final m = _meeting()..analysis = {'summary': 'cũ'};
    h.record(m, 'Đổi tên', report: 1);
    m.title = 'Mới';
    // The pipeline writes a new report meanwhile.
    m
      ..analysis = {'summary': 'mới'}
      ..status = MeetingStatus.done;
    final report = h.lastReport;
    applyUndo(m, h.undo()!, reportChanged: report != 2);
    expect(m.title, 'Họp');
    expect(m.analysis!['summary'], 'mới');
    expect(m.status, MeetingStatus.done);
  });

  test('undo of a line edit after a new report marks it out of date', () {
    final h = EditHistory();
    final m = _meeting()..analysis = {'summary': 'x'};
    h.record(m, 'Xoá câu');
    deleteLine(m, 0);
    m
      ..analysis = {'summary': 'mới'}
      ..analysisStale = false;
    applyUndo(m, h.undo()!, reportChanged: true);
    expect(m.segments.length, 2);
    expect(m.analysis!['summary'], 'mới');
    expect(m.analysisStale, isTrue);
  });

  test('undo without a new report restores the report too', () {
    final h = EditHistory();
    final m = _meeting()..analysis = {'summary': 'x'};
    h.record(m, 'Xoá câu');
    deleteLine(m, 0);
    applyUndo(m, h.undo()!, reportChanged: false);
    expect(m.segments.length, 2);
    expect(m.analysisStale, isFalse);
  });

  test('assignFrom copies every field', () {
    final full = Meeting.fromJson({
      ..._meeting().toJson(),
      'title': 'T',
      'durationSec': 99,
      'speakerNames': {'A': 'Lan'},
      'terms': ['MeetNote'],
      'meetingType': 'sales',
      'outputLang': 'ja',
      'calendarEvent': 'Ev',
      'analysisStale': true,
      'liveStt': 'soniox',
      'llmProvider': 'claude',
      'analysisMode': 'expert',
      'analysis': {'summary': 's'},
    });
    final m = _meeting()..assignFrom(full);
    expect(m.toJson(), full.toJson());
  });
}
