import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/projects.dart';
import 'package:meetnote/screens/home_screen.dart';
import 'package:meetnote/services/pipeline.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('list refresh never overwrites a finished report', (
    tester,
  ) async {
    late Directory dir;
    final p = Pipeline.instance, store = MeetingStore.instance;
    Meeting mk(String id, MeetingStatus s) => Meeting(
      id: id,
      title: id,
      createdAt: DateTime(2026, 12, 1),
      audioFile: 'a.ogg',
      status: s,
      segments: [
        for (var i = 0; i < 300; i++)
          Segment(
            speaker: 'A',
            text: 'mot dong noi dung cuoc hop $i',
            start: i * 2.0,
            end: i * 2.0 + 2,
          ),
      ],
    );
    var bad = 0;
    await tester.runAsync(() async {
      dir = Directory.systemTemp.createTempSync('home');
      SharedPreferences.setMockInitialValues({
        'uiLang': 'vi',
        'updateCheckedAt': DateTime.now().millisecondsSinceEpoch,
      });
      final ms =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      ms.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (c) async => dir.path,
      );
      for (final ch in const [
        'plugins.it_nomads.com/flutter_secure_storage',
        'flutter_foreground_task/methods',
      ]) {
        ms.setMockMethodCallHandler(
          MethodChannel(ch),
          (c) async => c.method.startsWith('is') ? true : null,
        );
      }
      await Settings.instance.load();
      store.useRoot(Directory('${dir.path}/meetings'));
      ProjectStore.instance.dirOverride = dir;
      for (var i = 0; i < 150; i++) {
        await store.save(mk('m$i', MeetingStatus.done));
      }
      await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
      await Future<void>.delayed(const Duration(milliseconds: 800));
      // Same order as Pipeline.process: a step is announced, the finished
      // meeting is saved, then it stops being "running".
      for (var i = 0; i < 40; i++) {
        final id = 'm${i * 3}';
        p.running[id] = 'analyze';
        await store.save(mk(id, MeetingStatus.analyzing));
        p.notifyListeners();
        await Future<void>.delayed(Duration(milliseconds: i % 8));
        final m = mk(id, MeetingStatus.done)..title = 'REPORT DONE';
        await store.save(m);
        p.running.remove(id);
        p.notifyListeners();
        await Future<void>.delayed(const Duration(milliseconds: 250));
        final now = (await store.load(id))!;
        if (now.status != MeetingStatus.done) {
          bad++;
        }
      }
    });
    dir.deleteSync(recursive: true);
    expect(bad, 0);
  });
}
