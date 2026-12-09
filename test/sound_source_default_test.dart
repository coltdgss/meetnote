import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  Future<String> sourceAfterLoad(
    Map<String, Object> prefs,
    TargetPlatform platform,
  ) async {
    debugDefaultTargetPlatformOverride = platform;
    SharedPreferences.setMockInitialValues(prefs);
    await Settings.instance.load();
    return Settings.instance.audioSource;
  }

  test('Windows records both by default', () async {
    expect(await sourceAfterLoad({}, TargetPlatform.windows), 'both');
    expect(await sourceAfterLoad({}, TargetPlatform.android), 'mic');
  });

  test(
    'an older Windows install on microphone only moves to both once',
    () async {
      expect(
        await sourceAfterLoad({'audioSource': 'mic'}, TargetPlatform.windows),
        'both',
      );
      // Chosen again after the update: kept.
      expect(
        await sourceAfterLoad({
          'audioSource': 'mic',
          'audioSourceMigrated': true,
        }, TargetPlatform.windows),
        'mic',
      );
      expect(
        await sourceAfterLoad({'audioSource': 'mic'}, TargetPlatform.android),
        'mic',
      );
    },
  );
}
