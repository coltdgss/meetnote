import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/export.dart';
import 'package:meetnote/services/llm.dart';
import 'package:meetnote/services/translate.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Translates by tagging each text, and records what it was sent.
class _Fake extends Analyzer {
  final sent = <List>[];
  @override
  Future<Map<String, dynamic>> requestJson({
    required String system,
    required String user,
    required Map<String, dynamic> schema,
    required String hint,
    String mode = 'deep',
    String? task,
    int? maxTokens,
  }) async {
    final items = jsonDecode(user) as List;
    sent.add(items);
    return {
      'items': [for (final x in items) 'JA:$x'],
    };
  }
}

Meeting _m() => Meeting(
  id: 'x',
  title: 'T',
  createdAt: DateTime(2026, 12, 20),
  audioFile: 'a',
  outputLang: 'vi',
  segments: [Segment(speaker: 'A', text: 'Lan gửi báo giá', start: 0, end: 1)],
  analysis: {
    'summary': 'Tóm tắt cuộc họp',
    'report_lang': 'vi',
    'decisions': [
      {
        'text': 'Làm trang chủ trước',
        'seg': 1,
        'quote': 'Lan gửi báo giá',
        'status': 'final',
      },
    ],
    'action_items': [
      {
        'task': 'Gửi báo giá',
        'owner': 'Lan',
        'due': '15/12',
        'seg': 1,
        'quote': 'Lan gửi báo giá',
      },
    ],
    'logic': {'score': 7, 'overall': 'Hợp lý'},
    'memo': {'title': 'Biên bản'},
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
    await Settings.instance.load();
  });

  test('report is translated in place; quotes, names, choices stay', () async {
    final m = _m();
    final ai = _Fake();
    final a = await reportIn(ai, m, 'ja', from: 'vi');
    expect(a['summary'], 'JA:Tóm tắt cuộc họp');
    final d = (a['decisions'] as List).first as Map;
    expect(d['text'], 'JA:Làm trang chủ trước');
    expect(d['quote'], 'Lan gửi báo giá');
    expect(d['status'], 'final');
    expect(d['seg'], 1);
    final ai1 = (a['action_items'] as List).first as Map;
    expect(ai1['owner'], 'Lan');
    expect(ai1['due'], '15/12'); // no letters: not sent
    expect((a['logic'] as Map)['score'], 7);
    expect(a['report_lang'], 'ja');
    // The memo is not part of the report translation.
    expect(a.containsKey('memo'), isFalse);
    expect(ai.sent.single, isNot(contains('Biên bản')));
    // Headings of the exported file follow the translation.
    final view = Meeting.fromJson(m.toJson())..analysis = a;
    expect(meetingMarkdown(view), contains('## 要約'));
    // Asked again: reused, no new request.
    await reportIn(ai, m, 'ja', from: 'vi');
    expect(ai.sent.length, 1);
    // The original report is untouched.
    expect(m.analysis!['summary'], 'Tóm tắt cuộc họp');
  });

  test('editing the report makes its translation old', () async {
    final m = _m();
    final ai = _Fake();
    await reportIn(ai, m, 'ja', from: 'vi');
    expect(savedTranslation(m, 'ja'), isNotNull);
    m.analysis!['summary'] = 'Tóm tắt đã sửa';
    expect(savedTranslation(m, 'ja'), isNull);
    final a = await reportIn(ai, m, 'ja', from: 'vi');
    expect(a['summary'], 'JA:Tóm tắt đã sửa');
    expect(ai.sent.length, 2);
  });

  test(
    'a wrong number of translations fails instead of mixing texts',
    () async {
      final m = _m();
      final bad = _Short();
      expect(() => reportIn(bad, m, 'en', from: 'vi'), throwsFormatException);
    },
  );

  test('memo translation keeps people, priorities and dates', () async {
    final memo = {
      'lang': 'vi',
      'title': 'Biên bản họp',
      'info': {'date': '2026-12-18 10:00 (45:00)', 'place': 'Văn phòng'},
      'todo': [
        {'task': 'Gửi báo giá', 'owner': 'Lan', 'priority': 'high', 'seg': 1},
      ],
    };
    final out = await translateMemo(_Fake(), memo, 'ja');
    expect(out['lang'], 'ja');
    expect(out['title'], 'JA:Biên bản họp');
    expect((out['info'] as Map)['date'], '2026-12-18 10:00 (45:00)');
    expect((out['info'] as Map)['place'], 'JA:Văn phòng');
    final todo = (out['todo'] as List).first as Map;
    expect(todo['owner'], 'Lan');
    expect(todo['priority'], 'high');
    expect(todo['task'], 'JA:Gửi báo giá');
  });
}

class _Short extends _Fake {
  @override
  Future<Map<String, dynamic>> requestJson({
    required String system,
    required String user,
    required Map<String, dynamic> schema,
    required String hint,
    String mode = 'deep',
    String? task,
    int? maxTokens,
  }) async => {
    'items': ['x'],
  };
}
