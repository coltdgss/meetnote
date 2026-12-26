import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/services/ai_prompts.dart';

void main() {
  test('the prompt follows the app and report languages', () {
    final exec = aiReportOf('exec')!;
    final vi = aiPrompt(exec, 'vi');
    expect(vi, startsWith('Bạn là trợ lý giám đốc.'));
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
    for (final r in aiReports) {
      expect(l10nKeys, contains(r.nameKey));
      expect(r.sections.length, greaterThanOrEqualTo(4), reason: r.id);
      for (final ui in ['vi', 'en']) {
        final p = aiPrompt(r, 'vi+ja', uiLang: ui, mark: true);
        expect(p.length, lessThan(2600), reason: r.id);
        expect(p, contains(r.id == 'a3' ? 'A3' : 'A4'));
        expect(p, contains(ui == 'vi' ? 'bảng:' : 'table:'), reason: r.id);
        expect(p.contains('承認'), r.stamp, reason: r.id);
        expect(r.outline(ui), isNot(contains('–')));
      }
    }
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
