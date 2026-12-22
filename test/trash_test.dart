import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/trash_screen.dart';
import 'package:meetnote/services/sync.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final store = MeetingStore.instance;
  late Directory docs;
  late Directory root;

  Future<void> add(String id) async {
    await store.save(
      Meeting(
        id: id,
        title: 'Họp $id',
        createdAt: DateTime(2026, 12, 1),
        audioFile: 'audio.wav',
        status: MeetingStatus.done,
      ),
    );
    await File('${root.path}/$id/audio.wav').writeAsString('tiếng $id');
  }

  setUp(() async {
    docs = Directory.systemTemp.createTempSync('mn_trash');
    root = Directory('${docs.path}/meetings');
    store.useRoot(root);
    SharedPreferences.setMockInitialValues({'uiLang': 'vi'});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => docs.path,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });
  tearDown(() => docs.deleteSync(recursive: true));

  test('a trashed meeting comes back whole and can be saved again', () async {
    await add('a');
    await store.trash('a');
    expect(await store.list(), isEmpty);
    final e = (await store.trashed()).single;
    expect([e.meeting!.title, e.hasAudio, e.bySync], ['Họp a', true, false]);
    expect(e.daysLeft(DateTime.now()), trashDays);
    // Neither synced nor in a backup.
    expect((await scanBackupFiles(docs, busy: {})).keys, isEmpty);

    // A pipeline still running must not write it back.
    await store.save(e.meeting!);
    expect(await store.list(), isEmpty);

    // Looking for it leaves an empty folder behind.
    expect(await store.load('a'), isNull);
    expect(await store.restoreFromTrash('a'), isTrue);
    final m = (await store.list()).single;
    expect(await File(await store.audioPath(m)).readAsString(), 'tiếng a');
    expect(File('${root.path}/a/trash.json').existsSync(), isFalse);
    expect(await store.trashed(), isEmpty);
    m.title = 'Tên mới';
    await store.save(m);
    expect((await store.load('a'))!.title, 'Tên mới');
  });

  test('removed for good after 30 days, not before', () async {
    await add('old');
    await add('new');
    final now = DateTime.now();
    await store.trash('old', at: now.subtract(const Duration(days: 30)));
    await store.trash('new', at: now.subtract(const Duration(days: 29)));
    await store.tidyTrash();
    final left = await store.trashed();
    expect(left.single.id, 'new');
    expect(left.single.daysLeft(now), 1);
  });

  test('without a readable date the 30 days start now', () async {
    await add('b');
    await store.trash('b');
    await File('${root.path}/.trash/b/trash.json').writeAsString('{');
    await store.tidyTrash();
    expect((await store.trashed()).single.daysLeft(DateTime.now()), trashDays);
  });

  test('back in the list by a sync: takes its recording along', () async {
    await add('c');
    await store.trash('c');
    store.restored('c');
    await add('c');
    await File('${root.path}/c/audio.wav').delete();
    expect(await store.trashed(), isEmpty);
    await store.tidyTrash();
    expect(await store.trashedIds(), isEmpty);
    expect(File('${root.path}/c/audio.wav').existsSync(), isTrue);
  });

  testWidgets('the trash screen restores and deletes', (tester) async {
    Future<void> settle() async {
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await Settings.instance.load();
      await add('x');
      await add('y');
      await store.trash('x');
      await store.trash('y');
      await tester.pumpWidget(const MaterialApp(home: TrashScreen()));
    });
    await tester.pump();
    await settle();
    expect(find.text('Họp x'), findsOneWidget);
    expect(find.text('Họp y'), findsOneWidget);

    final row = find.ancestor(
      of: find.text('Họp x'),
      matching: find.byType(ListTile),
    );
    await tester.tap(
      find.descendant(of: row, matching: find.byTooltip(t('restore'))),
    );
    await settle();
    expect(find.text('Họp x'), findsNothing);
    final live = await tester.runAsync(store.list);
    expect(live!.single.id, 'x');

    await tester.tap(find.byTooltip(t('trash_empty')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t('trash_empty')));
    await settle();
    expect(find.text(t('trash_empty_list')), findsOneWidget);
    expect(
      root.listSync().map((e) => e.uri.pathSegments.last),
      isNot(contains('y')),
    );
    expect(tester.takeException(), isNull);
  });
}
