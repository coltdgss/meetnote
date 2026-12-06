import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/screens/widgets.dart';

Future<double> widthAt(WidgetTester tester, double screen) async {
  tester.view.physicalSize = Size(screen, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    const MaterialApp(
      home: Scaffold(
        body: Readable(child: SizedBox.expand(key: Key('c'))),
      ),
    ),
  );
  return tester.getSize(find.byKey(const Key('c'))).width;
}

void main() {
  testWidgets('phones keep the full width', (tester) async {
    expect(await widthAt(tester, 412), 412);
  });

  testWidgets('tablets and PC windows get a centred reading column', (
    tester,
  ) async {
    expect(await widthAt(tester, 1600), 960);
    final left = tester.getTopLeft(find.byKey(const Key('c'))).dx;
    expect(left, (1600 - 960) / 2);
  });
}
