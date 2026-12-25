/// Ad and in-app product ids. Until the owner registers with AdMob and Play
/// Console, these are Google's published test ids, which show "Test Ad"
/// and pay nothing. Real ids are given at build time:
///   flutter build apk --dart-define=ADMOB_BANNER_ID=... --dart-define=REMOVE_ADS_PRODUCT=...
/// and the AdMob app id with -PadmobAppId=... (android/app/build.gradle.kts).
class AdIds {
  /// Google's demo unit for adaptive banners on Android.
  static const testBanner = 'ca-app-pub-3940256099942544/9214589741';

  static const banner = String.fromEnvironment('ADMOB_BANNER_ID', defaultValue: testBanner);

  /// The one-time "remove ads" product, to be created in Play Console.
  static const removeAds = String.fromEnvironment('REMOVE_ADS_PRODUCT', defaultValue: 'remove_ads');

  /// Ads can be left out of a build entirely (--dart-define=ADS=off).
  static const enabled = String.fromEnvironment('ADS', defaultValue: 'on') != 'off';

  static bool get isTest => banner == testBanner;
}
