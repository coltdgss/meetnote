/// The commercial edition. Run with:
/// flutter test --dart-define=MEETNOTE_PLAY=true test/play
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/brand.dart';
import 'package:meetnote/edition.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/legal.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/consent_check.dart';
import 'package:meetnote/screens/legal_screen.dart';
import 'package:meetnote/screens/plans_screen.dart';
import 'package:meetnote/screens/ready_tips.dart';
import 'package:meetnote/screens/settings_screen.dart';
import 'package:meetnote/services/account.dart';
import 'package:meetnote/services/billing.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/llm.dart';
import 'package:meetnote/services/local_speech.dart';
import 'package:meetnote/services/usage.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> me({
  String plan = 'free',
  int used = 0,
  int limit = 0,
  Map<String, dynamic>? subscription,
  bool sales = true,
  int extra = 0,
  bool packs = false,
  bool terms = false,
  DateTime? launch,
}) => {
  'plan': plan,
  'minutes_used': used,
  'minutes_limit': limit,
  'pro_minutes': 450,
  'plus_minutes': 300,
  'launch': launch == null
      ? null
      : {'until': launch.millisecondsSinceEpoch, 'customers': 500},
  'trial_minutes': 120,
  'packs': {'${packProductPrefix}60': 60, pack120: 120, pack300: 300},
  'pack_days': 180,
  'terms': {plusTermProductId: 3},
  'extra_minutes': extra,
  'extra_expires_at': extra > 0
      ? DateTime.utc(2027, 5, 1, 12).millisecondsSinceEpoch
      : null,
  'resets_at': plan != 'free'
      ? DateTime.utc(2027, 1, 1).millisecondsSinceEpoch
      : null,
  'subscription': subscription,
  'flags': {
    'ai': true,
    'live_notes': plan == 'pro',
    'sales': sales,
    'packs': packs,
    'terms': terms,
  },
};

const pack120 = '${packProductPrefix}120';
const pack300 = '${packProductPrefix}300';

/// Minutes of the pack a purchase [body] names, or null.
int? packExtra(String body) =>
    int.tryParse(RegExp('$packProductPrefix(\\d+)').firstMatch(body)?[1] ?? '');

/// The server: answers and remembers what it was asked.
class FakeServer {
  Map<String, dynamic> plan = me();
  int aiStatus = 200;
  String aiError = 'quota_reached';
  int purchaseStatus = 200;
  String purchaseError = '';
  final asked = <http.Request>[];

  Future<http.Response> call(http.Request r) async {
    asked.add(r);
    http.Response json(Object? body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );
    switch (r.url.path) {
      case '/v1/register':
        return json({'token': 'key-1'});
      case '/v1/me':
        return json(r.method == 'DELETE' ? {'deleted': true} : plan);
      case '/v1/purchases/google':
        if (purchaseStatus != 200) {
          return json({
            'error': {'message': purchaseError},
          }, purchaseStatus);
        }
        if (packExtra(r.body) case final extra?) {
          return json(
            plan = me(
              plan: 'pro',
              used: 450,
              limit: 450,
              extra: extra,
              packs: true,
            ),
          );
        }
        final plus = r.body.contains(plusProductId);
        return json(
          plan = me(plan: plus ? 'plus' : 'pro', limit: plus ? 300 : 450),
        );
      case '/v1/ai':
        return json({
          'error': {'message': aiError},
        }, aiStatus);
    }
    return json({});
  }

  Iterable<String> get paths => asked.map((r) => r.url.path);
}

class FakeStore implements PlanStore {
  final bought = <PlanOffer>[];
  final finished = <PurchaseDetails>[];
  final _stream = StreamController<List<PurchaseDetails>>.broadcast();
  bool noPrices = false;
  int trialDays = 7;
  PurchaseStatus next = PurchaseStatus.purchased;

  /// Whether Play sells Plus too, and has a launch price to give.
  bool plus = true;
  bool intro = true;
  final upgrades = <PlanOffer>[];

  /// The plans bought once that the app asked Play for.
  Map<String, int> asked = const {};

  @override
  Stream<List<PurchaseDetails>> get purchases => _stream.stream;
  @override
  Future<List<PlanOffer>> offers({
    bool launch = false,
    bool trial = true,
    Map<String, int> terms = const {},
  }) async {
    asked = terms;
    if (noPrices) throw StateError('no store');
    PlanOffer offer(PlanTier tier, PlanPeriod period, int now, int later) {
      final cut = launch && intro;
      String usd(int cents) => '\$${(cents / 100).toStringAsFixed(2)}';
      return PlanOffer(
        tier: tier,
        period: period,
        price: usd(cut ? now : later),
        micros: (cut ? now : later) * 10000,
        currency: 'USD',
        trialDays: trial ? trialDays : 0,
        introCount: !cut
            ? 0
            : period == PlanPeriod.yearly
            ? 1
            : 12,
        laterPrice: cut ? usd(later) : null,
      );
    }

    return [
      if (plus) ...[
        offer(PlanTier.plus, PlanPeriod.monthly, 499, 799),
        offer(PlanTier.plus, PlanPeriod.yearly, 4999, 7999),
      ],
      offer(PlanTier.premium, PlanPeriod.monthly, 999, 1599),
      offer(PlanTier.premium, PlanPeriod.yearly, 9999, 15999),
      if (terms.containsKey(plusTermProductId))
        const PlanOffer(
          tier: PlanTier.plus,
          period: PlanPeriod.threeYears,
          price: r'$199.99',
          micros: 199990000,
          currency: 'USD',
        ),
    ];
  }

