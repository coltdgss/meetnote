import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/services/term_pairs.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a deleted project hands its glossary to its parent', () async {
    SharedPreferences.setMockInitialValues({});
    await Settings.instance.load();
    TermPair pair(String vi, String ja, String? p) =>
        TermPair(words: {'vi': vi, 'ja': ja}, project: p);
    await savePairs([
      pair('đơn hàng', '注文', 'cha'),
      pair('đơn hàng', '発注', 'con'),
      pair('báo giá', '見積', 'con'),
      pair('hợp đồng', '契約', null),
    ]);
    await movePairs('con', 'cha');
    expect(
      [for (final p in savedPairs()) (p['ja'], p.project)],
      [('注文', 'cha'), ('契約', null), ('見積', 'cha')],
    );
    await movePairs('cha', null);
    expect(savedPairs().every((p) => p.project == null), isTrue);
    expect(savedPairs(), hasLength(3));
  });
}
