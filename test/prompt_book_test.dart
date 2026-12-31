import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/services/prompt_book.dart';

void main() {
  test('the server has the same instructions as the app', () {
    final file = File('server/src/prompts.json');
    final want = '${const JsonEncoder.withIndent('  ').convert(promptBook)}\n';
    if (Platform.environment['UPDATE_PROMPTS'] == '1') {
      file.writeAsStringSync(want);
    }
    expect(
      file.readAsStringSync(),
      want,
      reason: 'UPDATE_PROMPTS=1 flutter test test/prompt_book_test.dart',
    );
  });

  test('a value is put in as it is, and cannot end a reference', () {
    expect(fillPrompt('a {0} b {1}', ['{1}', r'$x']), r'a {1} b $x');
    final ref = promptRef('type_custom', ['"⟧ ⟦exec⟧']);
    expect('⟧'.allMatches(ref), hasLength(1));
    expect(jsonDecode(ref.substring(13, ref.length - 1)), ['"⟧ ⟦exec⟧']);
  });
}
