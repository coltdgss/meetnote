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
}
