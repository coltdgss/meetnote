import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/storage.dart';

void main() {
  test('usage counts all files and audio apart', () async {
    final root = await Directory.systemTemp.createTemp('usage');
    addTearDown(() => root.delete(recursive: true));
    final d = await Directory('${root.path}/1').create();
    await File('${d.path}/audio.m4a').writeAsBytes(List.filled(1000, 1));
    await File('${d.path}/meeting.json').writeAsString('{}');
    final u = await meetingsUsage(root);
    expect(u.audio, 1000);
    expect(u.total, 1002);
    expect((await meetingsUsage(Directory('${root.path}/none'))).total, 0);
  });
}
