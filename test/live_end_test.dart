import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/services/live_stt.dart';

Uint8List loud() {
  final b = ByteData(3200);
  for (var k = 0; k < 1600; k++) {
    b.setInt16(k * 2, k.isEven ? 8000 : -8000, Endian.little);
  }
  return b.buffer.asUint8List();
}

class C extends LiveConnection {
  final d = Completer<void>();
  @override
  Future<void> open() async {}
  @override
  void send(Uint8List p) {}
  bool clean = false;
  @override
  Future<void> end() => clean ? Future.value() : d.future; // else never answers
  @override
  void close() {
    if (!d.isCompleted) d.complete();
  }

  @override
  Future<void> get done => d.future;
}

void main() {
  test('last minutes unheard at stop become a gap', () async {
    final l = LiveTranscriber('local', C.new);
    for (var i = 0; i < 200; i++) {
      l.add(loud());
      if (i % 50 == 0) await Future<void>.delayed(Duration.zero);
    }
    await l.finish();
    expect(l.lines, isEmpty);
    expect(l.gaps, isNotEmpty);
  });
  test('a rotated session that never answers becomes a gap', () async {
    final cs = <C>[];
    final l = LiveTranscriber('gemini', () {
      final c = C();
      cs.add(c);
      return c;
    });
    for (var i = 0; i < 200; i++) {
      l.add(loud());
      if (i % 50 == 0) await Future<void>.delayed(Duration.zero);
    }
    cs.first.onGoAway!();
    await Future<void>.delayed(Duration.zero);
    cs.first
      ..cut = true
      ..close();
    await Future<void>.delayed(Duration.zero);
    expect(l.gaps, isNotEmpty);
    l.cancel();
  });
  test('a session that ends cleanly leaves no gap', () async {
    final cs = <C>[];
    final l = LiveTranscriber('gemini', () {
      final c = C();
      cs.add(c);
      return c;
    });
    for (var i = 0; i < 100; i++) {
      l.add(loud());
      if (i % 50 == 0) await Future<void>.delayed(Duration.zero);
    }
    cs.first.clean = true;
    await l.finish();
    expect(l.gaps, isEmpty);
  });
}
