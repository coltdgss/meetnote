import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/projects.dart';

void main() {
  test('projects keep the order they were dragged into, and sync it', () async {
    final dir = await Directory.systemTemp.createTemp('mn_order');
    addTearDown(() => dir.delete(recursive: true));
    final store = ProjectStore.instance..dirOverride = dir;
    await store.load(force: true);
    final a = (await store.create('Alpha'))!;
    final b = (await store.create('Beta'))!;
    final c = (await store.create('Gamma'))!;
    final c1 = (await store.create('Z sub', parentId: c.id))!;
    final c2 = (await store.create('A sub', parentId: c.id))!;
    expect(store.tree.ordered(), [a.id, b.id, c.id, c2.id, c1.id]);

    await store.reorder(null, [c.id, a.id, b.id]);
    await store.reorder(c.id, [c1.id, c2.id]);
    expect(store.tree.ordered(), [c.id, c1.id, c2.id, a.id, b.id]);

    // The order is saved, and wins over an older copy from another phone.
    final older = ProjectTree.fromJson(store.tree.toJson());
    for (final p in older.projects.values) {
      p
        ..order = null
        ..updatedAt = DateTime(2020);
    }
    await store.load(force: true);
    final merged = ProjectTree.merge(older, store.tree);
    expect(merged.ordered(), [c.id, c1.id, c2.id, a.id, b.id]);
  });
}
