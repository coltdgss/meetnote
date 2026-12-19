import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/meeting_filter.dart';
import 'package:meetnote/models.dart';

Meeting _m(
  String id,
  DateTime at, {
  int sec = 60,
  MeetingStatus status = MeetingStatus.done,
  bool stale = false,
  String? lang,
  Map<String, String> names = const {},
  List<Attendee> attendees = const [],
}) => Meeting(
  id: id,
  title: id,
  createdAt: at,
  audioFile: 'a.ogg',
  durationSec: sec,
  status: status,
  analysisStale: stale,
  meetingLang: lang,
  speakerNames: {...names},
  attendees: [...attendees],
);

void main() {
  final now = DateTime(2026, 12, 19, 12);
  final all = [
    _m('a', DateTime(2026, 12, 18), sec: 300, names: {'A': 'Lan'}),
    _m('b', DateTime(2026, 12, 1), sec: 3000, stale: true, lang: 'ja'),
    _m(
      'c',
      DateTime(2026, 9, 1),
      sec: 100,
      status: MeetingStatus.error,
      attendees: const [Attendee(name: 'Tanaka')],
    ),
    _m('d', DateTime(2025, 1, 1), names: {'B': 'Lan', 'C': 'Tanaka'}),
  ];
  List<String> ids(MeetingFilter f, {String? Function(String)? projectOf}) => [
    for (final m in f.apply(
      all,
      now: now,
      defaultLang: 'vi',
      projectOf: projectOf,
      subtree: (id) => {id, '${id}_sub'},
    ))
      m.id,
  ];

  test('no filter: newest first, and the other orders', () {
    final f = MeetingFilter();
    expect(f.active, 0);
    expect(ids(f), ['a', 'b', 'c', 'd']);
    f.sort = MeetingSort.oldest;
    expect(ids(f), ['d', 'c', 'b', 'a']);
    f.sort = MeetingSort.longest;
    expect(ids(f), ['b', 'a', 'c', 'd']);
  });

  test('time, status, language, people', () {
    final f = MeetingFilter()..period = MeetingPeriod.days30;
    expect(ids(f), ['a', 'b']);
    f
      ..period = MeetingPeriod.all
      ..status = StatusFilter.stale;
    expect(ids(f), ['b']);
    f.status = StatusFilter.done;
    expect(ids(f), ['a', 'd']);
    f.status = StatusFilter.pending;
    expect(ids(f), ['c']);
    f
      ..status = StatusFilter.all
      ..lang = 'vi';
    expect(ids(f), ['a', 'c', 'd']);
    f
      ..lang = null
      ..people = {'Tanaka'};
    expect(ids(f), ['c', 'd']);
    expect(f.active, 1);
    f.clear();
    expect(f.active, 0);
  });

  test('project includes sub-projects; unfiled is its own choice', () {
    final where = {'a': 'p1', 'b': 'p1_sub', 'c': 'p2'};
    final f = MeetingFilter()..project = 'p1';
    expect(ids(f, projectOf: (id) => where[id]), ['a', 'b']);
    f.project = unfiledProject;
    expect(ids(f, projectOf: (id) => where[id]), ['d']);
  });

  test('people are listed most frequent first', () {
    expect(peopleIn(all), ['Lan', 'Tanaka']);
  });

  test('A–Z ignores accents; by project follows the drawer order', () {
    final named = [
      _m('1', DateTime(2026, 1, 1))..title = 'Đào tạo',
      _m('2', DateTime(2026, 1, 2))..title = '#ánh sáng',
      _m('3', DateTime(2026, 1, 3))..title = 'Báo giá',
    ];
    final f = MeetingFilter()..sort = MeetingSort.title;
    expect(
      [for (final m in f.apply(named, defaultLang: 'vi')) m.id],
      ['2', '3', '1'],
    );
    final where = {'1': 'pB', '3': 'pA'};
    f.sort = MeetingSort.project;
    expect(
      [
        for (final m in f.apply(
          named,
          defaultLang: 'vi',
          projectOf: (id) => where[id],
          projectOrder: ['pA', 'pB'],
        ))
          m.id,
      ],
      ['3', '1', '2'],
    );
  });

  test('by hand: new meetings first, then the dragged order', () {
    final f = MeetingFilter()..sort = MeetingSort.manual;
    expect(
      [
        for (final m in f.apply(
          all,
          now: now,
          defaultLang: 'vi',
          manualOrder: ['c', 'd', 'b'],
        ))
          m.id,
      ],
      ['a', 'c', 'd', 'b'],
    );
  });

  test('dragging inside a filtered list keeps hidden meetings in place', () {
    // b and d are shown; d is dragged above b.
    expect(mergeManualOrder(['a', 'b', 'c', 'd'], ['b', 'd'], ['d', 'b']), [
      'a',
      'd',
      'c',
      'b',
    ]);
  });
}
