import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/services/keep_alive.dart';

class FakeBackend implements ServiceBackend {
  bool on = false;
  bool mic = false;
  String text = '';
  final calls = <String>[];

  @override
  Future<bool> running() async => on;

  @override
  Future<void> start({
    required bool microphone,
    required String title,
    required String text,
  }) async {
    calls.add(microphone ? 'start+mic' : 'start');
    on = true;
    mic = microphone;
    this.text = text;
  }

  @override
  Future<void> update({required String title, required String text}) async {
    calls.add('update');
    this.text = text;
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    on = false;
    mic = false;
  }
}

void main() {
  test('processing alone starts and stops the service', () async {
    final b = FakeBackend();
    final k = KeepAlive(b);
    await k.beginProcessing(title: 'p', text: 'proc');
    expect(b.on, isTrue);
    expect(b.mic, isFalse);
    await k.endProcessing();
    expect(b.on, isFalse);
  });

  test('stopping a recording keeps the service while processing', () async {
    final b = FakeBackend();
    final k = KeepAlive(b);
    await k.startRecording(title: 'r', text: 'rec');
    await k.beginProcessing(title: 'p', text: 'proc');
    expect(b.calls, ['start+mic']);
    await k.stopRecording();
    expect(b.on, isTrue);
    expect(b.text, 'proc');
    await k.endProcessing();
    expect(b.on, isFalse);
  });

  test('recording during processing restarts with the microphone', () async {
    final b = FakeBackend();
    final k = KeepAlive(b);
    await k.beginProcessing(title: 'p', text: 'proc');
    await k.startRecording(title: 'r', text: 'rec');
    expect(b.mic, isTrue);
    await k.endProcessing();
    expect(b.on, isTrue, reason: 'recording still needs it');
    await k.stopRecording();
    expect(b.on, isFalse);
  });

  test('two meetings processing share one service', () async {
    final b = FakeBackend();
    final k = KeepAlive(b);
    await k.beginProcessing(title: 'p', text: 'a');
    await k.beginProcessing(title: 'p', text: 'b');
    await k.endProcessing();
    expect(b.on, isTrue);
    await k.endProcessing();
    expect(b.on, isFalse);
    await k.endProcessing();
    expect(k.processing, 0);
  });

  test('a failing service call never throws', () async {
    final k = KeepAlive(ForegroundBackend());
    await k.beginProcessing(title: 'p', text: 'x');
    await k.endProcessing();
  });
}
