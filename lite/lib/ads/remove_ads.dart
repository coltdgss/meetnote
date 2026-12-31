import 'dart:async';

import 'package:in_app_purchase/in_app_purchase.dart';

import 'ad_ids.dart';
import 'ads.dart';

enum RemoveAdsState { unavailable, ready, pending, bought, error }

/// The one-time "remove ads" purchase through Google Play.
///
/// Only the product id leaves the app here; Google Play handles the
/// payment. The purchase is checked by Play on the phone only (there is no
/// server of ours to check it), which is enough for removing ads.
class RemoveAds {
  RemoveAds._();
  static final i = RemoveAds._();

  StreamSubscription<List<PurchaseDetails>>? _sub;
  ProductDetails? product;
  RemoveAdsState state = RemoveAdsState.unavailable;
  final _changes = StreamController<RemoveAdsState>.broadcast();
  Stream<RemoveAdsState> get changes => _changes.stream;

  void _set(RemoveAdsState s) {
    state = s;
    _changes.add(s);
  }

  /// Starts listening for purchases (also ones finished while the app was
  /// closed) and looks up the price.
  Future<void> start() async {
    if (_sub != null) return;
    final iap = InAppPurchase.instance;
    _sub = iap.purchaseStream.listen(_onPurchases, onError: (_) => _set(RemoveAdsState.error));
    if (!await iap.isAvailable()) return _set(RemoveAdsState.unavailable);
    final r = await iap.queryProductDetails({AdIds.removeAds});
    product = r.productDetails.where((p) => p.id == AdIds.removeAds).firstOrNull;
    if (Ads.adFree.value) return _set(RemoveAdsState.bought);
    _set(product == null ? RemoveAdsState.unavailable : RemoveAdsState.ready);
  }

  Future<void> buy() async {
    final p = product;
    if (p == null) return;
    _set(RemoveAdsState.pending);
    final ok = await InAppPurchase.instance.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: p));
    if (!ok) _set(RemoveAdsState.ready);
  }

  /// For a new phone or a reinstall.
  Future<void> restore() => InAppPurchase.instance.restorePurchases();

  Future<void> _onPurchases(List<PurchaseDetails> list) async {
    for (final p in list) {
      if (p.productID != AdIds.removeAds) continue;
      switch (p.status) {
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          await Ads.setAdFree(true);
          _set(RemoveAdsState.bought);
        case PurchaseStatus.pending:
          _set(RemoveAdsState.pending);
        case PurchaseStatus.error:
          _set(RemoveAdsState.error);
        case PurchaseStatus.canceled:
          _set(product == null ? RemoveAdsState.unavailable : RemoveAdsState.ready);
      }
      if (p.pendingCompletePurchase) await InAppPurchase.instance.completePurchase(p);
    }
  }
}
