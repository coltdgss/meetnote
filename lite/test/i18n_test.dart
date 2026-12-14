import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every text the app shows must exist in every display language, with the
/// same {placeholders}, and every language needs a guide.
void main() {
  final codes = ['vi', 'en', 'ja'];
  Map<String, String> load(String c) =>
      (jsonDecode(File('assets/i18n/$c.json').readAsStringSync()) as Map)
          .cast<String, String>();

  test('all keys used in lib/ exist in every language', () {
    final used = <String>{};
    final re = RegExp(r"""\bt\('([a-z0-9_.]+)'""");
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      for (final m in re.allMatches(f.readAsStringSync())) {
        used.add(m.group(1)!);
      }
    }
    // Pack names are looked up by id.
    for (final id in ['speaker', 'vi', 'dolphin', 'qwen']) {
      used.addAll(['pack.$id.title', 'pack.$id.about']);
    }
    for (final c in codes) {
      final missing = used.difference(load(c).keys.toSet());
      expect(missing, isEmpty, reason: '$c.json is missing $missing');
    }
  });

  test('languages have the same keys and placeholders', () {
    final vi = load('vi');
    final ph = RegExp(r'\{[a-z]+\}');
    Set<String> holes(String s) => ph.allMatches(s).map((m) => m[0]!).toSet();
    for (final c in codes.skip(1)) {
      final other = load(c);
      expect(other.keys.toSet(), vi.keys.toSet(), reason: c);
      for (final k in vi.keys) {
        expect(holes(other[k]!), holes(vi[k]!), reason: '$c: $k');
      }
    }
  });

  test('every display language has a guide', () {
    for (final c in codes) {
      expect(File('assets/guide/$c.md').existsSync(), isTrue, reason: c);
    }
  });
}