  @override
  Future<void> buy(PlanOffer offer, {bool upgrade = false}) async {
    (upgrade ? upgrades : bought).add(offer);
    _stream.add([
      PurchaseDetails(
        productID: offer.once ? plusTermProductId : offer.tier.product,
        verificationData: PurchaseVerificationData(
          localVerificationData: '',
          serverVerificationData: 'token-1',
          source: 'google_play',
        ),
        transactionDate: null,
        status: next,
      )..pendingCompletePurchase = true,
    ]);
  }

  final packsBought = <int>[];

  @override
  Future<List<PackOffer>> packs(Map<String, int> sizes) async => [
    for (final (n, price) in [(60, r'$1.49'), (120, r'$2.79'), (300, r'$5.99')])
      if (sizes['$packProductPrefix$n'] == n)
        PackOffer(id: '$packProductPrefix$n', minutes: n, price: price),
  ];
  @override
  Future<void> buyPack(PackOffer offer) async {
    packsBought.add(offer.minutes);
    // As the plugin does: a closed payment sheet names no product.
    send(next == PurchaseStatus.canceled ? '' : offer.id, next);
  }

  void send(String product, PurchaseStatus status) => _stream.add([
    PurchaseDetails(
      productID: product,
      verificationData: PurchaseVerificationData(
        localVerificationData: '',
        serverVerificationData: 'token-2',
        source: 'google_play',
      ),
      transactionDate: null,
      status: status,
    )..pendingCompletePurchase = status == PurchaseStatus.purchased,
  ]);

  /// What Play still holds, handed over when asked.
  List<String> held = [];

  @override
  Future<void> restore() async {
    for (final p in held) {
      send(p, PurchaseStatus.restored);
    }
  }

  @override
  Future<void> finish(PurchaseDetails p) async => finished.add(p);
}

late FakeServer server;
late FakeStore store;

Future<void> start([Map<String, Object> prefs = const {}]) async {
  SharedPreferences.setMockInitialValues({
    'uiLang': 'en',
    'readyTips': true, // Settings keep the last test's value otherwise.
    ...prefs,
  });
  FlutterSecureStorage.setMockInitialValues({});
  server = FakeServer();
  store = FakeStore();
  httpClient = MockClient((r) => server.call(r));
  Billing.makeStore = () => store;
  Billing.instance.reset();
  Account.instance.reset();
  await Settings.instance.load();
  await Account.instance.load();
  await Billing.instance.start();
}

Future<void> show(WidgetTester tester, Widget w, {double scale = 1}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: localeOf(Settings.instance.effectiveUiLang),
      supportedLocales: [for (final c in languageCodes) localeOf(c)],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: w,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await tester.scrollUntilVisible(
    f,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> pickPeriod(WidgetTester tester, String label) async {
  final list = find.byType(Scrollable).first;
  await tester.drag(find.byType(ListView), const Offset(0, 5000));
  await tester.pumpAndSettle();
  final f = find.text(label);
  await tester.scrollUntilVisible(f, 200, scrollable: list);
  await tester.tap(f);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.byKey(const ValueKey('plan_terms')),
    200,
    scrollable: list,
  );
}

String terms(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('plan_terms'))).data!;

/// A subscription as Play lists it: the free time, the launch price and the
/// price after it.
List<GooglePlayProductDetails> playProduct(
  String id,
  Map<String, List<PricingPhaseWrapper>> offers,
) => GooglePlayProductDetails.fromProductDetails(
  ProductDetailsWrapper(
    description: '',
    name: '',
    productId: id,
    productType: ProductType.subs,
    title: '',
    subscriptionOfferDetails: [
      for (final MapEntry(:key, :value) in offers.entries)
        SubscriptionOfferDetailsWrapper(
          basePlanId: key.split('/').first,
          offerId: key,
          offerTags: const [],
          offerIdToken: key,
          pricingPhases: value,
        ),
    ],
  ),
);

