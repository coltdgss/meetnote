import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/services/cohere_nano.dart';
import 'package:meetnote/services/wav_writer.dart';

/// Runs the real model. NANO_DIR is the unpacked pack, ORT_LIB the ONNX
/// Runtime that is shipped with the app. The Windows workflow sets both.
void main() {
  final dir = Platform.environment['NANO_DIR'];
  final runtime = Platform.environment['ORT_LIB'];

  test(
    'the model runs on the runtime shipped with the app',
    () async {
      // Loaded by its full path first: Windows has an older one of its own,
      // which a test (but not the app) would find instead.
      DynamicLibrary.open(runtime!);
      final nano = CohereNano(
        encoder: '$dir/cohere-encoder.int8.onnx',
        decoder: '$dir/cohere-decoder.int8.onnx',
        tokens: '$dir/tokens.txt',
      );
      addTearDown(nano.free);
      final clock = Stopwatch();
      Future<String> hear(String name) async {
        final x = await readWavRange('$dir/test_wavs/$name.wav', 0, 10);
        clock.start();
        final r = nano.hear(x);
        clock.stop();
        expect(r.sure, greaterThan(.75), reason: r.text);
        return r.text;
      }

      expect(await hear('vi_vn-1675__row_000005'), contains('viết hoa'));
      expect(await hear('ja_jp-1744__row_000641'), contains('活性が低下'));
      expect(await hear('en_us-1671__row_000110'), contains('10 agents'));
      // ignore: avoid_print
      print('Nano: ${clock.elapsedMilliseconds} ms for 30 s of speech');
    },
    skip: dir == null || runtime == null ? 'needs the model' : false,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
