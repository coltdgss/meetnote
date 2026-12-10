import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('mn_live');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => dir.path,
        );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test(
    'an edit made while a meeting is processed is not written over',
    () async {
      final store = MeetingStore.instance;
      await store.save(
        Meeting(
          id: 'live1',
          title: '#1',
          createdAt: DateTime(2026),
          audioFile: 'a.m4a',
        ),
      );
      // The pipeline loads and holds the meeting.
      final pipelineCopy = (await store.load('live1'))!;
      store.hold(pipelineCopy);
      // The screen loads it and renames a speaker.
      final screenCopy = (await store.load('live1'))!;
      screenCopy.speakerNames['A'] = 'Lan';
      await store.save(screenCopy);
      // The pipeline then saves a report.
      pipelineCopy.analysis = {'summary': 'ok'};
      await store.save(pipelineCopy);
      store.release('live1');

      final onDisk = (await store.load('live1'))!;
      expect(onDisk.speakerNames['A'], 'Lan');
      expect(onDisk.analysis!['summary'], 'ok');
    },
  );
}
