import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n.dart';

/// Providers whose use is counted: assemblyai, gemini, claude, openai.
const usageProviders = [
  'assemblyai',
  'gemini',
  'claude',
  'openai',
  'soniox',
  'openrouter',
];

String providerLabel(String p) => switch (p) {
  'assemblyai' => 'AssemblyAI',
  'gemini' => 'Gemini',
  'claude' => 'Claude',
  'openai' => 'OpenAI',
  'soniox' => 'Soniox',
  'openrouter' => 'OpenRouter',
  'meetnote' => 'Meet Note AI',
  'local' => t('on_device'),
  _ => p,
};

/// List prices in USD per 1M tokens (input, output), checked 2026-12-05 on
/// the providers' pricing pages. The app only estimates: the provider's own
/// billing page is the real figure.
({double input, double output}) tokenPrice(
  String provider,
  String model, [
  DateTime? at,
]) {
  final m = model.toLowerCase();
  final now = at ?? DateTime.now();
  switch (provider) {
    case 'openrouter':
      // OpenRouter passes on the maker's price ("anthropic/claude-...").
      final slash = m.indexOf('/');
      final maker = slash < 0 ? m : m.substring(0, slash);
      final rest = slash < 0 ? m : m.substring(slash + 1);
      return switch (maker) {
        'anthropic' => tokenPrice('claude', rest, now),
        'google' => tokenPrice('gemini', rest, now),
        _ => tokenPrice('openai', rest, now),
      };
    case 'claude':
      if (m.contains('haiku')) return (input: 0.10, output: 0.50);
      if (m.contains('sonnet')) return (input: 2, output: 10);
      return (input: 4, output: 20); // Opus and anything unknown
    case 'openai':
      return (input: 8, output: 40); // gpt-6.2-astra
    case 'gemini':
      if (m.contains('lite')) return (input: 0.30, output: 2.50);
      if (m.contains('pro')) return (input: 2, output: 12);
      // 3.6 / 3.8 Flash: launch price until the end of 2026, then doubled.
      return now.isBefore(DateTime(2027))
          ? (input: 0.75, output: 3.75)
          : (input: 1.50, output: 7.50);
  }
  return (input: 0, output: 0);
}

/// AssemblyAI STT-3.7 ($0.21/h) plus speaker labels ($0.02/h).
const assemblyAiPerHour = 0.23;

/// Soniox transcribing a recording ($0.10/h, checked 2026-12-29).
const sonioxPerHour = 0.10;

/// Services that charge by the length of the sound, per hour.
const _perHour = {'assemblyai': assemblyAiPerHour, 'soniox': sonioxPerHour};

/// Rough token use for one hour of meeting, for estimates before there is
/// any history: Gemini listening to the audio, and the text analysis passes.
const _sttTokensPerHour = (input: 120000, output: 20000);
const _llmTokensPerHour = (input: 35000, output: 12000);

/// Cost of one hour of meeting with [provider] used for [role] (stt or llm),
/// from list prices.
double defaultCostPerHour(String provider, String model, String role) {
  if (_perHour[provider] case final perHour?) return perHour;
  final p = tokenPrice(provider, model);
  final tok = role == 'stt' ? _sttTokensPerHour : _llmTokensPerHour;
  return (tok.input * p.input + tok.output * p.output) / 1e6;
}

/// Rough cost of one hour of live translation with [model]: about 500 lines,
/// each sent with the instructions and the lines before it.
double translateCostPerHour(String provider, String model) {
  final p = tokenPrice(provider, model);
  return 500 * (400 * p.input + 100 * p.output) / 1e6;
}

/// Google resets free daily quotas at midnight Pacific time.
DateTime pacificNow([DateTime? utc]) {
  final u = (utc ?? DateTime.now()).toUtc();
  return u.add(Duration(hours: _isUsDst(u) ? -7 : -8));
}

bool _isUsDst(DateTime u) {
  // Second Sunday of March 10:00 UTC to first Sunday of November 09:00 UTC.
  DateTime nthSunday(int month, int n) {
    var d = DateTime.utc(u.year, month, 1);
    while (d.weekday != DateTime.sunday) {
      d = d.add(const Duration(days: 1));
    }
    return d.add(Duration(days: 7 * (n - 1)));
  }

  final start = nthSunday(3, 2).add(const Duration(hours: 10));
  final end = nthSunday(11, 1).add(const Duration(hours: 9));
  return !u.isBefore(start) && u.isBefore(end);
}

