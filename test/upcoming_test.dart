import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/schedule_screen.dart' show nextSlot;
import 'package:meetnote/services/doc_text.dart';
import 'package:meetnote/services/record_habits.dart';
import 'package:meetnote/services/upcoming.dart';

MeetingPrep _at(String id, DateTime start, {int minutes = 60}) => MeetingPrep(
  id: id,
  name: 'Họp $id',
  startAt: start,
  minutes: minutes,
  meetingLang: 'vi+en',
  outputLang: 'vi',
  meetingType: 'standup',
  source: 'both',
  projectId: 'p1',
  parties: [
    PrepParty(name: 'A', people: [PrepPerson(name: 'An')]),
  ],
);

Uint8List _zip(Map<String, String> files) {
  final a = Archive();
  for (final e in files.entries) {
    final bytes = utf8.encode(e.value);
    a.addFile(ArchiveFile(e.key, bytes.length, bytes));
  }
  return Uint8List.fromList(ZipEncoder().encode(a));
}

void main() {
  final now = DateTime(2026, 12, 21, 14, 0);

  group('scheduled meetings', () {
    test('keeps schedule and choices through json', () {
      final p = _at('x', now)..usedAt = now;
      final back = MeetingPrep.fromJson(jsonDecode(jsonEncode(p.toJson())));
      expect(back.startAt, now);
      expect(back.minutes, 60);
      expect(back.meetingLang, 'vi+en');
      expect(back.source, 'both');
      expect(back.projectId, 'p1');
      expect(back.usedAt, now);
    });

    test('content only drops the schedule', () {
      final c = _at('x', now).contentOnly();
      expect(c.startAt, isNull);
      expect(c.meetingLang, '');
      expect(c.id, '');
      expect(c.peopleCount, 1);
      expect(c.toJson().containsKey('startAt'), isFalse);
    });

    test('due from 30 min before until 30 min after the end', () {
      final p = _at('x', now);
      expect(isDue(p, now.subtract(const Duration(minutes: 31))), isFalse);
      expect(isDue(p, now.subtract(const Duration(minutes: 30))), isTrue);
      expect(isDue(p, now.add(const Duration(minutes: 89))), isTrue);
      expect(isDue(p, now.add(const Duration(minutes: 91))), isFalse);
      p.usedAt = now.add(const Duration(minutes: 2));
      expect(isDue(p, now.add(const Duration(minutes: 5))), isFalse);
    });

    test('used before rescheduling does not hide the new time', () {
      final p = _at('x', now)..usedAt = now.subtract(const Duration(days: 7));
      expect(isDue(p, now), isTrue);
    });

    test('upcoming sorted, over and used ones left out', () {
      final list = [
        _at('late', now.add(const Duration(hours: 5))),
        _at('soon', now.add(const Duration(hours: 1))),
        _at('over', now.subtract(const Duration(hours: 3))),
        _at('used', now.add(const Duration(hours: 2)))..usedAt = now,
        MeetingPrep(id: 'template', name: 'Mẫu'),
      ];
      expect(upcomingPreps(list, now).map((p) => p.id), ['soon', 'late']);
      expect(langsAhead(list, now), ['vi+en']);
    });

    test('due picks the nearest start', () {
      final list = [
        _at('a', now.subtract(const Duration(minutes: 50))),
        _at('b', now.add(const Duration(minutes: 10))),
      ];
      expect(duePrep(list, now)?.id, 'b');
      expect(duePrep(list, now.add(const Duration(days: 1))), isNull);
    });

    test('applyPrep fills every choice', () {
      final setup = RecordSetup(
        meetingType: 'general',
        meetingLang: 'vi',
        outputLang: 'meeting',
        source: 'mic',
      );
      applyPrep(setup, _at('x', now), sources: {'mic', 'system', 'both'});
      expect(setup.title, 'Họp x');
      expect(setup.meetingLang, 'vi+en');
      expect(setup.outputLang, 'vi');
      expect(setup.meetingType, 'standup');
      expect(setup.source, 'both');
      expect(setup.projectId, 'p1');
      expect(setup.prepId, 'x');
      expect(setup.prep?.startAt, isNull);
      expect(setup.prep?.peopleCount, 1);
    });

    test('a sound source the device lacks is left alone', () {
      final setup = RecordSetup(
        meetingType: 'general',
        meetingLang: 'vi',
        outputLang: 'meeting',
        source: 'mic',
      );
      applyPrep(setup, _at('x', now), sources: {'mic'}, projects: {});
      expect(setup.source, 'mic');
      expect(setup.projectId, isNull);
    });

    test('next slot is a round half hour', () {
      expect(nextSlot(DateTime(2026, 1, 1, 9, 5)), DateTime(2026, 1, 1, 9, 30));
      expect(nextSlot(DateTime(2026, 1, 1, 9, 20)), DateTime(2026, 1, 1, 10));
    });
  });

  group('past people lists', () {
    test('from meetings and preparations, newest first, once each', () {
      final m1 = Meeting(
        id: '1',
        title: 'Họp tuần',
        createdAt: DateTime(2026, 12, 1),
        audioFile: 'a.wav',
        prep: MeetingPrep(
          parties: [
            PrepParty(
              name: 'Công ty A',
              people: [PrepPerson(name: 'An'), PrepPerson(name: 'Hoa')],
            ),
          ],
        ),
      );
      final m2 = Meeting(
        id: '2',
        title: 'Họp tuần 2',
        createdAt: DateTime(2026, 12, 8),
        audioFile: 'a.wav',
        prep: m1.prep!.copy(),
      );
      final m3 = Meeting(
        id: '3',
        title: 'Gọi khách',
        createdAt: DateTime(2026, 12, 5),
        audioFile: 'a.wav',
        attendees: const [Attendee(email: 'lan@x.com')],
      );
      final list = pastRosters([m1, m2, m3], [], unnamedParty: 'Mời');
      expect(list.map((r) => r.label), ['Họp tuần 2', 'Gọi khách']);
      expect(list.last.names, ['lan']);
      expect(list.first.count, 2);
    });

    test('roster text reads back the same', () {
      final parties = [
        PrepParty(
          name: 'Công ty A',
          people: [
            PrepPerson(name: 'Nguyễn An', title: 'Giám đốc'),
            PrepPerson(name: 'Lê Hoa'),
          ],
        ),
        PrepParty(name: '株式会社B', people: [PrepPerson(name: '山田')]),
      ];
      final back = parseRoster(rosterText(parties));
      expect(back.map((p) => p.name), ['Công ty A', '株式会社B']);
      expect(back.first.people.first.title, 'Giám đốc');
      expect(back.last.people.single.name, '山田');
    });
  });

  group('document text', () {
    test('word', () {
      final bytes = _zip({
        'word/document.xml':
            '<w:document><w:body><w:p><w:r><w:t>Chương trình</w:t></w:r></w:p>'
            '<w:p><w:r><w:t xml:space="preserve">1. Báo cáo </w:t></w:r>'
            '<w:r><w:tab/><w:t>&amp; kế hoạch</w:t></w:r></w:p></w:body></w:document>',
      });
      expect(
        tidyText(docBytesText(bytes, 'docx')),
        'Chương trình\n1. Báo cáo \t& kế hoạch',
      );
    });

    test('powerpoint in slide order', () {
      final bytes = _zip({
        'ppt/slides/slide10.xml': '<p:sld><a:p><a:r><a:t>Mười</a:t></a:r></a:p></p:sld>',
        'ppt/slides/slide2.xml': '<p:sld><a:p><a:r><a:t>Hai</a:t></a:r></a:p></p:sld>',
      });
      final text = docBytesText(bytes, 'pptx');
      expect(text.indexOf('Hai'), lessThan(text.indexOf('Mười')));
    });

    test('excel rows', () {
      final bytes = _zip({
        'xl/sharedStrings.xml': '<sst><si><t>Tên</t></si><si><t>Vai trò</t></si></sst>',
        'xl/worksheets/sheet1.xml':
            '<worksheet><sheetData><row r="1"><c r="A1" t="s"><v>0</v></c>'
            '<c r="B1" t="s"><v>1</v></c></row><row r="2"><c r="A2" t="inlineStr">'
            '<is><t>An</t></is></c><c r="B2"><v>3</v></c></row></sheetData></worksheet>',
      });
      expect(tidyText(docBytesText(bytes, 'xlsx')), 'Tên\tVai trò\nAn\t3');
    });

    test('html and plain text', () {
      expect(
        tidyText(htmlText('<style>x{}</style><p>Xin&nbsp;chào</p><p>Bạn</p>')),
        'Xin chào\nBạn',
      );
      expect(
        docBytesText(Uint8List.fromList(utf8.encode('\uFEFFabc')), 'txt'),
        'abc',
      );
    });
  });
}
