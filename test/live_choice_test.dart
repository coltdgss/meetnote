import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/services/live_stt.dart';

void main() {
  test('live off in Settings shows why', () {
    final r = chooseLive(chosen: 'off', packReady: false, cloud: 'gemini');
    expect(r.provider, isNull);
    expect(r.off, LiveOff.off);
  });

  test('on device with the pack stays on device', () {
    final r = chooseLive(chosen: 'local', packReady: true, cloud: 'gemini');
    expect(r.provider, 'local');
    expect(r.off, isNull);
  });

  test('on device without the pack falls back to an online key', () {
    final r = chooseLive(chosen: 'local', packReady: false, cloud: 'gemini');
    expect(r.provider, 'gemini');
    expect(r.off, isNull);
  });

  test('on device without pack or key says the pack is missing', () {
    final r = chooseLive(chosen: 'local', packReady: false, cloud: null);
    expect(r.provider, isNull);
    expect(r.off, LiveOff.noPack);
  });

  test('online service without any key says the key is missing', () {
    final r = chooseLive(chosen: 'gemini', packReady: false, cloud: null);
    expect(r.provider, isNull);
    expect(r.off, LiveOff.noKey);
    expect(
      chooseLive(
        chosen: 'soniox',
        packReady: false,
        cloud: 'assemblyai',
      ).provider,
      'assemblyai',
    );
  });
}
