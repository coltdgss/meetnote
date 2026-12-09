import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/edition.dart';
import 'package:meetnote/services/dictionary.dart';

void main() {
  test('tests run as the full edition unless MEETNOTE_PLAY is set', () {
    expect(isPlayEdition, const bool.fromEnvironment('MEETNOTE_PLAY'));
  });

  test('the Play edition has no dictionary', () async {
    if (!isPlayEdition) return;
    TestWidgetsFlutterBinding.ensureInitialized();
    expect(await Dictionary.instance.available, isFalse);
  });
}
