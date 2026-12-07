import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/app_log.dart';
import 'package:meetnote/services/bug_report.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('keys and tokens never reach the report', () {
    expect(
      redactSecrets('Claude key sk-ant-api03-abcdefghijklmnop failed'),
      'Claude key sk-*** failed',
    );
    expect(redactSecrets('AIzaSyA1234567890abcdefghijk'), 'AIza***');
    expect(
      redactSecrets('authorization: abcdefghijklmnopqrstu'),
      'authorization: ***',
    );
    expect(redactSecrets('HTTP 503 overloaded'), 'HTTP 503 overloaded');
  });

  test('the report has steps and errors, not titles, text or keys', () async {
    SharedPreferences.setMockInitialValues({'plan': 'paid'});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async =>
              call.method == 'read' &&
                  (call.arguments as Map)['key'] == 'key_anthropic'
              ? 'sk-ant-secret-1234567890'
              : null,
        );
    await Settings.instance.load();
    final m =
        Meeting(
            id: 'm1',
            title: 'Họp bí mật về giá',
            createdAt: DateTime(2026, 12, 7),
            audioFile: 'audio.ogg',
            status: MeetingStatus.error,
          )
          ..segments = [
            Segment(speaker: 'A', text: 'Nội dung riêng', start: 0, end: 2),
          ]
          ..error = 'Claude (HTTP 529): Overloaded'
          ..timings = {'transcribe': 12000};
    AppLog.instance.add('term pass skipped: key AIzaSyA1234567890abcdefghijk');
    final r = await buildBugReport(meetings: [m]);
    expect(r, contains('m1'));
    expect(r, contains('status error'));
    expect(r, contains('HTTP 529'));
    expect(r, contains('transcribe 12.0s'));
    expect(r, contains('keys set: anthropic'));
    expect(r, isNot(contains('bí mật')));
    expect(r, isNot(contains('Nội dung riêng')));
    expect(r, isNot(contains('sk-ant-secret')));
    expect(r, isNot(contains('AIzaSyA123')));
  });
}
