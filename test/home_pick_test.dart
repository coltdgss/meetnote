import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/brand.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/meeting_filter.dart';
import 'package:meetnote/meeting_order.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/projects.dart';
import 'package:meetnote/screens/dictionary_screen.dart';
import 'package:meetnote/screens/home_screen.dart';
import 'package:meetnote/screens/meeting_filter_bar.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lets real file work started by the screen finish, then redraws.
Future<void> _settleFiles(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Each test gets its own meeting ids: a deleted id is never saved again
/// in the same run.
var _run = 0;
String _id(int i) => 'r${_run}m$i';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('mn_pick');
    SharedPreferences.setMockInitialValues({
      'uiLang': 'vi',
      'updateCheckedAt': DateTime.now().millisecondsSinceEpoch,
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir.path,
    );
    for (final ch in const [
      'plugins.it_nomads.com/flutter_secure_storage',
      'flutter_foreground_task/methods',
    ]) {
      messenger.setMockMethodCallHandler(
        MethodChannel(ch),
        (call) async => call.method.startsWith('is') ? true : null,
      );
    }
    await Settings.instance.load();
    MeetingStore.instance.useRoot(Directory('${dir.path}/meetings'));
    ProjectStore.instance.dirOverride = dir;
    await ProjectStore.instance.load(force: true);
    _run++;
    for (var i = 1; i <= 3; i++) {
      await MeetingStore.instance.save(
        Meeting(
          id: _id(i),
          title: 'Cuộc họp $i',
          createdAt: DateTime(2026, 12, 10 + i, 9),
          audioFile: 'audio.ogg',
          status: MeetingStatus.done,
        ),
      );
    }
  });

  tearDown(() => dir.deleteSync(recursive: true));

  testWidgets('on a phone the whole name fits beside the buttons', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final width in [320.0, 360.0, 412.0]) {
      tester.view.physicalSize = Size(width, 780);
      await tester.pumpWidget(
        MaterialApp(key: ValueKey(width), home: const HomeScreen()),
      );
      await _settleFiles(tester);
      expect(tester.takeException(), isNull, reason: '$width');
      final name = tester.getRect(find.text(Brand.name).first);
      final search = tester.getRect(find.byIcon(Icons.search).first);
      expect(name.right, lessThanOrEqualTo(search.left), reason: '$width');
    }
    await tester.tap(find.byKey(const ValueKey('home_more')));
    await tester.pumpAndSettle();
    expect(find.text(t('import_audio')), findsOneWidget);
    await tester.tap(find.text(t('dictionary')));
    await tester.pumpAndSettle();
    expect(find.byType(DictionaryScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('long press picks meetings; back and X leave choosing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1236, 2673);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(find.text('Cuộc họp 1'), findsOneWidget);
    expect(find.text(t('record')), findsOneWidget);

    // A long press starts choosing with that meeting picked.
    await tester.longPress(find.text('Cuộc họp 2'));
    await tester.pumpAndSettle();
    expect(find.text(t('picked_n').replaceAll('{n}', '1')), findsOneWidget);
    expect(find.text(t('record')), findsNothing);

    // While choosing, a tap picks instead of opening.
    await tester.tap(find.text('Cuộc họp 3'));
    await tester.pumpAndSettle();
    expect(find.text(t('picked_n').replaceAll('{n}', '2')), findsOneWidget);
    await tester.tap(find.text('Cuộc họp 3'));
    await tester.pumpAndSettle();
    expect(find.text(t('picked_n').replaceAll('{n}', '1')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pick_all')));
    await tester.pumpAndSettle();
    expect(find.text(t('picked_n').replaceAll('{n}', '3')), findsOneWidget);

    // Unpicking the last one ends choosing.
    await tester.tap(find.byKey(const ValueKey('pick_all')));
    await tester.pumpAndSettle();
    expect(find.text(t('record')), findsOneWidget);

    // Back leaves choosing, not the app.
    await tester.longPress(find.text('Cuộc họp 1'));
    await tester.pumpAndSettle();
    final popped = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(popped, isTrue);
    expect(find.text(t('record')), findsOneWidget);

    // Send opens the pack dialog for the picked meetings.
    await tester.longPress(find.text('Cuộc họp 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cuộc họp 2'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('pick_send')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(find.text(t('pack_title').replaceAll('{n}', '2')), findsOneWidget);
    expect(find.text(t('pack_zip')), findsOneWidget);
    await tester.tap(find.text(t('cancel')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('one picked meeting can be renamed from the list', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1236, 2673);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Cuộc họp 2'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pick_rename')), findsOneWidget);

    // Renaming only works on one meeting at a time.
    await tester.tap(find.text('Cuộc họp 3'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pick_rename')), findsNothing);
    await tester.tap(find.text('Cuộc họp 3'));
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('pick_rename')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(find.text(t('rename')), findsWidgets);
    await tester.enterText(
      find.byKey(const ValueKey('meeting_name')),
      'Họp với đối tác',
    );
    await tester.tap(find.text(t('save')));
    await _settleFiles(tester);
    final saved = await tester.runAsync(
      () => MeetingStore.instance.load(_id(2)),
    );
    expect(saved!.title, 'Họp với đối tác');
    expect(find.text('Họp với đối tác'), findsOneWidget);
    expect(find.text('Cuộc họp 2'), findsNothing);
    expect(find.text(t('record')), findsOneWidget);
  });

  testWidgets('deleting picked meetings asks first', (tester) async {
    tester.view.physicalSize = const Size(1236, 2673);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Cuộc họp 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cuộc họp 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pick_delete')));
    await tester.pumpAndSettle();
    expect(
      find.text(t('delete_many_confirm').replaceAll('{n}', '2')),
      findsOneWidget,
    );
    await tester.tap(find.text(t('delete')).last);
    await _settleFiles(tester);
    final left = await tester.runAsync(MeetingStore.instance.list);
    expect([for (final m in left!) m.id], [_id(3)]);
    await _settleFiles(tester);
    expect(find.text('Cuộc họp 3'), findsOneWidget);
    expect(find.text('Cuộc họp 1'), findsNothing);
    expect(ProjectStore.instance.current, isNull);

    // Undo takes both back from the trash.
    await tester.tap(find.text(t('undo')));
    await _settleFiles(tester);
    expect(find.text('Cuộc họp 1'), findsOneWidget);
    expect(find.text('Cuộc họp 2'), findsOneWidget);
  });

  testWidgets('a project menu adds several meetings to it', (tester) async {
    tester.view.physicalSize = const Size(1236, 2673);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final store = ProjectStore.instance;
    final project = (await tester.runAsync(() => store.create('GBR')))!;
    await tester.runAsync(() async {
      await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await _settleFiles(tester);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    // The project menu names the project, not a meeting.
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.text(t('project_rename')), findsOneWidget);
    await tester.tap(find.text(t('project_add')));
    await tester.pumpAndSettle();
    expect(
      find.text(t('project_add_title').replaceAll('{p}', 'GBR')),
      findsOneWidget,
    );
    await tester.tap(find.text('Cuộc họp 1').last);
    await tester.tap(find.text('Cuộc họp 3').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add_done')));
    await _settleFiles(tester);
    expect(store.tree.projectOf(_id(1)), project.id);
    expect(store.tree.projectOf(_id(2)), isNull);
    expect(store.tree.projectOf(_id(3)), project.id);
  });

  testWidgets('filters narrow the list; select all takes what is shown', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1236, 2673);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    // One meeting still waiting to be processed.
    await tester.runAsync(() async {
      final m = (await MeetingStore.instance.load(_id(2)))!;
      m.status = MeetingStatus.recorded;
      await MeetingStore.instance.save(m);
    });
    await tester.runAsync(() async {
      await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await _settleFiles(tester);
    // Months head the list.
    expect(find.textContaining('Tháng 12/2026'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.search).first);
    await tester.pumpAndSettle();
    // Test fonts are wide: bring the chip into view first.
    await tester.ensureVisible(find.byKey(const ValueKey('filter_status')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filter_status')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t('fstatus_done')));
    await tester.pumpAndSettle();
    expect(find.text('Cuộc họp 2'), findsNothing);
    expect(find.text(t('found_n').replaceAll('{n}', '2')), findsOneWidget);
    await tester.longPress(find.text('Cuộc họp 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pick_all')));
    await tester.pumpAndSettle();
    expect(find.text(t('picked_n').replaceAll('{n}', '2')), findsOneWidget);
    // Clearing the filter brings the meeting back, still not picked.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('filter_clear')),
      100,
      scrollable: find.descendant(
        of: find.byType(MeetingFilterBar),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filter_clear')));
    await tester.pumpAndSettle();
    expect(find.text('Cuộc họp 2'), findsOneWidget);
    expect(find.text(t('picked_n').replaceAll('{n}', '2')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('meetings can be ordered by hand, and the order is kept', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1236, 2673);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await _settleFiles(tester);
    await tester.tap(find.byIcon(Icons.search).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filter_sort')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t('sort_manual')));
    await _settleFiles(tester);
    expect(find.text(t('manual_hint')), findsOneWidget);
    double y(String s) => tester.getCenter(find.text(s)).dy;
    expect(y('Cuộc họp 3') < y('Cuộc họp 1'), isTrue);
    // Drag the last meeting to the top by its handle.
    final handle = find.descendant(
      of: find.byKey(ValueKey('drag_${_id(1)}')),
      matching: find.byIcon(Icons.drag_handle),
    );
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, -40));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await gesture.up();
    await _settleFiles(tester);
    expect(y('Cuộc họp 1') < y('Cuộc họp 3'), isTrue);
    expect(MeetingOrder.instance.ids.first, _id(1));
    expect(MeetingOrder.instance.sort, MeetingSort.manual);
    await tester.runAsync(
      () => MeetingOrder.instance.setSort(MeetingSort.newest),
    );
  });
}
