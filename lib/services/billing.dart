/// The subscription and extra minutes in Google Play (commercial edition). Play shows the
/// price and takes the payment; our server asks Play whether it is real
/// before anything opens.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

import 'account.dart';
import 'http_util.dart';

/// The subscription products in Play Console, each with base plans
/// [PlanPeriod].
const plusProductId = 'meetnote_plus';
const proProductId = 'meetnote_pro';

/// The Plus plan for three years: a one-time product, because Google Play has
/// no subscription longer than a year. Paid once, never renewed.
const plusTermProductId = 'meetnote_plus_3y';

enum PlanTier {
  plus(plusProductId),
  premium(proProductId);

  const PlanTier(this.product);
  final String product;

  static PlanTier? of(String product) => product == plusTermProductId
      ? plus
      : values.where((e) => e.product == product).firstOrNull;
}

/// One-time products with extra AI minutes for subscribers start with this.
/// The server says which there are and how many minutes each adds.
const packProductPrefix = 'meetnote_minutes_';

enum PlanPeriod {
  monthly(1),
  yearly(12),

  /// Bought once ([plusTermProductId]).
  threeYears(36);

  const PlanPeriod(this.months);
  final int months;
}

/// One way to subscribe, with the prices as Play shows them.
class PlanOffer {
  const PlanOffer({
    this.tier = PlanTier.premium,
    required this.period,
    required this.price,
    required this.micros,
    required this.currency,
    this.trialDays = 0,
    this.introCount = 0,
    this.laterPrice,
    this.product,
  });

  final PlanTier tier;
  final PlanPeriod period;

  /// "$9.99", in the customer's own currency; what each period costs, or
  /// each of the first [introCount] ones.
  final String price;
  final int micros;
  final String currency;

  /// Free days before the first charge; 0 when this customer gets none.
  final int trialDays;

  /// Periods at the launch price; 0 when [price] stays the same. After
  /// them each period costs [laterPrice].
  final int introCount;
  final String? laterPrice;
  bool get launch => introCount > 0;
  final GooglePlayProductDetails? product;

  /// Paid once: nothing renews.
  bool get once => period == PlanPeriod.threeYears;

  /// What a month costs, in millionths.
  double get perMonth => micros / period.months;
}

/// Extra minutes, with the price as Play shows it.
class PackOffer {
  const PackOffer({
    required this.id,
    required this.minutes,
    required this.price,
    this.product,
  });

  /// The product in Play Console.
  final String id;
  final int minutes;
  final String price;
  final ProductDetails? product;
}

/// Days in an ISO 8601 period as Play writes them (P7D, P1W, P1M, P1Y).
int isoDays(String p) {
  final m = RegExp(r'^P(?:(\d+)Y)?(?:(\d+)M)?(?:(\d+)W)?(?:(\d+)D)?$')
      .firstMatch(p);
  if (m == null) return 0;
  int n(int i) => int.parse(m[i] ?? '0');
  return n(1) * 365 + n(2) * 30 + n(3) * 7 + n(4);
}

/// The plans bought once out of [products], as the server's [terms] (years by
/// product) allow. Only what the screen can explain: three years of Plus.
List<PlanOffer> termOffersFrom(
  Iterable<ProductDetails> products,
  Map<String, int> terms,
) => [
  for (final p in products)
    if (p is GooglePlayProductDetails &&
        p.id == plusTermProductId &&
        terms[p.id] == 3 &&
        p.subscriptionIndex == null)
      PlanOffer(
        tier: PlanTier.plus,
        period: PlanPeriod.threeYears,
        price: p.price,
        micros: (p.rawPrice * 1000000).round(),
        currency: p.currencyCode,
        product: p,
      ),
].take(1).toList();

