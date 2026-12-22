import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/services/prompts.dart';

void main() {
  test('the chat-app prompt asks for the same analysis with citations', () {
    final p = chatAppAnalysisPrompt('ja');
    expect(p, contains('Write the report in Japanese.'));
    expect(p, contains('[#N]'));
    expect(p, contains('Logic evaluation'));
    expect(p, contains('Timeline'));
    expect(chatAppAnalysisPrompt('vi'), contains('Vietnamese'));
  });

  test('the report prompt follows the app and report languages', () {
    final vi = execReportPrompt('vi');
    expect(vi, startsWith('Bạn là trợ lý giám đốc.'));
    expect(vi, contains('Ngôn ngữ báo cáo: tiếng Việt.'));
    expect(vi, contains('A4'));
    expect(execReportPrompt('ja'), contains('Ngôn ngữ báo cáo: 日本語.'));
    expect(execReportPrompt('meeting'), contains('ngôn ngữ chính'));
    expect(
      execReportPrompt('ja', uiLang: 'en'),
      contains('Report language: Japanese.'),
    );
    for (final p in [vi, execReportPrompt('en', uiLang: 'en')]) {
      expect(p.length, lessThan(2000));
    }
  });
}
