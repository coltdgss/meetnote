import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/services/ai_prompt_texts.dart';
import 'package:meetnote/services/ai_prompts.dart';

void main() {
  test('the prompt follows the app and report languages', () {
    final exec = aiReportOf('exec')!;
    final vi = aiPrompt(exec, 'vi');
    expect(vi, startsWith('Bạn là người phân tích cuộc họp.'));
    expect(vi, contains('Ngôn ngữ báo cáo: tiếng Việt.'));
    expect(aiPrompt(exec, 'ja'), contains('Ngôn ngữ báo cáo: 日本語.'));
    expect(aiPrompt(exec, 'meeting'), contains('ngôn ngữ chính'));
    expect(
      aiPrompt(exec, 'ja', uiLang: 'en'),
      contains('Report language: Japanese.'),
    );
  });

  test('every report is short, printable, named and in a filled group', () {
    expect({for (final r in aiReports) r.id}.length, aiReports.length);
    expect({for (final r in aiReports) r.group}, AiGroup.values.toSet());
    const tables = {
      'vi': 'bảng:',
      'en': 'table:',
      'ja': '表：',
      'ko': '표:',
      'zh': '表格：',
      'de': 'Tabelle:',
      'es': 'tabla:',
      'pt': 'tabela:',
    };
    for (final r in aiReports) {
      expect(l10nKeys, contains(r.nameKey));
      expect(r.sections.length, greaterThanOrEqualTo(4), reason: r.id);
      for (final ui in languageCodes) {
        final p = aiPrompt(r, 'vi+ja', uiLang: ui, mark: true);
        // The two that ask for detail say more.
        final long = const {'exec', 'facts'}.contains(r.id);
        expect(p.length, lessThan(long ? 3600 : 2600), reason: '$ui ${r.id}');
        expect(p, contains(r.id == 'a3' ? 'A3' : 'A4'));
        expect(p, contains(tables[ui]!), reason: '$ui ${r.id}');
        expect(p, isNot(matches(RegExp(r'\{\w+\}'))), reason: '$ui ${r.id}');
        expect(p.contains('承認'), r.stamp, reason: r.id);
        expect(r.outline(ui), isNot(contains('–')));
      }
    }
  });

  test('every interface language has every report, part for part', () {
    expect({'vi', 'en', ...promptTexts.keys}, languageCodes.toSet());
    for (final MapEntry(key: ui, value: texts) in promptTexts.entries) {
      expect(texts.reports.keys, unorderedEquals(aiReports.map((r) => r.id)));
      for (final r in aiReports) {
        final x = r.textsIn(ui)!;
        final why = '$ui ${r.id}';
        expect(x.sections.length, r.sections.length, reason: why);
        expect(x.rule == null, r.rule == null, reason: why);
        expect(x.page == null, r.page == null, reason: why);
        for (final (i, s) in x.sections.indexed) {
          // As many columns as the English one.
          expect(
            '|'.allMatches(s).length,
            '|'.allMatches(r.sections[i].$2).length,
            reason: '$why: $s',
          );
        }
      }
    }
  });

  test('an edited prompt follows the report language in every language', () {
    final r = aiReportOf('minutes')!;
    for (final ui in languageCodes) {
      final kept = packPrompt(
        aiPrompt(r, 'ja', uiLang: ui, mark: true),
        'ja',
        uiLang: ui,
      );
      expect(kept, allOf(contains('{lang}'), contains('{mark}')), reason: ui);
      for (final out in ['ko', 'ja+en', 'both', 'meeting']) {
        expect(
          unpackPrompt(kept, out, uiLang: ui, mark: true),
          aiPrompt(r, out, uiLang: ui, mark: true),
          reason: '$ui $out',
        );
      }
    }
    final own = aiReportOf('custom', customTemplate: 'A {role} B')!;
    expect(aiPrompt(own, 'ja', uiLang: 'ja'), contains('A {role} B'));
  });

  test('the prompt asks for the MeetNote mark only when it is on', () {
    final r = aiReports.first;
    expect(aiPrompt(r, 'vi', mark: true), contains('MeetNote'));
    expect(aiPrompt(r, 'vi'), isNot(contains('MeetNote')));
  });

  test('the user template becomes a report; recent ones come first', () {
    expect(aiReportOf('custom'), isNull);
    expect(
      aiPrompt(aiReportOf('custom', customTemplate: 'Theo tiến độ')!, 'vi'),
      contains('Theo tiến độ'),
    );
    expect(aiReportOf('gone'), isNull);
    expect(rememberReport('a,b,c,d', 'c'), 'c,a,b,d');
    expect(rememberReport('a,b,c,d', 'e'), 'e,a,b,c');
  });
}
