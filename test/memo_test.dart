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
  'title': '新サイト制作計画（2026-12-18 会議）',
  'conclusion': 'まずトップページから着手。',
  'changes': [
    {'item': '範囲', 'before': '全ページ', 'after': 'トップのみ | 残りは次期'},
  ],
  'parties': [
    {'group': '社内', 'name': 'デザインチーム', 'role': '画面設計'},
  ],
  'abilities': [
    {'party': 'デザインチーム', 'can': '画面設計', 'cannot': 'コーディング'},
  ],
  'rules': [
    {'topic': '連絡', 'text': '週1回の定例'},
  ],
  'todo': [
    {'priority': 'high', 'task': '見積書を送る', 'owner': '営業', 'due': 'ASAP'},
    {'priority': 'low', 'task': '公開日の確認', 'owner': '全員', 'due': ''},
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
    expect(md, startsWith('# 新サイト制作計画'));
    expect(md, contains('**結論: まずトップページから着手。**'));
    expect(md, contains('## 0. 会議で変わったこと'));
    expect(md, contains('| 項目 | 以前 | 会議後 |'));
    // A pipe inside a cell must not split it.
    expect(md, contains('| 範囲 | 全ページ | トップのみ ／ 残りは次期 |'));
    expect(md, contains('## 1. 関係者と役割'));
    expect(md, contains('## 2. 関係者別の担当と制約'));
    expect(md, contains('- **連絡**: 週1回の定例'));
    expect(md, contains('| ☐ | 高 | 見積書を送る | 営業 | ASAP |'));
    expect(md, contains('| ☐ | 低 | 公開日の確認 | 全員 | — |'));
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
    expect(md, contains('## 4. Việc còn mở'));
    expect(md, contains('| ☑ | Trung bình | x | — | — |'));
  });

  test('Word file has real tables with a header row', () {
    final xml = _documentXml(
      markdownToDocx(memoMarkdown({..._memo, 'lang': 'ja'}), title: 'T'),
    );
    expect('<w:tbl>'.allMatches(xml).length, 4);
    expect(xml, contains('<w:tblHeader/>'));
    expect(xml, contains('見積書を送る'));
    // Print: every page has a footer with "page / pages"; rows do not
    // break across pages.
    final zip = ZipDecoder().decodeBytes(
      markdownToDocx('# T\n\n| a |\n|---|\n| 1 |', title: 'T', compact: true),
    );
    expect(
      utf8.decode(zip.findFile('word/footer1.xml')!.content as List<int>),
      contains('NUMPAGES'),
    );
    expect(xml, contains('<w:cantSplit/>'));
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
    expect(prev?.text, contains('見積書を送る'));
    expect(previousMemo(now, [now], tree), isNull);
  });
}
