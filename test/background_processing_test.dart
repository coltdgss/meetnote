import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/services/pipeline.dart';

void main() {
  test('a stopped meeting shows as saving until processing takes over', () {
    final p = Pipeline.instance;
    var calls = 0;
    void count() => calls++;
    p.addListener(count);
    p.beginSaving('m1');
    expect(p.isRunning('m1'), isTrue);
    expect(p.running['m1'], 'saving');
    p.endSaving('m1');
    expect(p.isRunning('m1'), isFalse);
    // Only a 'saving' mark is cleared: a real run is left alone.
    p.running['m2'] = 'analyze';
    p.endSaving('m2');
    expect(p.running['m2'], 'analyze');
    p.running.remove('m2');
    expect(calls, 2);
    p.removeListener(count);
  });

  test('a finished report is new until opened', () {
    final p = Pipeline.instance;
    p.unseen.add('m3');
    p.markSeen('m3');
    expect(p.unseen, isNot(contains('m3')));
  });

  test('a result without an error is ok', () {
    expect(const PipelineResult(id: 'a', title: 'x').ok, isTrue);
    expect(const PipelineResult(id: 'a', title: 'x', error: 'no').ok, isFalse);
  });
}
