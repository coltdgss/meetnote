/// The subscription and extra minutes in Google Play (commercial edition). Play shows the
/// price and takes the payment; our server asks Play whether it is real
/// before anything opens.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

import 'account.dart';
import 'http_util.dart';

/// The subscription product in Play Console, with base plans [PlanPeriod].
const proProductId = 'meetnote_pro';

/// One-time products with extra AI minutes for subscribers start with this.
/// The server says which there are and how many minutes each adds.
const packProductPrefix = 'meetnote_minutes_';

enum PlanPeriod { monthly, yearly }

/// One way to subscribe, with the price as Play shows it.
class PlanOffer {
  const PlanOffer({
    required this.period,
    required this.price,
    required this.micros,
    required this.currency,
    this.trialDays = 0,
    this.product,
  });

  final PlanPeriod period;

  /// "$9.99", in the customer's own currency; what each period costs.
  final String price;
  final int micros;
  final String currency;

  /// Free days before the first charge; 0 when this customer gets none.
  final int trialDays;
  final GooglePlayProductDetails? product;

  /// What a month costs, in millionths.
  double get perMonth => period == PlanPeriod.yearly ? micros / 12 : micros / 1;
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

/// The offer to show for each base plan: the one with a free trial when
/// Play offers it to this customer, else the plain price. An introductory
/// price is left out, because the screen promises one price.
List<PlanOffer> offersFrom(Iterable<ProductDetails> products) {
  final best = <PlanPeriod, PlanOffer>{};
  for (final p in products) {
    if (p is! GooglePlayProductDetails || p.id != proProductId) continue;
    final i = p.subscriptionIndex;
    if (i == null) continue;
    final o = p.productDetails.subscriptionOfferDetails![i];
    final period = PlanPeriod.values
        .where((e) => e.name == o.basePlanId)
        .firstOrNull;
    if (period == null) continue;
    final phases = o.pricingPhases;
    final trial = phases.first.priceAmountMicros == 0 ? phases.first : null;
    if (phases.length != (trial == null ? 1 : 2)) continue;
    final offer = PlanOffer(
      period: period,
      price: phases.last.formattedPrice,
      micros: phases.last.priceAmountMicros,
      currency: phases.last.priceCurrencyCode,
      trialDays: trial == null
          ? 0
          : isoDays(trial.billingPeriod) *
                (trial.billingCycleCount < 1 ? 1 : trial.billingCycleCount),
      product: p,
    );
    if (offer.trialDays >= (best[period]?.trialDays ?? 0)) best[period] = offer;
  }
  return [for (final p in PlanPeriod.values) ?best[p]];
}

/// What a purchase came to, for the plans screen to tell the customer.
enum BuyResult {
  /// Pro is open.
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
  failed,
}

/// The part of the store the app uses, replaceable in tests.
abstract class PlanStore {
  Stream<List<PurchaseDetails>> get purchases;
  Future<List<PlanOffer>> offers();
  Future<void> buy(PlanOffer offer);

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
  Future<List<PlanOffer>> offers() async {
    if (!await _iap.isAvailable()) return const [];
    final r = await _iap.queryProductDetails({proProductId});
    if (r.error != null) throw r.error!;
    return offersFrom(r.productDetails);
  }

  @override
  Future<void> buy(PlanOffer offer) async {
    final p = offer.product!;
    await _iap.buyNonConsumable(
      purchaseParam: GooglePlayPurchaseParam(
        productDetails: p,
        offerToken: p.offerToken,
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
  /// this install does not have Pro yet.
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

  Future<List<PlanOffer>> offers() => _store.offers();

  Future<void> buy(PlanOffer o) => _store.buy(o);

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
      final sub = p.productID == proProductId;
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
                Account.instance.isPro) {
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
            : s.pro
            ? BuyResult.done
            : BuyResult.failed,
      );
    } on ApiException catch (e) {
      debugPrint('purchase not verified: $e');
      _results.add(
        e.status != 402
            ? BuyResult.unchecked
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
