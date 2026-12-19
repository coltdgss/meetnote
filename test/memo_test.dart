import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/projects.dart';
import 'package:meetnote/services/docx.dart';
import 'package:meetnote/services/llm.dart';
import 'package:meetnote/services/memo.dart';

class _Fake extends Analyzer {
  final calls = <Map<String, Object?>>[];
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
    calls.add({'system': system, 'user': user, 'task': task});
    return Map<String, dynamic>.from(_memo);
  }
}

const _memo = {
  'title': 'A × B 協業スキーム（2026-12-18 MTG反映版）',
  'conclusion': '越境はAとBの直接連携で開始。',
  'changes': [
    {'item': '座組の範囲', 'before': '4社協業', 'after': '当面は3社 | 1社は切り離し'},
  ],
  'parties': [
    {'group': '日本側', 'name': '株式会社A', 'role': '求人開拓'},
  ],
  'abilities': [
    {'party': 'A', 'can': '有料職業紹介', 'cannot': '求職者手数料の徴収'},
  ],
  'rules': [
    {'topic': '日本語レベル', 'text': 'N2以上が目安'},
  ],
  'todo': [
    {'priority': 'high', 'task': '契約原本へ押印', 'owner': 'A', 'due': 'ASAP'},
    {'priority': 'low', 'task': '訪問日程', 'owner': '双方', 'due': ''},
  ],
};

Meeting _meeting(String id, DateTime at) => Meeting(
  id: id,
  title: 'MTG',
  createdAt: at,
  audioFile: 'a.m4a',
  segments: [Segment(speaker: 'A', text: 'こんにちは', start: 0, end: 2)],
);

String _documentXml(List<int> docx) => utf8.decode(
  ZipDecoder().decodeBytes(docx).findFile('word/document.xml')!.content
      as List<int>,
);

void main() {
  test('memo Markdown has the five sections with tables', () {
    final md = memoMarkdown({..._memo, 'lang': 'ja'});
    expect(md, startsWith('# A × B 協業スキーム'));
    expect(md, contains('**結論: 越境はAとBの直接連携で開始。**'));
    expect(md, contains('## 0. MTGで変わったこと'));
    expect(md, contains('| 項目 | 旧版の記載 | MTG後の整理 |'));
    // A pipe inside a cell must not split it.
    expect(md, contains('| 座組の範囲 | 4社協業 | 当面は3社 ／ 1社は切り離し |'));
    expect(md, contains('## 1. 相関図'));
    expect(md, contains('## 2. できること／できないこと'));
    expect(md, contains('- **日本語レベル**: N2以上が目安'));
    expect(md, contains('| ☐ | 高 | 契約原本へ押印 | A | ASAP |'));
    expect(md, contains('| ☐ | 低 | 訪問日程 | 双方 | — |'));
  });

  test('empty sections are left out; Vietnamese headings', () {
    final md = memoMarkdown({
      'title': 'T',
      'conclusion': '',
      'changes': [],
      'parties': [],
      'abilities': [],
      'rules': [],
      'todo': [
        {
          'priority': 'medium',
          'task': 'x',
          'owner': '',
          'due': '',
          'done': true,
        },
      ],
      'lang': 'vi',
    });
    expect(md, isNot(contains('## 0.')));
    expect(md, contains('## 4. Việc chưa xong'));
    expect(md, contains('| ☑ | Trung bình | x | — | — |'));
  });

  test('Word file has real tables with a header row', () {
    final xml = _documentXml(
      markdownToDocx(memoMarkdown({..._memo, 'lang': 'ja'}), title: 'T'),
    );
    expect('<w:tbl>'.allMatches(xml).length, 4);
    expect(xml, contains('<w:tblHeader/>'));
    expect(xml, contains('契約原本へ押印'));
    // The "|---|" separator row is not a table row.
    expect(xml, isNot(contains('---')));
  });

  test('previous version text is read from a Word file', () {
    final docx = markdownToDocx('# Old\n\n| a | b |\n|---|---|\n| 1 | 2 |');
    final text = previousVersionText(docx, 'old.docx');
    expect(text, contains('Old'));
    expect(text, contains('1 | 2'));
    expect(previousVersionText(utf8.encode(' hi '), 'x.txt'), 'hi');
    expect(previousVersionText([1, 2, 3], 'broken.docx'), '');
  });

  test('makeMemo sends the transcript and the previous version', () async {
    final ai = _Fake();
    final m = _meeting('m1', DateTime(2026, 12, 18));
    final r = await makeMemo(
      ai,
      m,
      outputLang: 'ja',
      chain: const ['claude'],
      previous: 'OLD VERSION',
    );
    expect(r['title'], _memo['title']);
    expect(r['lang'], 'ja');
    expect(r['fromPrevious'], true);
    expect(ai.calls.single['user'], contains('こんにちは'));
    expect(ai.calls.single['task'], contains('OLD VERSION'));
    expect(ai.calls.single['system'], contains('PREVIOUS VERSION'));
  });

  test('previous memo comes from an earlier meeting of the same project', () {
    final old = _meeting('old', DateTime(2026, 12, 1))
      ..analysis = {
        'memo': {..._memo, 'lang': 'ja'},
      };
    final other = _meeting('other', DateTime(2026, 12, 2))
      ..analysis = {
        'memo': {..._memo, 'title': 'other project'},
      };
    final now = _meeting('now', DateTime(2026, 12, 18));
    final tree = ProjectTree(
      projects: {
        'p': Project(id: 'p', name: 'P', updatedAt: DateTime(2026)),
        'q': Project(id: 'q', name: 'Q', updatedAt: DateTime(2026)),
      },
      assign: {
        'old': Assignment('p', DateTime(2026)),
        'other': Assignment('q', DateTime(2026)),
        'now': Assignment('p', DateTime(2026)),
      },
    );
    final prev = previousMemo(now, [old, other, now], tree);
    expect(prev?.meeting.id, 'old');
    expect(prev?.text, contains('契約原本へ押印'));
    expect(previousMemo(now, [now], tree), isNull);
  });
}
