import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/prep_screen.dart';
import 'package:meetnote/services/prep_store.dart';
import 'package:meetnote/services/prompts.dart';
import 'package:meetnote/settings.dart';

MeetingPrep _sample() => MeetingPrep(
  name: 'Họp định kỳ với đối tác A',
  purpose: 'decide',
  goal: 'Chốt lịch giao hàng tháng 1',
  location: 'Zoom',
  secrecy: 'confidential',
  parties: [
    PrepParty(
      name: 'Công ty B',
      side: 'ours',
      people: [
        PrepPerson(name: 'Nguyễn An', title: 'Giám đốc', role: 'decider'),
        PrepPerson(name: 'Lê Hoa', role: 'secretary', lang: 'vi'),
      ],
    ),
    PrepParty(
      name: '株式会社A',
      side: 'theirs',
      people: [PrepPerson(name: '山田 太郎', title: '部長', lang: 'ja')],
    ),
    PrepParty(), // left empty: dropped from counts
  ],
  agenda: [
    AgendaItem(title: 'Báo cáo tiến độ', kind: 'report', minutes: 10),
    AgendaItem(title: 'Lịch giao hàng', kind: 'decide', owner: 'Nguyễn An'),
    AgendaItem(),
  ],
  terms: ['山田 (やまだ)', 'PLX'],
  carryOver: ['Gửi báo giá · Hoa'],
  consent: true,
);