/// The offer to show for each base plan, out of those Play has for this
/// customer: the launch price while there is one ([launch]), then a free
/// trial, else the plain price. An offer of any other shape is left out,
/// because the screen could not say what it costs. [trial] false: no free
/// trial, for a customer who pays already.
List<PlanOffer> offersFrom(
  Iterable<ProductDetails> products, {
  bool launch = false,
  bool trial = true,
}) {
  final best = <(PlanTier, PlanPeriod), PlanOffer>{};
  for (final p in products) {
    if (p is! GooglePlayProductDetails) continue;
    final tier = PlanTier.of(p.id);
    final i = p.subscriptionIndex;
    if (tier == null || i == null) continue;
    final o = p.productDetails.subscriptionOfferDetails![i];
    final period = PlanPeriod.values
        .where((e) => e.name == o.basePlanId)
        .firstOrNull;
    if (period == null) continue;
    final phases = [...o.pricingPhases];
    final free = phases.first.priceAmountMicros == 0
        ? phases.removeAt(0)
        : null;
    if (phases.isEmpty || phases.length > 2) continue;
    final base = phases.last;
    final intro = phases.length == 2 ? phases.first : null;
    if (free != null && !trial) continue;
    if (intro != null &&
        (!launch ||
            intro.billingPeriod != base.billingPeriod ||
            intro.billingCycleCount < 1 ||
            // The screen says "the first year".
            (period == PlanPeriod.yearly && intro.billingCycleCount != 1) ||
            intro.priceAmountMicros >= base.priceAmountMicros)) {
      continue;
    }
    final first = intro ?? base;
    final offer = PlanOffer(
      tier: tier,
      period: period,
      price: first.formattedPrice,
      micros: first.priceAmountMicros,
      currency: first.priceCurrencyCode,
      trialDays: free == null
          ? 0
          : isoDays(free.billingPeriod) *
                (free.billingCycleCount < 1 ? 1 : free.billingCycleCount),
      introCount: intro?.billingCycleCount ?? 0,
      laterPrice: intro == null ? null : base.formattedPrice,
      product: p,
    );
    final was = best[(tier, period)];
    if (was == null ||
        (offer.launch != was.launch
            ? offer.launch
            : offer.trialDays > was.trialDays)) {
      best[(tier, period)] = offer;
    }
  }
  return [
    for (final t in PlanTier.values)
      for (final p in PlanPeriod.values) ?best[(t, p)],
  ];
}

/// What a purchase came to, for the plans screen to tell the customer.
enum BuyResult {
  /// The plan is open.
  done,

  /// Waits for a payment made elsewhere (cash, bank).
  pending,

  /// The same for extra minutes: added, or waiting for the payment.
  packDone,
  packPending,

  /// The customer closed the payment sheet.
  cancelled,

  /// Play has no purchase to restore.
  nothing,

  /// Paid or found, but our server could not check it yet; it is tried
  /// again by itself.
  unchecked,

  /// The plan went to too many devices lately.
  devices,
  failed,
}

/// The part of the store the app uses, replaceable in tests.
abstract class PlanStore {
  Stream<List<PurchaseDetails>> get purchases;

  /// [terms]: the plans that may be bought once, years by product.
  Future<List<PlanOffer>> offers({
    bool launch = false,
    bool trial = true,
    Map<String, int> terms = const {},
  });

  /// [upgrade]: in place of the plan the customer has now.
  Future<void> buy(PlanOffer offer, {bool upgrade = false});

  /// Those of [sizes] (minutes by product) that Play sells to this
  /// customer, the smallest first.
  Future<List<PackOffer>> packs(Map<String, int> sizes);
  Future<void> buyPack(PackOffer offer);
  Future<void> restore();
  Future<void> finish(PurchaseDetails p);
}

class PlayStore implements PlanStore {
  InAppPurchase get _iap => InAppPurchase.instance;

  @override
  Stream<List<PurchaseDetails>> get purchases => _iap.purchaseStream;

  @override
  Future<List<PlanOffer>> offers({
    bool launch = false,
    bool trial = true,
    Map<String, int> terms = const {},
  }) async {
    if (!await _iap.isAvailable()) return const [];
    final r = await _iap.queryProductDetails({
      for (final t in PlanTier.values) t.product,
      ...terms.keys,
    });
    if (r.error != null) throw r.error!;
    return [
      ...offersFrom(r.productDetails, launch: launch, trial: trial),
      ...termOffersFrom(r.productDetails, terms),
    ];
  }

  @override
  Future<void> buy(PlanOffer offer, {bool upgrade = false}) async {
    final p = offer.product!;
    GooglePlayPurchaseDetails? old;
    if (upgrade) {
      final past = await _iap
          .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>()
          .queryPastPurchases();
      // Without it Play would sell a second subscription next to the first.
      old = past.pastPurchases.firstWhere(
        (e) =>
            PlanTier.of(e.productID) != null &&
            e.productID != plusTermProductId &&
            e.productID != p.id,
      );
    }
    await _iap.buyNonConsumable(
      purchaseParam: GooglePlayPurchaseParam(
        productDetails: p,
        offerToken: p.offerToken,
        changeSubscriptionParam: old == null
            ? null
            : ChangeSubscriptionParam(
                oldPurchaseDetails: old,
                // Paid in full today; what is left of the old plan is added
                // as time, so the price shown is the price charged.
                replacementMode: ReplacementMode.chargeFullPrice,
              ),
      ),
    );
  }

  @override
  Future<List<PackOffer>> packs(Map<String, int> sizes) async {
    if (sizes.isEmpty || !await _iap.isAvailable()) return const [];
    final r = await _iap.queryProductDetails(sizes.keys.toSet());
    if (r.error != null) throw r.error!;
    return [
      for (final p in r.productDetails)
        if (sizes[p.id] case final n?)
          PackOffer(id: p.id, minutes: n, price: p.price, product: p),
    ]..sort((a, b) => a.minutes.compareTo(b.minutes));
  }

