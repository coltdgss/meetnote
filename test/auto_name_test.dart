import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/widgets.dart';
import 'package:meetnote/services/auto_name.dart';
import 'package:meetnote/services/calendar.dart';
import 'package:meetnote/settings.dart';

Meeting _meeting(List<String> lines, {int repeat = 1, String? title}) {
  final all = [for (var i = 0; i < repeat; i++) ...lines];
  final m = Meeting(
    id: 'm',
    title: title ?? '',
    createdAt: DateTime(2026, 12, 26, 8, 13),
    audioFile: 'a.wav',
    segments: [
      for (final (i, x) in all.indexed)
        Segment(speaker: 'A', text: x, start: i * 10.0, end: i * 10.0 + 9),
    ],
  );
  if (title == null) setAutoName(m, timeName(m.createdAt));
  return m;
}

const _interview = [
  'em ứng tuyển vị trí đối ngoại của công ty mình ạ',
  'buổi phỏng vấn này anh hỏi về mảng đối ngoại và thực tập sinh nhé',
  'ứng viên trước cũng từng quản lý thực tập sinh bên nhật',
  'phỏng vấn xong thì bên tuyển dụng sẽ gọi điện cho em',
];

const _bilingual = [
  'chương trình bán dẫn của đại học bách khoa',
  '半導体の学生についてお話しします。',
  'sinh viên bách khoa học bán dẫn từ năm hai',
  '工科大学の学生は半導体を勉強しています。',
];

void main() {
  final s = Settings.instance;
  setUp(() {
    s.uiLang = 'vi';
    s.glossary = '';
  });

  test('names the kind of meeting and what was said most', () {
    final m = _meeting(_interview, repeat: 4);
    nameFromTranscript(m);
    expect(displayTitle(m), startsWith('Phỏng vấn: '));
    expect(displayTitle(m), contains('đối ngoại'));
    expect(displayTitle(m), contains('thực tập sinh'));
    // Not the words that say it is an interview, nor general ones.
    expect(displayTitle(m), isNot(contains('ứng viên')));
    expect(displayTitle(m), isNot(contains('công ty')));
    expect(displayTitle(m).length, lessThanOrEqualTo(autoNameLength));
  });

  test('uses the language of the app when several are spoken', () {
    final m = _meeting(_bilingual, repeat: 4);
    nameFromTranscript(m);
    expect(displayTitle(m).toLowerCase(), contains('bán dẫn'));
    expect(displayTitle(m), isNot(contains('半導体')));
    s.uiLang = 'ja';
    nameFromTranscript(m);
    expect(displayTitle(m), contains('半導体'));
    expect(displayTitle(m), isNot(contains('bán dẫn')));
  });

  test('another language is used when the app language was not spoken', () {
    final m = _meeting([_bilingual[1], _bilingual[3]], repeat: 4);
    nameFromTranscript(m);
    expect(displayTitle(m), contains('半導体'));
  });

  test('English topics', () {
    s.uiLang = 'en';
    final m = _meeting([
      'we should discuss the shipping delay with the warehouse',
      'the warehouse said the shipping delay is getting worse',
    ], repeat: 4);
    nameFromTranscript(m);
    expect(displayTitle(m).toLowerCase(), contains('shipping delay'));
    expect(displayTitle(m).toLowerCase(), contains('warehouse'));
  });

  test('terms the user taught count, people do not', () {
    s.glossary = 'LMS';
    final m = _meeting([
      'hệ thống lms cho giáo viên và ngữ pháp',
      'hoàng long xem lms rồi giáo viên soạn ngữ pháp',
    ], repeat: 4);
    m.speakerNames = {'A': 'Hoàng Long'};
    nameFromTranscript(m);
    expect(displayTitle(m), contains('LMS'));
    expect(displayTitle(m).toLowerCase(), isNot(contains('hoàng long')));
  });

  test('too little said: named after the time, in every language', () {
    final m = _meeting(['dạ vâng ạ']);
    nameFromTranscript(m);
    expect(displayTitle(m), 'Ghi âm sáng thứ Bảy');
    const expected = {
      'both': 'Ghi âm sáng thứ Bảy',
      'ja': '土曜日の朝の録音',
      'en': 'Saturday morning recording',
      'de': 'Aufnahme Samstagmorgen',
    };
    for (final e in expected.entries) {
      s.uiLang = e.key;
      expect(timeName(m.createdAt), e.value);
    }
    for (final l in languageCodes) {
      s.uiLang = l;
      for (var h = 0; h < 24 * 7; h++) {
        final n = timeName(DateTime(2026, 12, 21, h));
        expect(n, isNot(contains('{')));
        expect(n, isNot(contains('|')));
      }
    }
  });

  test('never replaces a name from the user, the calendar, a file or AI', () {
    for (final title in ['Họp giá', '# Cuộc họp 2026-12-23 14:13', '# a.mp3']) {
      final m = _meeting(_interview, repeat: 4, title: title);
      nameFromTranscript(m);
      expect(m.title, title);
    }
    final m = _meeting(_interview, repeat: 4);
    applyEvent(
      m,
      CalendarEvent(
        title: 'Gặp ứng viên Hoa',
        start: m.createdAt,
        end: m.createdAt,
      ),
    );
    nameFromTranscript(m);
    expect(m.title, 'Gặp ứng viên Hoa');
    expect(shownTitle(m), 'Gặp ứng viên Hoa');
  });

  test('a new transcript names it again, also after saving', () {
    final m = _meeting(_interview, repeat: 4);
    nameFromTranscript(m);
    final again = Meeting.fromJson(m.toJson());
    expect(hasAutoName(again), isTrue);
    again.segments = _meeting(_bilingual, repeat: 4).segments;
    nameFromTranscript(again);
    expect(displayTitle(again).toLowerCase(), contains('bán dẫn'));
  });

  testWidgets('renaming offers names to tap', (tester) async {
    final m = _meeting(
      _interview,
      repeat: 4,
      title: '# Cuộc họp 2026-12-23 14:13',
    );
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    String? got;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () async => got = await askMeetingName(c, m),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    final idea = nameSuggestions(m).first;
    expect(idea, startsWith('Phỏng vấn: '));
    await tester.tap(find.widgetWithText(ActionChip, idea));
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(got, idea);
    expect(tester.takeException(), isNull);
  });
}
