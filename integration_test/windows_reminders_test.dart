import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:meetnote/services/meeting_alarms.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/local_speech.dart';

/// The reminders in the Windows app itself: Windows takes them and gives
/// them back (windows/runner/toasts.cpp).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('meetnote/notify');

  testWidgets('Windows holds the plan, and a new one replaces it', (_) async {
    final now = DateTime.now();
    MeetingPrep prep(String id, int hours) =>
        MeetingPrep(id: id, name: 'Họp <$id> & "Nhật" 会議')
          ..startAt = now.add(Duration(hours: hours))
          ..remind = 10;
    Future<int?> planned() => channel.invokeMethod<int>('planned');

    await channel.invokeMethod<void>(
      'plan',
      MeetingAlarms.windowsPlan([prep('a', 1), prep('b', 30)], now),
    );
    expect(await planned(), 2);
    await channel.invokeMethod<void>(
      'plan',
      MeetingAlarms.windowsPlan([prep('a', 2)], now),
    );
    expect(await planned(), 1);
    await channel.invokeMethod<void>('plan', const <Object>[]);
    expect(await planned(), 0);
    expect(await channel.invokeMethod<bool>('allowed'), isNotNull);
    expect(await channel.invokeMethod<String>('launchMeeting'), isNull);
    expect(LocalPacks.ramMb, greaterThan(1000));
  });

  testWidgets('a result is shown at once', (_) async {
    await channel.invokeMethod<void>('show', {
      'title': 'Biên bản đã xong',
      'text': 'a & b',
      'link': 'meetnote:meeting/a',
    });
  });
}