  /// The server consumes it, after it has added the minutes: consumed here
  /// first, a purchase the server never saw would be lost.
  @override
  Future<void> buyPack(PackOffer offer) => _iap.buyConsumable(
    purchaseParam: GooglePlayPurchaseParam(productDetails: offer.product!),
    autoConsume: false,
  );

  @override
  Future<void> restore() => _iap.restorePurchases();

  @override
  Future<void> finish(PurchaseDetails p) => _iap.completePurchase(p);
}

class Billing {
  Billing._();
  static final Billing instance = Billing._();

  @visibleForTesting
  static PlanStore Function() makeStore = PlayStore.new;

  late PlanStore _store = makeStore();
  StreamSubscription<List<PurchaseDetails>>? _sub;
  final _results = StreamController<BuyResult>.broadcast();

  /// What became of a purchase, also one finished outside the app.
  Stream<BuyResult> get results => _results.stream;

  /// Listens from the start of the app: Play hands over purchases that
  /// were paid while it was closed, such as extra minutes the server could
  /// not check. Also picks up a subscription bought on another phone, when
  /// this install does not have a plan yet.
  Future<void> start() async {
    if (_sub != null) return;
    _sub = _store.purchases.listen(
      _onPurchases,
      onError: (Object e) => debugPrint('purchase stream: $e'),
    );
    try {
      await _store.restore();
    } catch (e) {
      debugPrint('nothing restored at start: $e');
    }
  }

  Future<List<PlanOffer>> offers({
    bool launch = false,
    bool trial = true,
    Map<String, int> terms = const {},
  }) => _store.offers(launch: launch, trial: trial, terms: terms);

  Future<void> buy(PlanOffer o, {bool upgrade = false}) =>
      _store.buy(o, upgrade: upgrade);

  Future<List<PackOffer>> packs(Map<String, int> sizes) => _store.packs(sizes);

  Future<void> buyPack(PackOffer o) => _store.buyPack(o);

  bool _asked = false;

  /// Minutes of the pack added last, for [BuyResult.packDone].
  int packAdded = 0;

  /// "Restore purchase": the result comes on [results].
  Future<void> restore() async {
    _asked = true;
    try {
      await _store.restore();
      // An empty answer may come without any event.
      await Future<void>.delayed(const Duration(seconds: 3));
      if (_asked) _results.add(BuyResult.nothing);
    } catch (e) {
      debugPrint('restore failed: $e');
      _results.add(BuyResult.failed);
    } finally {
      _asked = false;
    }
  }

  Future<void> _onPurchases(List<PurchaseDetails> list) async {
    for (final p in list) {
      final pack = p.productID.startsWith(packProductPrefix);
      final sub = PlanTier.of(p.productID) != null;
      switch (p.status) {
        // Play does not say which product was given up or failed.
        case PurchaseStatus.canceled:
          _results.add(BuyResult.cancelled);
        case PurchaseStatus.error:
          debugPrint('purchase failed: ${p.error?.code}');
          _results.add(BuyResult.failed);
        case _ when !pack && !sub:
          break;
        case PurchaseStatus.pending:
          _results.add(pack ? BuyResult.packPending : BuyResult.pending);
        case PurchaseStatus.purchased || PurchaseStatus.restored:
          if (sub) {
            final asked = _asked;
            _asked = false;
            // Looked up at the start of the app: known already.
            if (p.status == PurchaseStatus.restored &&
                !asked &&
                Account.instance.isSubscribed) {
              break;
            }
          }
          await _verify(p, pack: pack);
      }
    }
  }

  Future<void> _verify(PurchaseDetails p, {required bool pack}) async {
    try {
      final s = await Account.instance.verifyPurchase(
        p.verificationData.serverVerificationData,
        p.productID,
      );
      // Play gives the money back after three days unless it is told the
      // purchase was delivered, so only after the server agreed. For extra
      // minutes the server tells Play itself.
      if (!pack && p.pendingCompletePurchase) await _store.finish(p);
      if (pack) packAdded = s.packSizes[p.productID] ?? 0;
      _results.add(
        pack
            ? BuyResult.packDone
            : s.subscribed
            ? BuyResult.done
            : BuyResult.failed,
      );
    } on ApiException catch (e) {
      debugPrint('purchase not verified: $e');
      _results.add(
        e.message.contains('too_many_devices')
            ? BuyResult.devices
            : e.status != 402
            ? BuyResult.unchecked
            : e.message.contains('purchase_ended')
            ? BuyResult.nothing
            : e.message.contains('purchase_not_active')
            ? (pack ? BuyResult.packPending : BuyResult.pending)
            : BuyResult.failed,
      );
    } catch (e) {
      // Play hands it over again the next time the app starts.
      debugPrint('purchase not verified: $e');
      _results.add(BuyResult.unchecked);
    }
  }

  @visibleForTesting
  void reset() {
    unawaited(_sub?.cancel());
    _sub = null;
    _asked = false;
    _store = makeStore();
  }
}
