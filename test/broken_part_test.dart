import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/screens/broken_part.dart';

void main() {
  testWidgets('a part that fails leaves the rest of the page in sight', (
    tester,
  ) async {
    final before = ErrorWidget.builder;
    ErrorWidget.builder = brokenPart;
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                const Text('above'),
                Builder(builder: (_) => throw StateError('broken')),
                const Text('below'),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isStateError);
      expect(find.text(t('part_broken')), findsOneWidget);
      expect(find.text('above'), findsOneWidget);
      expect(tester.getTopLeft(find.text('below')).dy, lessThan(200));
      // Also with nothing around it.
      await tester.pumpWidget(Builder(builder: (_) => throw StateError('x')));
      expect(tester.takeException(), isStateError);
      expect(find.text(t('part_broken')), findsOneWidget);
    } finally {
      ErrorWidget.builder = before;
    }
  });
}