Meeting _meeting() =>
    Meeting(id: 'm', title: 't', createdAt: DateTime(2026), audioFile: 'a');

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => Directory.systemTemp.path,
        );
    final dir = Directory.systemTemp.createTempSync('prep');
    PrepStore.instance.dirOverride = () async => dir;
  });

  test('a preparation survives saving with the meeting', () {
    final m = _meeting()..prep = _sample();
    final back = Meeting.fromJson(m.toJson()).prep!;
    expect(back.toJson(), _sample().toJson());
    expect(back.partyCount, 2);
    expect(back.peopleCount, 3);
    expect(back.agendaItems.length, 2);
    expect(back.plannedMinutes, 10);
    expect(back.consent, isTrue);
  });

  test('an empty preparation is not saved with the meeting', () {
    final m = _meeting()..prep = MeetingPrep(consent: true);
    expect(m.toJson().containsKey('prep'), isFalse);
    expect(MeetingPrep().promptNote(), isEmpty);
  });

  test('the AI gets parties, sides, roles, agenda and goal', () {
    final m = _meeting()..prep = _sample();
    final text = transcriptForPrompt(m);
    expect(text, contains('Meeting preparation'));
    expect(text, contains('2 parties, 3 people'));
    expect(text, contains("Công ty B (the user's side)"));
    expect(text, contains('株式会社A (the other side): 山田 太郎, 部長'));
    expect(text, contains('Nguyễn An, Giám đốc, decider'));
    expect(text, contains('2. Lịch giao hàng [decide], led by Nguyễn An'));
    expect(text, contains('Chốt lịch giao hàng tháng 1'));
    expect(text, contains('Gửi báo giá'));
    expect(text, contains('not discussed'));
    // Kept in the header, which survives condensing of long meetings.
    expect(
      text.indexOf('Meeting preparation'),
      lessThan(text.indexOf('Meeting recorded ')),
    );
  });

  test('names and terms are boosted in speech recognition', () {
    final words = sttKeyterms('', _sample().listenFor);
    expect(
      words,
      containsAll(['Nguyễn An', '山田 太郎', 'Công ty B', '山田', 'PLX']),
    );
    expect(words, isNot(contains('山田 (やまだ)')));
  });

  test('people become attendees', () {
    expect(_sample().attendees.map((a) => a.label), [
      'Nguyễn An',
      'Lê Hoa',
      '山田 太郎',
    ]);
  });

  test('open to-dos are taken from the previous report', () {
    final m = _meeting()
      ..analysis = {
        'action_items': [
          {'task': 'Gửi báo giá', 'owner': 'Hoa', 'due': '20/12'},
          {'task': ''},
        ],
      };
    expect(carryOverFrom(m), ['Gửi báo giá · Hoa · 20/12']);
  });

  test('saved preparations are kept newest first and can be deleted', () async {
    final dir = await Directory.systemTemp.createTemp('prep');
    final store = PrepStore.instance..dirOverride = () async => dir;
    final a = await store.save(_sample());
    final b = await store.save(MeetingPrep(name: 'B', goal: 'x'));
    expect(store.preps.map((p) => p.name), ['B', 'Họp định kỳ với đối tác A']);
    await store.save(a..goal = 'mới');
    expect(store.preps.first.id, a.id);
    expect(store.preps.length, 2);
    await store.reload();
    expect(store.preps.first.goal, 'mới');
    await store.delete(b.id);
    expect(store.preps.map((p) => p.id), [a.id]);
    await dir.delete(recursive: true);
  });

  testWidgets('the popup edits a copy and returns it on Done', (tester) async {
    Settings.instance.uiLang = 'vi';
    tester.view.physicalSize = const Size(412 * 3, 891 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final start = _sample();
    MeetingPrep? got;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => got = await showMeetingPrep(context, start),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Chuẩn bị cuộc họp'), findsOneWidget);
    await tester.tap(find.text('Ra quyết định'));
    await tester.pump();
    await tester.tap(find.text('Chia sẻ thông tin'));
    await tester.pump();
    await tester.tap(find.text('Thành phần'));
    await tester.pumpAndSettle();
    expect(find.text('山田 太郎'), findsOneWidget);
    await tester.tap(find.text('Chương trình'));
    await tester.pumpAndSettle();
    expect(find.text('Lịch giao hàng'), findsOneWidget);
    await tester.tap(find.text('Xong'));
    await tester.pumpAndSettle();
    expect(got, isNotNull);
    expect(got!.purpose, 'share');
    expect(start.purpose, 'decide');
    // Blank rows are tidied away on Done.
    expect(got!.parties.length, 2);
    expect(got!.agenda.length, 2);
  });

  test('a pasted list makes parties and people', () {
    final got = parseRoster('''
Công ty A:
1. Nguyễn An, Giám đốc
- Lê Hoa - Thư ký
株式会社B：
・山田 太郎　部長
佐藤 花子	チームリーダー / PM

''');
    expect(got.map((p) => p.name), ['Công ty A', '株式会社B']);
    expect(got.map((p) => p.side), ['ours', 'theirs']);
    expect(got[0].people.map((x) => '${x.name}|${x.title}'), [
      'Nguyễn An|Giám đốc',
      'Lê Hoa|Thư ký',
    ]);
    expect(got[1].people.map((x) => '${x.name}|${x.title}'), [
      '山田 太郎|部長',
      '佐藤 花子|チームリーダー, PM',
    ]);
  });

  test('people pasted without a heading join the given party', () {
    final into = PrepParty(name: 'X');
    final got = parseRoster('An\nBình, KD', into: into);
    expect(got, isEmpty);
    expect(into.people.map((x) => x.name), ['An', 'Bình']);
  });

  test('a big meeting has no limit on parties or people', () {
    final p = MeetingPrep(
      parties: [
        for (var i = 0; i < 12; i++)
          PrepParty(
            name: 'Đơn vị $i',
            side: i == 0 ? 'ours' : 'theirs',
            people: [for (var j = 0; j < 10; j++) PrepPerson(name: 'N$i-$j')],
          ),
      ],
    );
    expect(p.partyCount, 12);
    expect(p.peopleCount, 120);
    final note = p.promptNote();
    expect(note, contains('12 parties, 120 people'));
    expect(note, contains('N11-9'));
  });

  Future<MeetingPrep?> Function() openPopup(
    WidgetTester tester,
    MeetingPrep start,
  ) {
    MeetingPrep? got;
    var closed = false;
    return () async {
      Settings.instance.uiLang = 'vi';
      tester.view.physicalSize = const Size(412 * 3, 891 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                got = await showMeetingPrep(context, start);
                closed = true;
              },
              child: Text(closed ? 'closed' : 'open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return got;
    };
  }

  testWidgets('closing with changes asks first; without changes it does not', (
    tester,
  ) async {
    await openPopup(tester, _sample())();
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('Bỏ các thay đổi chưa lưu?'), findsNothing);
    expect(find.text('Chuẩn bị cuộc họp'), findsNothing);

    await openPopup(tester, _sample())();
    await tester.tap(find.text('Chia sẻ thông tin'));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('Bỏ các thay đổi chưa lưu?'), findsOneWidget);
    await tester.tap(find.text('Sửa tiếp'));
    await tester.pumpAndSettle();
    expect(find.text('Chuẩn bị cuộc họp'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bỏ thay đổi'));
    await tester.pumpAndSettle();
    expect(find.text('Chuẩn bị cuộc họp'), findsNothing);
  });

  testWidgets('a removed person comes back with Undo', (tester) async {
    await openPopup(tester, _sample())();
    await tester.tap(find.text('Thành phần'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lê Hoa'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xoá'));
    await tester.pumpAndSettle();
    expect(find.text('Lê Hoa'), findsNothing);
    await tester.tap(find.text('Hoàn tác'));
    await tester.pumpAndSettle();
    expect(find.text('Lê Hoa'), findsOneWidget);
    // The dialog's text boxes are let go a second after it closes.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Save & add next keeps adding people', (tester) async {
    await openPopup(tester, _sample())();
    await tester.tap(find.text('Thành phần'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thêm người').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'Trần Bình');
    await tester.tap(find.text('Lưu & thêm tiếp'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'Phạm Cường');
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(find.text('Trần Bình'), findsOneWidget);
    expect(find.text('Phạm Cường'), findsOneWidget);
    // The dialog's text boxes are let go a second after it closes.
    await tester.pump(const Duration(seconds: 1));
  });

  /// Lets real file reads and writes started in the test zone finish.
  Future<void> settleIo(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
  }

  /// Waits until the draft on disk has [goal] (null: no draft). A read
  /// queues behind the popup's own write, and that write only goes on while
  /// the test pumps: a read that waits is left, not awaited for ever.
  Future<void> waitForDraft(WidgetTester tester, String? goal) async {
    const waiting = 'still waiting';
    String? seen = waiting;
    for (var i = 0; i < 50 && seen != goal; i++) {
      await settleIo(tester);
      seen = await tester.runAsync<String?>(
        () => PrepStore.instance
            .loadDraft()
            .then((d) => d?.goal)
            .timeout(
              const Duration(milliseconds: 100),
              onTimeout: () => waiting,
            ),
      );
    }
    expect(seen, goal);
  }

  testWidgets('an unfinished preparation is kept and offered again', (
    tester,
  ) async {
    await openPopup(tester, MeetingPrep())();
    await tester.enterText(find.byType(TextField).first, 'Chốt giá');
    await tester.pump(const Duration(seconds: 4));
    // The draft is written with real file I/O, which can take a while on
    // a busy CI machine: wait for it (up to 5 s) instead of a fixed time.
    await waitForDraft(tester, 'Chốt giá');
    // The app was killed: the popup opens again later.
    await tester.pumpWidget(const SizedBox());
    await openPopup(tester, MeetingPrep())();
    await settleIo(tester);
    await tester.pumpAndSettle();
    expect(find.text('Khôi phục'), findsOneWidget);
    await tester.tap(find.text('Khôi phục'));
    await tester.pumpAndSettle();
    expect(find.text('Chốt giá'), findsOneWidget);
    // Done clears the draft.
    await tester.tap(find.text('Xong'));
    await tester.pumpAndSettle();
    await waitForDraft(tester, null);
  });

  testWidgets('people can be dragged into another order', (tester) async {
    final got = openPopup(tester, _sample());
    await got();
    await tester.tap(find.text('Thành phần'));
    await tester.pumpAndSettle();
    final handle = find.byIcon(Icons.drag_indicator).first;
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    final a = tester.getTopLeft(find.text('Nguyễn An')).dy;
    final b = tester.getTopLeft(find.text('Lê Hoa')).dy;
    expect(a, greaterThan(b));
  });

  group('mergePreps', () {
    String day(int d) => DateTime(2026, 12, d).toIso8601String();
    Map<String, dynamic> p(String id, int saved, {int? used, String? name}) => {
      'id': id,
      'name': name ?? id,
      'updatedAt': day(saved),
      if (used != null) 'usedAt': day(used),
    };
    List<Object?> ids(List l) => [for (final x in l) (x as Map)['id']];

    test('keeps both sides and the later version', () {
      final r = mergePreps(
        [p('a', 1, name: 'cu'), p('b', 2)],
        [p('a', 3, name: 'moi'), p('c', 1)],
      );
      expect(ids(r), ['a', 'b', 'c']);
      expect((r.first as Map)['name'], 'moi');
    });

    test('deleted on one side stays deleted unless changed since', () {
      final base = [p('a', 1), p('b', 1)];
      expect(ids(mergePreps([p('b', 1)], base, base: base)), ['b']);
      expect(ids(mergePreps([], [p('a', 2), p('b', 1)], base: base)), ['a']);
    });

    test('recorded on either phone counts as recorded', () {
      final r = mergePreps([p('a', 1)], [p('a', 1, used: 2)]);
      expect((r.single as Map)['usedAt'], day(2));
      // Set for a new time after that recording: coming up again.
      final again = mergePreps([p('a', 3)], [p('a', 1, used: 2)]);
      expect((again.single as Map)['usedAt'], isNull);
    });
  });
}