PricingPhaseWrapper phase(int dollars, String period, [int cycles = 0]) =>
    PricingPhaseWrapper(
      billingCycleCount: cycles,
      billingPeriod: period,
      formattedPrice: '\$$dollars',
      priceAmountMicros: dollars * 1000000,
      priceCurrencyCode: 'USD',
      recurrenceMode: cycles == 0
          ? RecurrenceMode.infiniteRecurring
          : RecurrenceMode.finiteRecurring,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  if (!isPlayEdition) {
    test('the commercial edition', () {}, skip: 'needs MEETNOTE_PLAY=true');
    return;
  }

  test('languages follow the interface until the customer picks', () async {
    SharedPreferences.setMockInitialValues({});
    final s = Settings.instance;
    await s.load();
    await s.set('uiLang', 'ja');
    expect(s.quickLang, 'ja');
    // Settings shows the same language as the home screen.
    expect(s.meetingLang, 'ja');
    expect(mixParts(s.mixLang), contains('ja'));
    await s.setQuickLang(mixCode(['ko', 'en']));
    await s.set('uiLang', 'de');
    await s.load();
    expect(s.quickLang, mixCode(['ko', 'en']));
    expect(s.meetingLang, s.quickLang);
    expect(s.mixLang, s.quickLang);
  });

  testWidgets('the whole name fits next to the buttons of a narrow phone', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: Brand.theme(Brightness.light),
        home: const Center(child: SizedBox(width: 110, child: BrandTitle())),
      ),
    );
    final box = tester.getRect(find.byType(BrandTitle));
    final name = tester.getRect(find.text(Brand.name));
    expect(name.right, lessThanOrEqualTo(box.right + .1));
  });

  test('the logo in the app and the Android icon have the same colours', () {
    final bars = File('branding/play/icon-foreground.svg').readAsStringSync();
    final android = File(
      'android/app/src/play/res/drawable/ic_launcher_background.xml',
    ).readAsStringSync();
    String hex(Color c) =>
        '#${c.toARGB32().toRadixString(16).substring(2).toUpperCase()}';
    expect(
      RegExp('<rect.*fill="(#[0-9A-F]{6})"').allMatches(bars).map((m) => m[1]),
      Brand.bars.map(hex),
    );
    expect(android, contains('startColor="${hex(Brand.gradientStart)}"'));
    expect(android, contains('endColor="${hex(Brand.gradientEnd)}"'));
  });

  test('no key is needed, and speech stays on the device', () async {
    await start({'plan': 'paid', 'liveStt': 'gemini', 'sttProvider': 'gemini'});
    final s = Settings.instance;
    expect(s.llmChain, [managedProvider]);
    expect(s.effectiveStt, 'local');
    expect(s.effectiveLive, 'local');
    expect(s.cloudLive, isNull);
    for (final k in ApiKey.values) {
      expect(s.hasKey(k), isFalse);
    }
    expect(cloudServices(s), ['Meet Note AI']);
    // Every language that has a pack in the full edition keeps one or is
    // answered with an empty list, never a crash.
    for (final l in ['ja', 'en', 'ko', 'zh', 'de', 'es', 'pt', 'en+ja']) {
      localPacksFor(l);
      expertPacksFor(l);
    }
  });

  test('a report goes to the server without the meeting id in clear', () async {
    await start();
    server.aiStatus = 402;
    final m = Meeting(
      id: 'meeting-42',
      title: 'Budget',
      createdAt: DateTime(2026, 12, 1),
      audioFile: 'a.m4a',
      durationSec: 61,
    );
    await expectLater(
      Analyzer.fromSettings(Settings.instance, meeting: m).requestJson(
        system: 's',
        user: 'u',
        schema: const {'type': 'object'},
        hint: '',
      ),
      throwsA(
        isA<UsageLimitException>().having(
          (e) => '$e',
          'code',
          contains(planLimitCode),
        ),
      ),
    );
    final r = server.asked.firstWhere((r) => r.url.path == '/v1/ai');
    final body = jsonDecode(r.body) as Map;
    expect(body['minutes'], 2);
    expect(r.body.contains('meeting-42'), isFalse);
    expect('${body['meeting']}', matches(r'^[0-9a-f]{16,64}$'));
    expect(r.headers['authorization'], 'Bearer key-1');
  });

  test('usage counts are sent only after the user turned them on', () async {
    await start();
    Account.instance.count('gss_core_action', 'meeting_processed');
    await pumpEventQueue();
    expect(server.paths, isNot(contains('/v1/events')));
    await Account.instance.setShareCounts(true);
    Account.instance.count('gss_core_action', 'meeting_processed');
    await pumpEventQueue();
    expect(server.paths, contains('/v1/events'));
  });

  test('the legal texts describe this edition', () {
    for (final doc in LegalDoc.values) {
      final md = File(doc.asset('ja')).readAsStringSync();
      expect(doc.asset('ja'), 'assets/legal/play/${doc.name}_en.md');
      expect(md.split('\n')[2], contains('Version $legalVersion '));
      expect(md, contains('info@wtemple.app'));
      expect(md, contains('Anthropic'));
      expect(md, contains('CEO Tower'));
      for (final no in ['API key', 'support@wtemple', 'MeetNote', 'AdMob']) {
        expect(md, isNot(contains(no)), reason: '${doc.name}: $no');
      }
      expect(doc.url('ja'), '$accountServer/${doc.name}.html');
      // The published page is built from the same text.
      final page = File('server/public/${doc.name}.html').readAsStringSync();
      for (final b in parseLegal(md).whereType<LegalHeading>()) {
        expect(page, contains(b.text.replaceAll('&', '&amp;')));
      }
    }
  });

  test('the Vietnamese legal texts say the same as the English ones', () {
    for (final name in ['terms', 'privacy', 'support']) {
      List<Type> shape(String lang) => parseLegal(
        File('assets/legal/play/${name}_$lang.md').readAsStringSync(),
      ).map((b) => b.runtimeType).toList();
      expect(shape('vi'), shape('en'), reason: name);
    }
    for (final doc in LegalDoc.values) {
      final path = 'assets/legal/play/${doc.name}_vi.md';
      expect(doc.asset('vi'), path);
      expect(doc.asset('both'), path);
      expect(doc.url('vi'), '$accountServer/${doc.name}-vi.html');
      final md = File(path).readAsStringSync();
      expect(md, contains('Phiên bản $legalVersion '));
      for (final s in ['Soniox', 'Anthropic', 'info@wtemple.app']) {
        expect(md, contains(s), reason: '${doc.name}: $s');
      }
      final page = File('server/public/${doc.name}-vi.html').readAsStringSync();
      for (final b in parseLegal(md).whereType<LegalHeading>()) {
        expect(page, contains(b.text.replaceAll('&', '&amp;')));
      }
    }
    final terms = File(LegalDoc.terms.asset('vi')).readAsStringSync();
    expect(terms, contains('hợp đồng với bạn được lập bằng tiếng Việt'));
    expect(terms, contains('19/2023/QH15'));
  });

  testWidgets('prices, first charge and a free way on are on one screen', (
    tester,
  ) async {
    await start();
    await show(tester, const PlansScreen());
    expect(find.text(t('plan_free_now')), findsOneWidget);
    expect(find.textContaining('AI minutes left'), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('plan_stay')),
      200,
    );
    final day = planDate(DateTime.now().add(const Duration(days: 7)));
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('plan_terms'))).data,
      'Free for 7 days. On $day you pay \$159.99, then \$159.99 every year. '
      'Cancel before $day and you pay nothing.',
    );
    expect(
      find.text('The free trial includes up to 120 AI minutes.'),
      findsOneWidget,
    );
    expect(find.textContaining('To cancel: Google Play'), findsOneWidget);
    expect(find.textContaining('Save 16%', skipOffstage: false), findsWidgets);
    // No launch price is announced by a server that has none.
    expect(find.byKey(const ValueKey('plan_launch')), findsNothing);
    await pickPeriod(tester, 'Monthly');
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('plan_terms'))).data,
      contains(r'then $15.99 every month'),
    );
  });

  testWidgets('buying opens the plan after the server checked it', (
    tester,
  ) async {
    await start();
    await show(tester, const PlansScreen());
    await tapKey(tester, 'plan_buy');
    expect(store.bought.single.period, PlanPeriod.yearly);
    expect(store.finished, hasLength(1));
    expect(Account.instance.isSubscribed, isTrue);
    expect(find.byKey(const ValueKey('plan_buy')), findsNothing);
  });

  test('only offers the screen can explain are taken from Play', () {
    final free = phase(0, 'P1W', 1);
    final products = [
      ...playProduct(plusProductId, {
        'yearly': [phase(80, 'P1Y')],
        'yearly/trial': [free, phase(80, 'P1Y')],
        'yearly/launch': [free, phase(50, 'P1Y', 1), phase(80, 'P1Y')],
        'yearly/two-years': [phase(40, 'P1Y', 2), phase(80, 'P1Y')],
        'monthly': [phase(8, 'P1M')],
        'monthly/launch': [phase(5, 'P1M', 12), phase(8, 'P1M')],
        'monthly/odd': [phase(1, 'P1W', 1), phase(8, 'P1M')],
        'monthly/dearer': [phase(9, 'P1M', 3), phase(8, 'P1M')],
      }),
      ...playProduct(proProductId, {
        'monthly': [phase(16, 'P1M')],
      }),
      ...playProduct('other', {
        'monthly': [phase(1, 'P1M')],
      }),
    ];
    String say(List<PlanOffer> l) => [
      for (final o in l)
        '${o.tier.name} ${o.period.name} ${o.trialDays}d '
            '${o.price}x${o.introCount} ${o.laterPrice ?? '-'}',
    ].join(', ');
    expect(
      say(offersFrom(products)),
      r'plus monthly 0d $8x0 -, plus yearly 7d $80x0 -, premium monthly 0d $16x0 -',
    );
    expect(
      say(offersFrom(products, launch: true)),
      r'plus monthly 0d $5x12 $8, plus yearly 7d $50x1 $80, premium monthly 0d $16x0 -',
    );
    // Who pays already gets no second free week.
    expect(
      say(offersFrom(products, launch: true, trial: false)),
      r'plus monthly 0d $5x12 $8, plus yearly 0d $80x0 -, premium monthly 0d $16x0 -',
    );
  });

  testWidgets('the launch price says its end and the price after it', (
    tester,
  ) async {
    await start();
    final until = DateTime.now().add(const Duration(days: 20));
    server.plan = me(launch: until);
    await show(tester, const PlansScreen());
    final list = find.byType(Scrollable).first;
    Future<String> at(String key) async {
      final f = find.byKey(ValueKey(key));
      await tester.scrollUntilVisible(f, 200, scrollable: list);
      return tester.widget<Text>(f).data!;
    }

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('plan_launch')),
      200,
      scrollable: list,
    );
    final day = planDate(DateTime.now().add(const Duration(days: 7)));
    expect(
      find.text(
        'Launch price until ${planDate(until)} or until the first 500 '
        'customers, whichever comes first',
      ),
      findsOneWidget,
    );
    expect(await at('plan_price_premium'), r'$99.99 a year');
    expect(
      await at('plan_later_premium'),
      r'for the first year, then $159.99 a year',
    );
    await at('plan_terms');
    expect(
      terms(tester),
      'Free for 7 days. On $day you pay \$99.99 for the first year, then '
      '\$159.99 every year. Cancel before $day and you pay nothing.',
    );
    await pickPeriod(tester, 'Monthly');
    await tester.drag(find.byType(ListView), const Offset(0, 5000));
    await tapKey(tester, 'plan_card_plus');
    await at('plan_terms');
    expect(
      terms(tester),
      'Free for 7 days. From $day you pay \$4.99 a month for 12 months, then '
      '\$7.99 every month. Cancel before $day and you pay nothing.',
    );
    await tapKey(tester, 'plan_buy');
    expect(store.bought.single.tier, PlanTier.plus);
    expect(Account.instance.isSubscribed, isTrue);
    expect(Account.instance.isPremium, isFalse);
    await tester.drag(find.byType(ListView), const Offset(0, 3000));
    await tester.pumpAndSettle();
    expect(find.text('Plus is on. Thank you!'), findsOneWidget);
  });

  testWidgets('a launch price that is over is gone everywhere', (tester) async {
    await start();
    server.plan = me(launch: DateTime.now().subtract(const Duration(days: 1)));
    await show(tester, const PlansScreen());
    expect(find.byKey(const ValueKey('plan_launch')), findsNothing);
    expect(
      find.byKey(const ValueKey('plan_later_premium'), skipOffstage: false),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox());

    // Announced by the server, but Play has no such offer for this customer.
    await start();
    server.plan = me(launch: DateTime.now().add(const Duration(days: 3)));
    store.intro = false;
    await show(tester, const PlansScreen());
    expect(find.byKey(const ValueKey('plan_launch')), findsNothing);
  });

  testWidgets('without Plus in Play, Premium lists everything', (tester) async {
    await start();
    store.plus = false;
    await show(tester, const PlansScreen());
    expect(
      find.byKey(const ValueKey('plan_card_plus'), skipOffstage: false),
      findsNothing,
    );
    expect(find.text('Everything in Plus', skipOffstage: false), findsNothing);
    await tapKey(tester, 'plan_buy');
    expect(store.bought.single.tier, PlanTier.premium);
  });

  testWidgets('Plus can go up to Premium, paid today and with no free week', (
    tester,
  ) async {
    Map<String, dynamic> plus({bool trial = false, String state = 'active'}) =>
        me(
          plan: 'plus',
          limit: 300,
          subscription: {
            'product': plusProductId,
            'state': state,
            'expires_at': DateTime.utc(2027, 5, 1, 12).millisecondsSinceEpoch,
            'auto_renew': true,
            'trial': trial,
          },
        );
    for (final p in [plus(trial: true), plus(state: 'in_grace_period')]) {
      await start();
      server.plan = p;
      await show(tester, const PlansScreen());
      expect(
        find.byKey(const ValueKey('plan_card_premium'), skipOffstage: false),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
    }
    await start();
    server.plan = plus();
    await show(tester, const PlansScreen());
    expect(planSummary(), 'Plus · 300 of 300 AI minutes left');
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('plan_upgrade')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.byKey(const ValueKey('plan_card_plus'), skipOffstage: false),
      findsNothing,
    );
    expect(terms(tester), r'You pay $159.99 today, then $159.99 every year.');
    expect(find.text(t('plan_upgrade_note')), findsOneWidget);
    await tapKey(tester, 'plan_upgrade');
    expect(store.bought, isEmpty);
    expect(store.upgrades.single.tier, PlanTier.premium);
    expect(Account.instance.isPremium, isTrue);
  });

  testWidgets('Plus for three years: paid once, nothing renews', (
    tester,
  ) async {
    await start();
    server.plan = me(terms: true);
    await show(tester, const PlansScreen());
    await pickPeriod(tester, '3 years');
    final now = DateTime.now();
    final end = planDate(DateTime(now.year + 3, now.month, now.day));
    expect(
      terms(tester),
      'You pay \$199.99 once, today. The plan works until $end.',
    );
    final all = find.byType(Text, skipOffstage: false);
    final texts = [for (final e in tester.widgetList<Text>(all)) e.data ?? ''];
    expect(texts.join('\n'), contains('It does not renew'));
    expect(texts.join('\n'), isNot(contains('Renews by itself')));
    expect(
      find.byKey(const ValueKey('plan_card_premium'), skipOffstage: false),
      findsNothing,
    );
    await tapKey(tester, 'plan_buy');
    expect(store.bought.single.once, isTrue);
    expect(Account.instance.state!.plan, 'plus');
  });

  testWidgets('Plus for three years is not offered when it is not on sale', (
    tester,
  ) async {
    await start();
    await show(tester, const PlansScreen());
    expect(store.asked, isEmpty);
    expect(find.text('3 years', skipOffstage: false), findsNothing);
  });

  testWidgets('who has three years sees the last day, and no way to change', (
    tester,
  ) async {
    await start();
    final end = DateTime.utc(2030, 1, 10, 12);
    server.plan = me(
      plan: 'plus',
      limit: 300,
      terms: true,
      subscription: {
        'product': plusTermProductId,
        'state': 'active',
        'expires_at': end.millisecondsSinceEpoch,
        'auto_renew': false,
        'trial': false,
      },
    );
    await show(tester, const PlansScreen());
    expect(
      find.text(
        'Plus works until ${planDate(end.toLocal())} and does not renew',
      ),
      findsOneWidget,
    );
    for (final k in ['plan_upgrade', 'plan_buy', 'plan_manage']) {
      expect(find.byKey(ValueKey(k), skipOffstage: false), findsNothing);
    }
  });

  test('of the plans bought once only three years of Plus are taken', () {
    GooglePlayProductDetails once(String id) =>
        GooglePlayProductDetails.fromProductDetails(
          ProductDetailsWrapper(
            description: '',
            name: '',
            productId: id,
            productType: ProductType.inapp,
            title: '',
            oneTimePurchaseOfferDetails:
                const OneTimePurchaseOfferDetailsWrapper(
                  formattedPrice: '3.600.000 ₫',
                  priceAmountMicros: 3600000000000,
                  priceCurrencyCode: 'VND',
                ),
          ),
        ).single;
    final products = [once('meetnote_plus_5y'), once(plusTermProductId)];
    const all = {plusTermProductId: 3, 'meetnote_plus_5y': 5};
    final o = termOffersFrom(products, all).single;
    expect(
      (o.tier, o.period, o.price),
      (PlanTier.plus, PlanPeriod.threeYears, '3.600.000 ₫'),
    );
    expect(o.perMonth / 1e6, 100000);
    expect(termOffersFrom(products, const {}), isEmpty);
    expect(termOffersFrom(products, const {plusTermProductId: 4}), isEmpty);
    expect(offersFrom(products), isEmpty);
  });

  test('only Premium lists online translation', () async {
    await start();
    final s = PlanState.fromJson({
      ...me(),
      'listen': {'offered': true},
    });
    final plus = planFeatures(PlanTier.plus, s);
    expect(plus, contains(t('plan_f_translate_device')));
    expect(plus, isNot(contains(t('plan_f_translate'))));
    for (final hasPlus in [true, false]) {
      expect(
        planFeatures(PlanTier.premium, s, hasPlus: hasPlus),
        contains(t('plan_f_translate')),
      );
    }
  });

  testWidgets('a part only Premium has leads to the plans', (tester) async {
    await start();
    await show(tester, const Scaffold(body: PremiumPartCard()));
    expect(find.text('This part comes with Premium.'), findsOneWidget);
    await tester.tap(find.text(t('plan_see')));
    await tester.pumpAndSettle();
    expect(find.byType(PlansScreen), findsOneWidget);
  });

  testWidgets('an unpaid or uncheckable purchase is not finished', (
    tester,
  ) async {
    for (final (status, error, note) in [
      (402, 'purchase_not_active', 'plan_pending'),
      (503, 'purchases_not_configured', 'plan_unchecked'),
      (409, 'too_many_devices', 'plan_devices'),
    ]) {
      await start();
      server
        ..purchaseStatus = status
        ..purchaseError = error;
      await show(tester, const PlansScreen());
      await tapKey(tester, 'plan_buy');
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(store.finished, isEmpty);
      expect(Account.instance.isSubscribed, isFalse);
      await tester.drag(find.byType(ListView), const Offset(0, 3000));
      await tester.pumpAndSettle();
      expect(
        find.text(t(note).replaceAll('{plan}', 'Premium')),
        findsOneWidget,
        reason: error,
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('no store, no sales and a failed payment are explained', (
    tester,
  ) async {
    await start();
    store.noPrices = true;
    await show(tester, const PlansScreen());
    await tester.scrollUntilVisible(find.text(t('plan_no_prices')), 200);
    expect(find.byKey(const ValueKey('plan_buy')), findsNothing);
    await tester.pumpWidget(const SizedBox());

    await start();
    server.plan = me(sales: false);
    await show(tester, const PlansScreen());
    await tester.scrollUntilVisible(find.text(t('plan_sales_off')), 200);
    await tester.pumpWidget(const SizedBox());

    await start();
    server.plan = me(
      plan: 'pro',
      limit: 450,
      subscription: {
        'state': 'in_grace_period',
        'expires_at': DateTime.utc(2027, 1, 5, 12).millisecondsSinceEpoch,
        'auto_renew': true,
        'trial': false,
      },
    );
    await show(tester, const PlansScreen());
    expect(find.textContaining('Premium still works until'), findsOneWidget);
    expect(find.byKey(const ValueKey('plan_fix')), findsOneWidget);
    expect(find.byKey(const ValueKey('plan_manage')), findsOneWidget);
  });

  Map<String, dynamic> failing(String state) => me(
    plan: state == 'on_hold' ? 'free' : 'pro',
    limit: state == 'on_hold' ? 0 : 450,
    subscription: {
      'state': state,
      'expires_at': DateTime.utc(2027, 1, 5, 12).millisecondsSinceEpoch,
      'auto_renew': true,
      'trial': false,
    },
  );
  const tips = Scaffold(body: SingleChildScrollView(child: ReadyTipsCard()));

  testWidgets('a failed payment is said on the home screen until it is fixed', (
    tester,
  ) async {
    final grace = find.byKey(const ValueKey('tip_pay_grace'));
    final hold = find.byKey(const ValueKey('tip_pay_hold'));
    // Also for somebody who turned the other tips off.
    await start({'readyTips': false});
    server.plan = me(plan: 'pro', limit: 450);
    await Account.instance.refresh();
    await show(tester, tips);
    expect(find.byKey(const ValueKey('ready_tips')), findsNothing);

    server.plan = failing('in_grace_period');
    await Account.instance.refresh();
    await tester.pumpAndSettle();
    expect(grace, findsOneWidget);
    expect(find.textContaining('until Jan 5, 2027'), findsOneWidget);
    expect(find.text(t('plan_fix_payment')), findsOneWidget);

    // Put off: quiet for a day, but said again once Pro has stopped.
    await tester.tap(find.text(t('tip_later')));
    await tester.pumpAndSettle();
    expect(grace, findsNothing);
    server.plan = failing('on_hold');
    await Account.instance.refresh();
    await tester.pumpAndSettle();
    expect(hold, findsOneWidget);

    // Back from Google Play with the payment put right.
    server.plan = me(plan: 'pro', limit: 450);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(hold, findsNothing);
  });

  testWidgets('on hold, the way out is the payment and not a new plan', (
    tester,
  ) async {
    await start();
    server.plan = failing('on_hold');
    await show(
      tester,
      const Scaffold(body: SingleChildScrollView(child: ReadyTipsCard(max: 9))),
    );
    await Account.instance.refresh();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tip_pay_hold')), findsOneWidget);
    expect(find.byKey(const ValueKey('tip_plan_out')), findsNothing);
  });

  testWidgets('the home screen does not register an install by itself', (
    tester,
  ) async {
    await start();
    server.asked.clear();
    await show(tester, tips);
    expect(server.asked, isEmpty);
  });

  testWidgets('the payment tip fits large text in every language', (
    tester,
  ) async {
    for (final l in ['en', 'vi', 'ja', 'ko', 'zh', 'de', 'es', 'pt']) {
      for (final state in ['in_grace_period', 'on_hold']) {
        await start({'uiLang': l});
        server.plan = failing(state);
        await Account.instance.refresh();
        await show(tester, tips, scale: 1.5);
        expect(find.text(t('plan_fix_payment')), findsOneWidget, reason: l);
        expect(tester.takeException(), isNull, reason: '$l $state');
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  // Language packs are missing in tests too: show every tip.
  const all = Scaffold(
    body: SingleChildScrollView(child: ReadyTipsCard(max: 9)),
  );
  Map<String, dynamic> few(int left, {bool packs = true}) =>
      me(plan: 'pro', used: 450 - left, limit: 450, packs: packs);

  testWidgets('extra minutes: the price and the end before, then one tap', (
    tester,
  ) async {
    await start();
    server.plan = few(0);
    await show(tester, const PlansScreen());
    final until = planDate(DateTime.now().add(const Duration(days: 180)));
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('pack_desc'))).data,
      'You pay once; nothing renews. Extra minutes are used after your monthly '
      'minutes, work while you have a paid plan and are valid until $until.',
    );
    for (final x in [
      r'Buy 60 minutes · $1.49',
      r'Buy 120 minutes · $2.79',
      r'Buy 300 minutes · $5.99',
    ]) {
      expect(find.text(x, skipOffstage: false), findsOneWidget);
    }
    expect(Account.instance.outOfMinutes, isTrue);
    await tapKey(tester, 'pack_buy_120');
    expect(store.packsBought, [120]);
    final r = server.asked.lastWhere((r) => r.url.path.contains('purchases'));
    expect(jsonDecode(r.body), {'token': 'token-2', 'product': pack120});
    // The server tells Play, not the phone.
    expect(store.finished, isEmpty);
    expect(Account.instance.outOfMinutes, isFalse);
    expect(Account.instance.state!.left, 120);
    await tester.drag(find.byType(ListView), const Offset(0, 3000));
    await tester.pumpAndSettle();
    expect(find.text('120 AI minutes added. Thank you!'), findsOneWidget);
    expect(find.textContaining('120 extra minutes, valid'), findsOneWidget);
    expect(planSummary(), 'Premium · 0 of 450 AI minutes left + 120 extra');
  });

  testWidgets('closing the payment sheet lets the customer try again', (
    tester,
  ) async {
    await start();
    server.plan = few(10);
    store.next = PurchaseStatus.canceled;
    await show(tester, const PlansScreen());
    await tapKey(tester, 'pack_buy_60');
    await tapKey(tester, 'pack_buy_300');
    expect(store.packsBought, [60, 300]);
    expect(find.byKey(const ValueKey('plan_note')), findsNothing);
  });

  testWidgets('extra minutes are not offered when they are not on sale', (
    tester,
  ) async {
    await start();
    server.plan = few(0, packs: false);
    await show(tester, const PlansScreen());
    expect(find.byKey(const ValueKey('pack_card')), findsNothing);
  });

  test('a paid pack the server missed is added at the next start', () async {
    await start();
    server.plan = few(0);
    await Account.instance.refresh();
    server.asked.clear();
    Billing.instance.reset();
    store.held = [pack300, proProductId];
    await Billing.instance.start();
    await pumpEventQueue();
    // The subscription is known already: only the pack is checked.
    expect(server.paths.where((p) => p.contains('purchases')), hasLength(1));
    expect(Account.instance.state!.extra, 300);
  });

  test('extra minutes wait while there is no paid Pro', () async {
    await start();
    server.plan = me(extra: 300);
    await Account.instance.refresh();
    expect(Account.instance.outOfMinutes, isTrue);
  });

  testWidgets('few minutes left is said once, none left stays', (tester) async {
    await start();
    server.plan = few(40);
    await show(tester, all);
    // The card's first look waits for files, which a test never reads.
    await Account.instance.refresh();
    await tester.pumpAndSettle();
    expect(find.text('40 AI minutes left'), findsOneWidget);
    await tester.tap(find.text(t('tip_later')).last);
    await tester.pumpAndSettle();
    server.plan = few(20);
    await Account.instance.refresh();
    await tester.pumpAndSettle();
    expect(find.text('20 AI minutes left'), findsNothing);
    server.plan = few(0);
    await Account.instance.refresh();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tip_plan_out')), findsOneWidget);
    expect(find.textContaining('or buy extra minutes now'), findsOneWidget);
  });

  testWidgets('extra minutes fit large text in every language', (tester) async {
    for (final l in ['en', 'vi', 'ja', 'ko', 'zh', 'de', 'es', 'pt']) {
      await start({'uiLang': l});
      server.plan = few(30);
      await show(tester, all, scale: 1.5);
      // The card's first look waits for files, which a test never reads.
      await Account.instance.refresh();
      await tester.pumpAndSettle();
      expect(find.text(t('plan_more')), findsOneWidget, reason: l);
      await tester.pumpWidget(const SizedBox());
      await show(tester, const PlansScreen(), scale: 1.5);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('pack_buy_300')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull, reason: l);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('plans fit a narrow phone with large text in every language', (
    tester,
  ) async {
    for (final l in ['en', 'vi', 'ja', 'ko', 'zh', 'de', 'es', 'pt']) {
      await start({'uiLang': l});
      server.plan = me(
        launch: DateTime.now().add(const Duration(days: 9)),
        terms: true,
      );
      await show(tester, const PlansScreen(), scale: 1.5);
      await pickPeriod(tester, t('plan_3y'));
      for (final e in tester.widgetList<Text>(
        find.byType(Text, skipOffstage: false),
      )) {
        expect(e.data ?? '', isNot(contains('{')), reason: l);
      }
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('plan_privacy_link')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull, reason: l);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a report that waits offers plans, then the report', (
    tester,
  ) async {
    await start();
    var written = 0;
    Account.instance.reset(PlanState.fromJson(me()));
    await show(
      tester,
      Scaffold(body: ReportWaitsCard(onWrite: () => written++)),
    );
    expect(find.text(t('plan_wait_pro')), findsOneWidget);
    expect(find.text(t('plan_see')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    Account.instance.reset(PlanState.fromJson(me(plan: 'pro', limit: 120)));
    await show(
      tester,
      Scaffold(body: ReportWaitsCard(onWrite: () => written++)),
    );
    await tester.tap(find.text(t('plan_write_report')));
    expect(written, 1);
  });

  testWidgets('settings never mention a key, and delete server data', (
    tester,
  ) async {
    await start();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter_foreground_task/methods'),
          (call) async => call.method.startsWith('is') ? true : null,
        );
    await Account.instance.refresh();
    await show(tester, const SettingsScreen());
    for (final page in ['language', 'recording', 'minutes', 'people', 'ai']) {
      final row = find.byKey(ValueKey('page_$page'));
      await tester.scrollUntilVisible(
        row,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(
        find.textContaining(RegExp('API|Gemini|OpenAI|Soniox|AssemblyAI')),
        findsNothing,
        reason: page,
      );
      expect(tester.takeException(), isNull, reason: page);
      if (page == 'ai') {
        expect(find.text(t('plan_name_free')), findsOneWidget);
        await tapKey(tester, 'server_delete');
        await tester.tap(find.text(t('delete')).last);
        await tester.pumpAndSettle();
        expect(server.asked.any((r) => r.method == 'DELETE'), isTrue);
      } else {
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
    }
  });

  testWidgets('the first screen states the server and the renewal', (
    tester,
  ) async {
    await start();
    await show(tester, const LegalAcceptScreen());
    expect(find.text('Welcome to Meet Note'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
