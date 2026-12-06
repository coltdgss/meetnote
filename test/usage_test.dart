import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:meetnote/screens/widgets.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/usage.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final u = Usage.instance;

  Future<void> loadWith(Map<String, Object> prefs) async {
    SharedPreferences.setMockInitialValues(prefs);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
    u.reset();
    await Settings.instance.load();
  }

  test('prices: Gemini Flash doubles in 2027, Claude by model', () {
    expect(
      tokenPrice('gemini', 'gemini-3.8-flash', DateTime(2026, 12)).input,
      0.75,
    );
    expect(
      tokenPrice('gemini', 'gemini-3.8-flash', DateTime(2027, 2)).input,
      1.5,
    );
    expect(tokenPrice('claude', 'claude-haiku-5-5').output, 0.5);
    expect(tokenPrice('claude', 'claude-opus-5-5').output, 20);
  });

  test('without paid keys the app starts in free mode on Gemini', () async {
    await loadWith({});
    final s = Settings.instance;
    expect(s.plan, 'free');
    expect(s.effectiveStt, 'gemini');
    expect(s.effectiveLlm, 'gemini');
    await s.set('plan', 'paid');
    // No key for the chosen providers: keeps the choice (and its error).
    expect(s.effectiveLlm, 'claude');
  });

  test(
    'entering a paid provider key before choosing a plan means paid',
    () async {
      await loadWith({});
      final s = Settings.instance;
      await s.setKey(ApiKey.anthropic, 'k');
      expect(s.plan, 'paid');
      expect(s.effectiveLlm, 'claude');
      await s.set('plan', 'free');
      expect(s.effectiveLlm, 'gemini');
      await s.setKey(ApiKey.anthropic, '');
    },
  );

  test('free mode is not charged and counts daily requests', () async {
    await loadWith({'plan': 'free', 'freeDailyRequests': 5});
    await u.record('gemini', model: 'gemini-3.8-flash', inTok: 1000000);
    expect(u.spentToday, 0);
    expect(u.freeRequestsLeft, 4);
    u.check(free: true, newMeeting: true, requests: 3, providers: const []);
    expect(
      () => u.check(
        free: true,
        newMeeting: true,
        requests: 5,
        providers: const [],
      ),
      throwsA(isA<UsageLimitException>()),
    );
    await u.markFreeQuotaUsed();
    expect(u.freeRequestsLeft, 0);
  });

  test('paid mode adds up cost and stops at the budget and credit', () async {
    await loadWith({'plan': 'paid'});
    await u.record(
      'claude',
      model: 'claude-opus-5-5',
      inTok: 100000,
      outTok: 10000,
    );
    expect(u.spentToday, closeTo(0.6, 1e-9)); // 0.4 + 0.2
    await u.record('assemblyai', audioSec: 3600);
    expect(u.spentSince(DateTime.now(), 'assemblyai'), closeTo(0.23, 1e-9));

    await u.setCredit('assemblyai', 0.23);
    expect(u.creditLeft('assemblyai'), 0.23);
    await u.record('assemblyai', audioSec: 3600);
    expect(u.creditLeft('assemblyai'), 0);
    expect(
      () => u.check(
        free: false,
        newMeeting: true,
        requests: 3,
        providers: const ['assemblyai'],
      ),
      throwsA(
        isA<UsageLimitException>().having(
          (e) => e.code,
          'code',
          'limit_credit',
        ),
      ),
    );

    await u.setMonthlyBudget(0.5);
    expect(
      () => u.check(
        free: false,
        newMeeting: false,
        requests: 1,
        providers: const [],
      ),
      throwsA(
        isA<UsageLimitException>().having(
          (e) => e.code,
          'code',
          'limit_budget',
        ),
      ),
    );
  });

  test('daily meeting limit', () async {
    await loadWith({'plan': 'free'});
    await u.setDailyMeetings(1);
    await u.countMeeting();
    expect(
      () => u.check(
        free: true,
        newMeeting: true,
        requests: 1,
        providers: const [],
      ),
      throwsA(isA<UsageLimitException>()),
    );
    // Analysing again is not a new meeting.
    u.check(free: true, newMeeting: false, requests: 1, providers: const []);
  });

  test('cost per hour is learned from history', () async {
    await loadWith({'plan': 'paid'});
    expect(u.costPerHour('claude', 0.3), 0.3);
    await u.record(
      'claude',
      model: 'claude-opus-5-5',
      inTok: 100000,
      outTok: 10000,
    );
    await u.recordMeeting(['claude'], 3600);
    expect(u.costPerHour('claude', 0.3), closeTo(0.6, 1e-9));
    expect(Usage.hoursFor(1.2, 0.6), closeTo(2, 1e-9));
  });

  test('free quota resets at midnight Pacific', () {
    // 2026-12-05 15:00 UTC is 07:00 PST; next reset is 2026-12-06 08:00 UTC.
    final r = nextFreeReset(DateTime.utc(2026, 12, 5, 15));
    expect(r.toUtc(), DateTime.utc(2026, 12, 6, 8));
    // In July (PDT) midnight is 07:00 UTC.
    final s = nextFreeReset(DateTime.utc(2026, 7, 1, 12));
    expect(s.toUtc(), DateTime.utc(2026, 7, 2, 7));
  });

  test('a used-up daily Gemini quota is not retried and is explained', () {
    final r = http.Response(
      '{"error":{"code":429,"message":"Quota exceeded","details":[{"violations":[{"quotaId":"GenerateRequestsPerDayPerProjectPerModel-FreeTier"}]}]}}',
      429,
    );
    Object? err;
    try {
      decodeJson('Gemini', r);
    } catch (e) {
      err = e;
    }
    expect(isDailyQuota(err!), isTrue);
    expect(isBusyOrOffline(err), isFalse);
    expect(friendlyError('$err'), isNot(contains('Quota exceeded')));
    expect(friendlyError('limit_budget \$5.00'), contains('\$5.00'));
  });
}
