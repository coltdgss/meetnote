import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/record_setup.dart';
import 'package:meetnote/screens/schedule_screen.dart';
import 'package:meetnote/screens/upcoming_card.dart';
import 'package:meetnote/services/prep_store.dart';
import 'package:meetnote/services/record_habits.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Hands over files already on disk, as the system's picker would.
class _Picker extends FilePickerPlatform {
  _Picker(this.paths);
  final List<String> paths;

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => [for (final p in paths) _Picked(p)];
}

final class _Picked extends PlatformFile {
  _Picked(this._path);
  final String _path;

  @override
  String get name => _path.split('/').last;
  @override
  Uri get uri => Uri.file(_path);
  @override
  Never get xFile => throw UnimplementedError();
  @override
  int? lengthSync() => null;
  @override
  Future<int?> length() => File(_path).length();
  @override
  Future<Uint8List> readAsBytes() => File(_path).readAsBytes();
  @override
  Stream<Uint8List> readAsByteStream() => Stream.fromFuture(readAsBytes());
}

void main() {
  group('what the AI reads', () {
    test('documents are kept, and alone make a preparation', () {
      final p = MeetingPrep(
        docs: [PrepDoc(name: 'a.txt', text: 'Giá 5 tỷ')],
      );
      expect(p.isEmpty, isFalse);
      final back = p.contentOnly();
      expect(back.docs.single.name, 'a.txt');
      expect(back.promptNote(), contains('Document "a.txt":\nGiá 5 tỷ'));
    });

    test('a long document leaves room for the others', () {
      final p = MeetingPrep(
        materials: 'ghi chú',
        docs: [
          PrepDoc(name: 'dai.pdf', text: 'x' * 60000),
          PrepDoc(name: 'ngan.txt', text: 'câu cuối'),
        ],
      );
      final note = p.promptNote();
      expect(note, contains('ghi chú'));
      expect(note, contains('câu cuối'));
      expect(note.length, lessThan(17000));
      expect(shareRoom([10, 100, 100], 110), [10, 50, 50]);
      expect(shareRoom([5, 5], 100), [5, 5]);
    });
  });

  test('typing over the people keeps what the box does not show', () {
    final old = [
      PrepParty(
        name: 'Công ty B',
        side: 'other',
        people: [
          PrepPerson(name: 'An', title: 'GĐ', role: 'chair', lang: 'ja'),
        ],
      ),
      PrepParty(people: [PrepPerson(name: 'Bình')]),
    ];
    expect(rosterText(old), 'Bình\n\nCông ty B:\nAn, GĐ');
    final now = retypeRoster(old, 'Bình\n\nCông ty B:\nAn, Phó GĐ\nHoa');
    expect(now.length, 2);
    final b = now.last;
    expect(b.side, 'other');
    expect(b.people.map((x) => x.name), ['An', 'Hoa']);
    expect(b.people.first.title, 'Phó GĐ');
    expect([b.people.first.role, b.people.first.lang], ['chair', 'ja']);
  });

  group('screens', () {
    late Directory dir;

    setUp(() async {
      SharedPreferences.setMockInitialValues({'uiLang': 'vi'});
      dir = Directory.systemTemp.createTempSync('prepdocs');
      addTearDown(() => dir.deleteSync(recursive: true));
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => dir.path,
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (_) async => null,
      );
      await Settings.instance.load();
      MeetingStore.instance.useRoot(Directory('${dir.path}/meetings'));
      PrepStore.instance.dirOverride = () async => dir;
      await PrepStore.instance.reload();
      File('${dir.path}/huong dan.txt').writeAsStringSync('Quy trình họp');
      File('${dir.path}/trong.txt').writeAsStringSync('  ');
      FilePickerPlatform.instance = _Picker([
        '${dir.path}/huong dan.txt',
        '${dir.path}/trong.txt',
      ]);
    });

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> open(WidgetTester tester, Widget home, Size size) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: home)));
      await settle(tester);
    }

    for (final size in const [Size(360, 780), Size(1264, 700)]) {
      testWidgets('home opens the form, which takes documents ($size)', (
        tester,
      ) async {
        await open(tester, const PrepareTile(), size);
        await tester.tap(find.byKey(const ValueKey('home_prepare')));
        await settle(tester);
        expect(find.byType(ScheduleScreen), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('sched_name')),
          'Họp giá',
        );
        await tester.tap(find.byKey(const ValueKey('doc_upload')));
        await settle(tester);
        expect(find.text('huong dan.txt'), findsOneWidget);
        // A file without words is named, not listed.
        expect(find.textContaining('trong.txt'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('sched_people')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(
          find.byKey(const ValueKey('sched_people')),
          'An, Giám đốc\nHoa',
        );
        await tester.tap(find.byKey(const ValueKey('sched_save')));
        // The form closes once the file is written, which can take a busy
        // machine longer than one settle.
        for (
          var i = 0;
          i < 20 && find.byType(ScheduleScreen).evaluate().isNotEmpty;
          i++
        ) {
          await settle(tester);
        }
        expect(find.byType(ScheduleScreen), findsNothing);
        final p = PrepStore.instance.preps.single;
        expect(p.name, 'Họp giá');
        expect(p.docs.single.text, 'Quy trình họp');
        expect(p.people.map((x) => x.name), ['An', 'Hoa']);
        // Once something is prepared, the list is one tap away.
        expect(find.byKey(const ValueKey('home_prepared')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Back asks before dropping what was filled in', (tester) async {
      await open(tester, const PrepareTile(), const Size(400, 900));
      Future<void> openForm() async {
        await tester.tap(find.byKey(const ValueKey('home_prepare')));
        await settle(tester);
      }

      await openForm();
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(ScheduleScreen), findsNothing);

      await openForm();
      await tester.tap(find.byKey(const ValueKey('doc_upload')));
      await settle(tester);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text(t('prep_unsaved')), findsOneWidget);
      await tester.tap(find.text(t('prep_keep_editing')));
      await settle(tester);
      expect(find.text('huong dan.txt'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settle(tester);
      await tester.tap(find.text(t('prep_discard')));
      await settle(tester);
      expect(find.byType(ScheduleScreen), findsNothing);
      expect(PrepStore.instance.preps, isEmpty);
    });

    void copied(String text) => TestDefaultBinaryMessengerBinding
        .instance
        .defaultBinaryMessenger
        .setMockMethodCallHandler(
          SystemChannels.platform,
          (c) async => c.method == 'Clipboard.getData' ? {'text': text} : null,
        );

    testWidgets('text copied elsewhere is pasted, and can be changed', (
      tester,
    ) async {
      copied('Chào anh An,\nGiá mới là 5 tỷ.');
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await open(tester, const PrepareTile(), const Size(360, 780));
      await tester.tap(find.byKey(const ValueKey('home_prepare')));
      await settle(tester);
      // Twice the same: both are kept, under names of their own.
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byKey(const ValueKey('doc_paste')));
        await settle(tester);
        await tester.tap(find.byKey(const ValueKey('paste_save')));
        await settle(tester);
      }
      expect(find.text('Chào anh An,'), findsOneWidget);
      await tester.tap(find.text('Chào anh An, (2)'));
      await settle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('paste_text')),
        'Giá mới là 6 tỷ.',
      );
      await tester.tap(find.byKey(const ValueKey('paste_save')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('sched_save')));
      await settle(tester);
      final p = PrepStore.instance.preps.single;
      expect(p.docs.map((d) => d.pasted), [true, true]);
      expect(p.promptNote(), contains('Giá mới là 5 tỷ.'));
      expect(p.promptNote(), contains('Giá mới là 6 tỷ.'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('before recording, the card shows and takes documents', (
      tester,
    ) async {
      RecordSetup? result;
      await open(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showModalBottomSheet(
              context: context,
              isScrollControlled: true,
              builder: (_) => RecordSetupSheet(
                meetings: const [],
                systemOk: false,
                findEvent: () async => null,
              ),
            ),
            child: const Text('go'),
          ),
        ),
        const Size(400, 900),
      );
      await tester.tap(find.text('go'));
      await settle(tester);
      expect(find.text(t('prep_title')), findsOneWidget);
      final upload = find.byKey(const ValueKey('setup_doc_upload'));
      await tester.ensureVisible(upload);
      await tester.tap(upload);
      await settle(tester);
      expect(find.textContaining('trong.txt'), findsOneWidget);
      final paste = find.byKey(const ValueKey('setup_doc_paste'));
      await tester.ensureVisible(paste);
      await tester.tap(paste);
      await settle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('paste_text')),
        'Ghi chú từ chat',
      );
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('paste_save')));
      await settle(tester);
      await tester.tap(find.text(t('record_setup_start')));
      await settle(tester);
      expect(result!.prep!.docs.map((d) => d.name), [
        'huong dan.txt',
        'Ghi chú từ chat',
      ]);
    });
  });
}