String _day(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// When the free Gemini quota is next reset, in the phone's local time.
DateTime nextFreeReset([DateTime? now]) {
  final u = (now ?? DateTime.now()).toUtc();
  final p = pacificNow(u);
  final offset = p.difference(u); // -7 or -8 hours, as a duration
  final nextMidnightPacific = DateTime.utc(p.year, p.month, p.day + 1);
  return nextMidnightPacific.subtract(offset).toLocal();
}

/// Money a provider has left: what the user said they had at [since].
/// [base] is what had already been spent with it earlier that day, which
/// the credit already reflects.
class Credit {
  Credit(this.amount, this.since, [this.base = 0]);
  final double amount;
  final DateTime since;
  final double base;

  Map<String, dynamic> toJson() => {
    'amount': amount,
    'since': since.millisecondsSinceEpoch,
    'base': base,
  };

  static Credit? fromJson(Object? j) {
    if (j is! Map) return null;
    final a = (j['amount'] as num?)?.toDouble();
    final s = j['since'] as int?;
    if (a == null || s == null) return null;
    return Credit(
      a,
      DateTime.fromMillisecondsSinceEpoch(s),
      (j['base'] as num?)?.toDouble() ?? 0,
    );
  }
}

/// One day's use of one provider.
class DayUse {
  DayUse({
    this.cost = 0,
    this.requests = 0,
    this.audioSec = 0,
    this.inTok = 0,
    this.outTok = 0,
  });
  double cost;
  int requests;
  double audioSec;
  int inTok;
  int outTok;

  Map<String, dynamic> toJson() => {
    'c': cost,
    'r': requests,
    'a': audioSec,
    'i': inTok,
    'o': outTok,
  };

  static DayUse fromJson(Map j) => DayUse(
    cost: (j['c'] as num?)?.toDouble() ?? 0,
    requests: (j['r'] as num?)?.toInt() ?? 0,
    audioSec: (j['a'] as num?)?.toDouble() ?? 0,
    inTok: (j['i'] as num?)?.toInt() ?? 0,
    outTok: (j['o'] as num?)?.toInt() ?? 0,
  );
}

/// Raised before a meeting is sent to an AI when a limit the user set (or
/// the free quota) would be passed. [code] is a translation key.
class UsageLimitException implements Exception {
  UsageLimitException(this.code, [this.detail = '']);
  final String code;
  final String detail;

  @override
  String toString() => '$code $detail'.trim();
}

/// Counts what each AI provider was asked to do and what it likely cost,
/// and holds the user's spending limits. Everything stays on the phone.
class Usage extends ChangeNotifier {
  Usage._();
  static final Usage instance = Usage._();

  SharedPreferences? _prefs;

  /// "yyyy-mm-dd|provider" (local day) -> use.
  Map<String, DayUse> days = {};

  /// Meetings sent for transcription, per local day.
  Map<String, int> meetingsPerDay = {};

  /// Requests to Gemini on the current Pacific day (the free quota's day).
  String geminiQuotaDay = '';
  int geminiQuotaUsed = 0;

  /// Limits. 0 means no limit.
  double monthlyBudget = 0;
  int dailyMeetings = 0;

  /// Requests a day the free Gemini key allows (see aistudio.google.com/rate-limit).
  int freeDailyRequests = 20;

  /// Credit the user has with each paid provider.
  Map<String, Credit> credits = {};

  static const _keepDays = 400;

  Future<void> load() async {
    final p = _prefs = await SharedPreferences.getInstance();
    try {
      final j = jsonDecode(p.getString('usageDays') ?? '{}') as Map;
      days = {
        for (final e in j.entries) '${e.key}': DayUse.fromJson(e.value as Map),
      };
    } catch (_) {
      days = {};
    }
    try {
      final j = jsonDecode(p.getString('usageMeetings') ?? '{}') as Map;
      meetingsPerDay = {
        for (final e in j.entries) '${e.key}': (e.value as num).toInt(),
      };
    } catch (_) {
      meetingsPerDay = {};
    }
    try {
      final j = jsonDecode(p.getString('usageCredits') ?? '{}') as Map;
      credits = {
        for (final e in j.entries) '${e.key}': ?Credit.fromJson(e.value),
      };
    } catch (_) {
      credits = {};
    }
    geminiQuotaDay = p.getString('geminiQuotaDay') ?? '';
    geminiQuotaUsed = p.getInt('geminiQuotaUsed') ?? 0;
    monthlyBudget = p.getDouble('monthlyBudget') ?? 0;
    dailyMeetings = p.getInt('dailyMeetings') ?? 0;
    freeDailyRequests = p.getInt('freeDailyRequests') ?? 20;
    notifyListeners();
  }

  Future<void> _save() async {
    final p = _prefs;
    if (p == null) return;
    // Drop days older than about a year.
    final cutoff = _day(
      DateTime.now().subtract(const Duration(days: _keepDays)),
    );
    days.removeWhere((k, _) => k.compareTo(cutoff) < 0);
    meetingsPerDay.removeWhere((k, _) => k.compareTo(cutoff) < 0);
    await p.setString(
      'usageDays',
      jsonEncode({for (final e in days.entries) e.key: e.value.toJson()}),
    );
    await p.setString('usageMeetings', jsonEncode(meetingsPerDay));
    await p.setString(
      'usageCredits',
      jsonEncode({for (final e in credits.entries) e.key: e.value.toJson()}),
    );
    await p.setString('geminiQuotaDay', geminiQuotaDay);
    await p.setInt('geminiQuotaUsed', geminiQuotaUsed);
    await p.setDouble('monthlyBudget', monthlyBudget);
    await p.setInt('dailyMeetings', dailyMeetings);
    await p.setInt('freeDailyRequests', freeDailyRequests);
    notifyListeners();
  }

  /// Whether Gemini is used on the free key: then nothing is charged.
  bool Function() geminiIsFree = () => false;

  /// Records one finished request. [audioSec] is the audio AssemblyAI
  /// or Soniox billed, the tokens are what the provider reported.
  Future<void> record(
    String provider, {
    String model = '',
    int inTok = 0,
    int outTok = 0,
    double audioSec = 0,
  }) async {
    final now = DateTime.now();
    double cost;
    if (_perHour[provider] case final perHour?) {
      cost = audioSec / 3600 * perHour;
    } else if (provider == 'gemini' && geminiIsFree()) {
      cost = 0;
    } else {
      final p = tokenPrice(provider, model, now);
      cost = (inTok * p.input + outTok * p.output) / 1e6;
    }
    final d = days.putIfAbsent('${_day(now)}|$provider', DayUse.new);
    d.cost += cost;
    d.requests += 1;
    d.inTok += inTok;
    d.outTok += outTok;
    if (provider == 'gemini') {
      _rollQuotaDay();
      geminiQuotaUsed += 1;
    }
    await _save();
  }

  void _rollQuotaDay() {
    final today = _day(pacificNow());
    if (geminiQuotaDay != today) {
      geminiQuotaDay = today;
      geminiQuotaUsed = 0;
    }
  }

  /// Gemini said the free daily quota is used up: show it as used.
  Future<void> markFreeQuotaUsed() async {
    _rollQuotaDay();
    if (geminiQuotaUsed < freeDailyRequests) {
      geminiQuotaUsed = freeDailyRequests;
    }
    await _save();
  }

  int get freeRequestsLeft {
    _rollQuotaDay();
    return (freeDailyRequests - geminiQuotaUsed).clamp(0, 1 << 30);
  }

  Future<void> countMeeting() async {
    final k = _day(DateTime.now());
    meetingsPerDay[k] = (meetingsPerDay[k] ?? 0) + 1;
    await _save();
  }

  int get meetingsToday => meetingsPerDay[_day(DateTime.now())] ?? 0;

  Iterable<MapEntry<String, DayUse>> _since(DateTime from, [String? provider]) {
    final f = _day(from);
    return days.entries.where((e) {
      final parts = e.key.split('|');
      return parts[0].compareTo(f) >= 0 &&
          (provider == null || parts[1] == provider);
    });
  }

  double spentSince(DateTime from, [String? provider]) =>
      _since(from, provider).fold(0.0, (a, e) => a + e.value.cost);

  double get spentToday => spentSince(DateTime.now());

  double get spentThisMonth {
    final n = DateTime.now();
    return spentSince(DateTime(n.year, n.month));
  }

  double? get budgetLeft => monthlyBudget > 0
      ? (monthlyBudget - spentThisMonth).clamp(0, double.infinity).toDouble()
      : null;

  /// Credit left with [provider], or null when the user did not set one.
  /// Use counts from the moment the credit was entered.
  double? creditLeft(String provider) {
    final c = credits[provider];
    if (c == null) return null;
    return (c.amount - (spentSince(c.since, provider) - c.base))
        .clamp(0, double.infinity)
        .toDouble();
  }

  /// Cost of one hour of meeting with [provider], from this phone's history
  /// of the last 60 days once there is at least half an hour of it,
  /// otherwise [fallback] (from list prices).
  double costPerHour(String provider, double fallback) {
    final uses = _since(
      DateTime.now().subtract(const Duration(days: 60)),
      provider,
    ).map((e) => e.value);
    final hours = uses.fold(0.0, (a, d) => a + d.audioSec) / 3600;
    final cost = uses.fold(0.0, (a, d) => a + d.cost);
    if (hours >= 0.5 && cost > 0) return cost / hours;
    return fallback;
  }

  /// Notes the length of a meeting each of [providers] worked on, so the
  /// cost per hour of meeting can be learned.
  Future<void> recordMeeting(
    Iterable<String> providers,
    double audioSec,
  ) async {
    if (audioSec <= 0) return;
    final today = _day(DateTime.now());
    for (final p in providers.toSet()) {
      days.putIfAbsent('$today|$p', DayUse.new).audioSec += audioSec;
    }
    await _save();
  }

  /// Live transcription of [audioSec] seconds at [perHour] list price
  /// (Gemini on a free key costs nothing).
  Future<void> recordLive(
    String provider,
    double audioSec,
    double perHour,
  ) async {
    if (audioSec <= 0) return;
    final d = days.putIfAbsent('${_day(DateTime.now())}|$provider', DayUse.new);
    d.cost += provider == 'gemini' && geminiIsFree()
        ? 0
        : audioSec / 3600 * perHour;
    d.requests += 1;
    if (provider == 'gemini') {
      _rollQuotaDay();
      geminiQuotaUsed += 1;
    }
    await _save();
  }

  /// Hours of meetings that [money] pays for at [perHour].
  static double hoursFor(double money, double perHour) =>
      perHour <= 0 ? double.infinity : money / perHour;

  Future<void> setMonthlyBudget(double v) async {
    monthlyBudget = v < 0 ? 0 : v;
    await _save();
  }

  Future<void> setDailyMeetings(int v) async {
    dailyMeetings = v < 0 ? 0 : v;
    await _save();
  }

  Future<void> setFreeDailyRequests(int v) async {
    freeDailyRequests = v <= 0 ? 20 : v;
    await _save();
  }

  /// Sets what the user has left with [provider] today; null or 0 clears it.
  Future<void> setCredit(String provider, double? amount) async {
    if (amount == null || amount <= 0) {
      credits.remove(provider);
    } else {
      final now = DateTime.now();
      credits[provider] = Credit(amount, now, spentSince(now, provider));
    }
    await _save();
  }

  /// Whether the month's budget or the credit with [provider] is used up.
  bool overLimit(String provider, {required bool free}) =>
      !free &&
      ((monthlyBudget > 0 && spentThisMonth >= monthlyBudget) ||
          (creditLeft(provider) ?? 1) <= 0);

  /// Throws [UsageLimitException] when processing a meeting now would pass
  /// a limit. [requests] is how many Gemini requests the run needs, [free]
  /// whether the app is in free mode, [providers] the paid providers used.
  void check({
    required bool free,
    required bool newMeeting,
    required int requests,
    required Iterable<String> providers,
  }) {
    if (newMeeting && dailyMeetings > 0 && meetingsToday >= dailyMeetings) {
      throw UsageLimitException('limit_meetings_day', '$dailyMeetings');
    }
    if (free) {
      if (freeRequestsLeft < requests) {
        throw UsageLimitException('limit_free_day');
      }
      return;
    }
    if (monthlyBudget > 0 && spentThisMonth >= monthlyBudget) {
      throw UsageLimitException(
        'limit_budget',
        '\$${monthlyBudget.toStringAsFixed(2)}',
      );
    }
    for (final p in providers) {
      final left = creditLeft(p);
      if (left != null && left <= 0) {
        throw UsageLimitException('limit_credit', providerLabel(p));
      }
    }
  }

  @visibleForTesting
  void reset() {
    days = {};
    meetingsPerDay = {};
    credits = {};
    geminiQuotaDay = '';
    geminiQuotaUsed = 0;
    monthlyBudget = 0;
    dailyMeetings = 0;
    freeDailyRequests = 20;
  }
}
