import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/projects.dart';
import 'package:meetnote/screens/memory_card.dart';
import 'package:meetnote/screens/quick_confirm.dart';
import 'package:meetnote/services/confirm.dart';
import 'package:meetnote/services/follow_up.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/people.dart';
import 'package:meetnote/services/pipeline.dart';
import 'package:meetnote/services/project_memory.dart';
import 'package:meetnote/services/prompts.dart';
import 'package:meetnote/services/verify.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _now = DateTime(2026, 12, 20, 9);

Meeting _m(
  String id,
  int day, {
  String title = '',
  Map<String, String> names = const {},
  List<String> terms = const [],
  Map<String, dynamic>? analysis,
  List<Segment>? segments,
}) => Meeting(
  id: id,
  title: title,
  createdAt: DateTime(2026, 12, day, 9),
  audioFile: 'a.wav',
  status: MeetingStatus.done,
  speakerNames: {...names},
  terms: [...terms],
  analysis: analysis,
  segments: segments,
);

Map<String, dynamic> _todo(String task, {bool done = false}) => {
  'task': task,
  'owner': '',
  'due': '',
  if (done) 'done': true,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // One folder for all: the people store finds its own only once.
  final dir = Directory.systemTemp.createTempSync('mem');
  tearDownAll(() => dir.deleteSync(recursive: true));

  setUp(() async {
    SharedPreferences.setMockInitialValues({'uiLang': 'vi'});
    final ms =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    ms.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (c) async => dir.path,
    );
    ms.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (c) async => null,
    );
    final s = Settings.instance;
    s
      ..knownPeople = []
      ..learnedTerms = []
      ..learnedFixes = {}
      ..voiceMatch = true
      ..glossary = '';
    await s.load();
    MeetingStore.instance.useRoot(Directory('${dir.path}/meetings'));
    ProjectStore.instance.dirOverride = dir;
    final old = File('${dir.path}/${ProjectStore.fileName}');
    if (old.existsSync()) old.deleteSync();
    await ProjectStore.instance.load(force: true);
    PeopleStore.instance.people = [];
  });

  group('memory', () {
    test('usual people first; terms without people', () {
      final mem = ProjectMemory.of([
        _m('1', 1, names: {'A': 'Lan', 'B': 'Khách lạ'}, terms: ['PLX']),
        _m('2', 8, names: {'A': 'lan', 'B': 'Nam'}, terms: ['PLX', 'Nam']),
        _m('3', 15, names: {'A': 'Lan', 'B': 'Nam'}, terms: ['Kaizen']),
      ], now: _now);
      expect(mem.people.first.name.toLowerCase(), 'lan');
      expect(usualPeople(mem).map((x) => x.toLowerCase()), ['lan', 'nam']);
      expect(mem.terms, containsAll(['PLX', 'Kaizen']));
      expect(mem.terms, isNot(contains('Nam')));
    });

    test('a to-do stays open until a later meeting or a tick closes it', () {
      final first = _m('1', 1, analysis: {
        'action_items': [_todo('Gửi báo giá'), _todo('Đặt phòng')],
      });
      final second = _m('2', 8, analysis: {
        'follow_up': [
          {'kind': 'todo', 'text': 'Gửi báo giá', 'status': 'done'},
          {'kind': 'todo', 'text': 'Đặt phòng', 'status': 'not_mentioned'},
        ],
        'action_items': [_todo('Ký hợp đồng')],
      });
      List<String> open() => [
        for (final x in ProjectMemory.of([first, second], now: _now).openTodos)
          x.text,
      ];
      expect(open(), unorderedEquals(['Đặt phòng', 'Ký hợp đồng']));
      expect(markTodo(first, 'đặt phòng', true), isTrue);
      expect(open(), ['Ký hợp đồng']);
    });

    test('a weekly task given again is open again', () {
      final mem = ProjectMemory.of([
        _m('1', 1, analysis: {
          'action_items': [_todo('Gửi báo cáo tuần', done: true)],
        }),
        _m('2', 8, analysis: {
          'action_items': [_todo('Gửi báo cáo tuần')],
        }),
      ], now: _now);
      expect(mem.openTodos.single.meetingId, '2');
    });

    test('only the same project, or the same recurring meeting', () async {
      final p = (await ProjectStore.instance.create('A'))!;
      final all = [
        _m('1', 1, title: 'Giao ban'),
        _m('2', 2, title: 'Khác'),
        _m('3', 3, title: 'Giao ban'),
      ];
      final tree = ProjectStore.instance.tree;
      List<String> ids(Meeting m) => [
        for (final x in earlierInSeries(m, all, tree)) x.id,
      ];
      expect(ids(all[2]), ['1']);
      expect(ids(_m('9', 9, title: '# Họp 9/12')), isEmpty);
      await ProjectStore.instance.assign(['2', '3'], p.id);
      expect(ids(all[2]), ['2']);
    });

    test('many names do not push the terms out', () {
      final s = Settings.instance
        ..knownPeople = [for (var i = 0; i < 100; i++) 'Người $i']
        ..learnedTerms = [for (var i = 0; i < 100; i++) 'Từ $i'];
      final mem = ProjectMemory.of([
        _m('1', 1, names: {'A': 'Lan'}, terms: ['PLX']),
      ], now: _now);
      final out = hearingTerms(s, _m('2', 2), mem);
      expect(out, hasLength(100));
      expect(out.take(2), ['Lan', 'PLX']);
      expect(out.where((x) => x.startsWith('Từ')), hasLength(greaterThan(40)));
    });

    test('roles and the earlier meeting reach the report', () {
      final m = _m('2', 2, names: {'A': 'Lan'});
      final mem = ProjectMemory.of([
        _m('1', 1, title: 'Lần 1', terms: ['PLX'], analysis: {}),
      ], now: _now);
      final text = transcriptForPrompt(
        m,
        earlier: mem.promptNote(),
        people: peopleNote(m, [
          Person(id: '1', name: 'Lan', note: 'Giám đốc ABC'),
          Person(id: '2', name: 'Vắng', note: 'x'),
        ]),
      );
      expect(text, contains('Lan (Giám đốc ABC)'));
      expect(text, isNot(contains('Vắng')));
      expect(text, contains('"Lần 1", 2026-12-01'));
      expect(text.indexOf('EARLIER'), lessThan(text.indexOf('Meeting recorded')));
    });
  });

  group('follow-up', () {
    const items = [
      EarlierItem(kind: 'todo', text: 'Gửi báo giá', meetingId: '1'),
      EarlierItem(kind: 'todo', text: 'Đặt phòng', meetingId: '1'),
      EarlierItem(kind: 'decision', text: 'Giá 500', meetingId: '1'),
    ];
    final segs = [
      Segment(
        speaker: 'A',
        text: 'Báo giá em gửi hôm qua rồi ạ',
        start: 4,
        end: 8,
      ),
    ];

    test('done needs a line that says so; every item gets an entry', () {
      final r = followUpEntries(
        [
          {
            'item': 1,
            'status': 'done',
            'note': 'Đã gửi',
            'seg': 1,
            'quote': 'Báo giá em gửi hôm qua rồi',
          },
          {'item': 2, 'status': 'done', 'note': '', 'seg': 1, 'quote': 'bịa ra'},
          {'item': 7, 'status': 'done', 'note': '', 'seg': 0, 'quote': ''},
        ],
        items,
        segs,
      );
      expect(r.map((e) => e['status']), ['done', 'open', 'not_mentioned']);
      final v = verifyAnalysis({'follow_up': r}, segs);
      expect(((v['follow_up'] as List).first as Map)['time'], '0:04');
      // A decision nobody mentioned still stands: not worth a line.
      expect(followUpShown(v), hasLength(2));
    });

    test('a tick by the user stays when the report is written again', () {
      final r = followUpEntries(null, items, segs, before: [
        {'kind': 'todo', 'text': 'Đặt phòng', 'status': 'done', 'by': 'user'},
      ]);
      expect(r[1]['status'], 'done');
    });
  });

  test('the report looks back at the project, in one extra request', () async {
    SharedPreferences.setMockInitialValues({
      'uiLang': 'vi',
      'plan': 'paid',
      'llmProvider': 'claude',
      'voiceMatch': false,
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (c) async =>
              c.method == 'read' &&
                  '${(c.arguments as Map)['key']}'.contains('anthropic')
              ? 'k'
              : null,
        );
    await Settings.instance.load();
    final sent = <String>[];
    httpClient = MockClient((r) async {
      sent.add(r.body);
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'stop_reason': 'end_turn',
            'content': [
              {
                'type': 'text',
                'text': jsonEncode({
                  'summary': 'Tóm tắt',
                  'action_items': [_todo('Ký hợp đồng')],
                  'follow_up': [
                    {
                      'item': 1,
                      'status': 'done',
                      'note': 'Đã gửi',
                      'seg': 1,
                      'quote': 'Báo giá em gửi hôm qua rồi',
                    },
                  ],
                }),
              },
            ],
          }),
        ),
        200,
      );
    });
    final p = (await ProjectStore.instance.create('A'))!;
    final store = MeetingStore.instance;
    await store.save(
      _m('p1', 1, title: 'Lần 1', terms: ['PLX'], analysis: {
        'action_items': [_todo('Gửi báo giá')],
      }),
    );
    final segs = [
      Segment(
        speaker: 'A',
        text: 'Báo giá em gửi hôm qua rồi ạ',
        start: 0,
        end: 6,
      ),
    ];
    await store.save(_m('p2', 8, title: 'Lần 2', segments: segs));
    await store.save(_m('p3', 9, title: 'Riêng', segments: segs));
    await ProjectStore.instance.assign(['p1', 'p2'], p.id);

    await Pipeline.instance.process('p2', transcribe: false);
    final m = (await store.load('p2'))!;
    expect(m.error, isNull);
    final f = (m.analysis!['follow_up'] as List).single as Map;
    expect((f['text'], f['status'], f['time']), ('Gửi báo giá', 'done', '0:00'));
    expect(sent.where((b) => b.contains('ITEMS OF EARLIER')), hasLength(1));
    final withIt = sent.length;
    expect(sent.first, contains('EARLIER MEETING'));

    // Not in the project: nothing is mixed in, and nothing extra is asked.
    sent.clear();
    await Pipeline.instance.process('p3', transcribe: false);
    expect(sent, hasLength(withIt - 1));
    expect(sent.join(), isNot(contains('EARLIER MEETING')));
    expect((await store.load('p3'))!.analysis!['follow_up'], isNull);
  });

  group('quick questions', () {
    Meeting fresh() => Meeting(
      id: 'n',
      title: 'Họp',
      createdAt: _now,
      audioFile: 'a.wav',
      status: MeetingStatus.done,
      toConfirm: true,
      terms: ['Kaizen', 'PLX'],
      speakerGuesses: {'A': 'Lan'},
      speakerPrints: {
        'A': [1, 0],
        'B': [0, 1],
      },
      doubts: [
        Doubt(line: 0, kind: 'sound', text: 'pê lờ ích', hint: 'PLX'),
        Doubt(line: 0, kind: 'unsure', text: 'x'),
      ],
      segments: [
        Segment(speaker: 'A', text: 'Hàng pê lờ ích về rồi', start: 0, end: 9),
        Segment(speaker: 'B', text: 'Vâng, để em kiểm tra', start: 9, end: 16),
        Segment(speaker: 'C', text: 'Ừ', start: 16, end: 17),
      ],
    );

    test('asks only what matters', () async {
      final p = (await ProjectStore.instance.create('Kho'))!;
      final other = _m('1', 1, names: {'A': 'Nam'}, terms: ['PLX']);
      await ProjectStore.instance.create('An');
      await ProjectStore.instance.assign(['1'], p.id);
      final q = confirmQuestions(
        fresh(),
        others: [other],
        tree: ProjectStore.instance.tree,
      );
      expect(q.map((x) => x.id), [
        'project',
        'speaker_A',
        'speaker_B',
        'word_pê lờ ích',
        'terms',
      ]);
      // The project that shares a term comes first.
      expect((q.first as ProjectQuestion).options.first, p.id);
      expect((q.last as TermsQuestion).terms, ['Kaizen']);
    });

    test('the flag survives saving', () {
      expect(Meeting.fromJson(fresh().toJson()).toConfirm, isTrue);
      expect(Meeting.fromJson(_m('1', 1).toJson()).toConfirm, isFalse);
    });

    testWidgets('taps only: names, a word, voices; then it is all in place', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final m = fresh();
      final others = [_m('1', 1, names: {'A': 'Nam'})];
      final questions = confirmQuestions(
        m,
        others: others,
        tree: ProjectStore.instance.tree,
      );
      final answers = ConfirmAnswers();
      bool? finished;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => finished = await showModalBottomSheet<bool>(
                context: context,
                isScrollControlled: true,
                builder: (_) => QuickConfirmSheet(
                  meeting: m,
                  questions: questions,
                  answers: answers,
                  others: others,
                  memory: ProjectMemory.of(others, now: _now),
                  voiceReady: true,
                ),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      );
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
      }

      await tap(find.text('go'));
      expect(find.text(t('confirm_who')), findsOneWidget);
      await tap(find.text('Lan'));
      // Going back changes the answer; nothing was applied yet.
      await tap(find.byIcon(Icons.arrow_back));
      expect(m.speakerNames, isEmpty);
      await tap(find.text('Lan'));
      await tap(find.text('Nam'));
      await tap(find.text('PLX'));
      await tap(find.text(t('confirm_right')));
      expect(find.text(t('confirm_voice')), findsOneWidget);
      // Nobody's voice is kept unless the agreement is tapped.
      expect(answers.voices, isEmpty);
      await tap(find.widgetWithText(FilterChip, 'Nam'));
      await tap(find.byKey(const ValueKey('confirm_voice_ok')));
      expect(finished, isTrue);
      expect(answers.names, {'A': 'Lan', 'B': 'Nam'});
      expect(answers.voices, {'A'});

      final r = await tester.runAsync(
        () => applyAnswers(m, answers, note: 'Họp'),
      );
      expect((r!.names, r.words, r.voices), (2, 1, 1));
      expect(m.speakerNames, {'A': 'Lan', 'B': 'Nam'});
      expect(m.segments.first.text, 'Hàng PLX về rồi');
      expect(m.doubts.map((d) => d.kind), ['unsure']);
      expect(Settings.instance.learnedFixes, {'pê lờ ích': 'PLX'});
      expect(Settings.instance.knownPeople, containsAll(['Lan', 'Nam']));
      expect(PeopleStore.instance.people.single.name, 'Lan');
      expect(tester.takeException(), isNull);
    });

    test('two voices given one name become one speaker', () async {
      final m = fresh();
      final a = ConfirmAnswers()
        ..names.addAll({'A': 'Lan', 'B': 'Lan'})
        ..voices.add('B');
      final r = await applyAnswers(m, a, note: '');
      expect(m.segments.map((s) => s.speaker), ['A', 'A', 'C']);
      expect(m.speakerNames, {'A': 'Lan'});
      expect(r.voices, 1);
    });
  });

  testWidgets('before recording: people and to-dos are one tap each', (
    tester,
  ) async {
    final mem = ProjectMemory.of([
      _m('1', 8, names: {'A': 'Lan', 'B': 'Nam'}, analysis: {
        'action_items': [_todo('Gửi báo giá')],
      }),
    ], now: _now);
    List<String>? people;
    (String, bool)? done;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MemoryCard(
            memory: mem,
            onPeople: (v) => people = v,
            onDone: (x, v) async => done = (x.text, v),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Nam'));
    await tester.tap(find.text('Gửi báo giá'));
    await tester.pumpAndSettle();
    expect(people, ['Lan']);
    expect(done, ('Gửi báo giá', true));
  });
}
