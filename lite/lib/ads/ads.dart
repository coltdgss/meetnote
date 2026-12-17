import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ad_ids.dart';

/// Light ads, kept apart from everything the user records.
///
/// This folder may not import the app's meetings, transcripts, storage,
/// export or backup code (test/ads_test.dart checks it), so the ad SDK
/// cannot be handed a recording or a transcript. Ads ask for nothing about
/// the content: no keywords, no page address, not personalised.
class Ads {
  /// The user bought "remove ads".
  static final adFree = ValueNotifier<bool>(false);

  /// Consent is settled and the SDK is started: banners may load.
  static final ready = ValueNotifier<bool>(false);

  /// The consent message says the user can change their choice in settings.
  static final privacyOptions = ValueNotifier<bool>(false);

  static const _key = 'ad_free';
  static bool _started = false;

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    adFree.value = p.getBool(_key) ?? false;
  }

  static Future<void> setAdFree(bool v) async {
    adFree.value = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_key, v);
    if (v) ready.value = false;
  }

  /// The request every banner uses: nothing about the user or their content.
  static AdRequest get request => const AdRequest(nonPersonalizedAds: true);

  /// Asks for consent where the law needs it (Google's consent message),
  /// then starts the SDK. Called once the user has accepted the terms.
  static Future<void> start() async {
    if (_started || !AdIds.enabled || adFree.value) return;
    _started = true;
    final done = Completer<void>();
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () => ConsentForm.loadAndShowConsentFormIfRequired((_) => done.complete()),
      (_) => done.complete(),
    );
    await done.future;
    privacyOptions.value = await ConsentInformation.instance.getPrivacyOptionsRequirementStatus() ==
        PrivacyOptionsRequirementStatus.required;
    if (!await ConsentInformation.instance.canRequestAds()) return;
    await MobileAds.instance.updateRequestConfiguration(
      RequestConfiguration(maxAdContentRating: MaxAdContentRating.pg),
    );
    await MobileAds.instance.initialize();
    ready.value = !adFree.value;
  }

  /// Opens Google's form to change the ad consent choice.
  static Future<void> showPrivacyOptions() async {
    await ConsentForm.showPrivacyOptionsForm((_) {});
  }
}
