import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/screens/recording_host.dart';

/// Stands in for the recording screen: back hides it, like the real one.
class _FakeRecorder extends StatelessWidget {
  const _FakeRecorder();

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) RecordingHost.instance.hide();
    },
    child: Scaffold(
      body: Column(
        children: [
          const Text('RECORDER'),
          TextButton(
            onPressed: () => RecordingHost.instance.end('m1'),
            child: const Text('STOP'),
          ),
        ],
      ),
    ),
  );
}

void main() {
  setUp(() {
    RecordingFrame.screenForTest = (_) => const _FakeRecorder();
    RecordingHost.instance.attach();
  });
  tearDown(() => RecordingFrame.screenForTest = null);

  testWidgets('back keeps recording; the bar brings it back; stop ends it', (
    tester,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        builder: (context, child) => RecordingFrame(child: child!),
        home: const Scaffold(body: Text('HOME')),
      ),
    );
    // A page under the recording screen must not be closed by back.
    nav.currentState!.push(
      MaterialPageRoute(builder: (_) => const Scaffold(body: Text('PAGE'))),
    );
    await tester.pumpAndSettle();

    final host = RecordingHost.instance;
    String? result;
    host.start(null).then((id) => result = id);
    await tester.pumpAndSettle();
    expect(find.text('RECORDER'), findsOneWidget);
    expect(host.visible, isTrue);

    // System back: hides the recorder, the page underneath stays.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(host.active, isTrue);
    expect(host.visible, isFalse);
    expect(find.text('PAGE'), findsOneWidget);
    expect(find.text('Chạm để quay lại'), findsOneWidget);

    // Back now works on the app's own pages.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('HOME'), findsOneWidget);
    expect(host.active, isTrue);

    // The bar opens the same recording again.
    await tester.tap(find.text('Chạm để quay lại'));
    await tester.pumpAndSettle();
    expect(host.visible, isTrue);
    expect(find.text('RECORDER'), findsOneWidget);

    // Starting again while recording brings back the same one.
    host.hide();
    await tester.pumpAndSettle();
    host.start(null);
    await tester.pumpAndSettle();
    expect(host.visible, isTrue);

    await tester.tap(find.text('STOP'));
    await tester.pumpAndSettle();
    expect(host.active, isFalse);
    expect(result, 'm1');
    expect(find.text('Chạm để quay lại'), findsNothing);
    expect(find.text('HOME'), findsOneWidget);
  });
}
