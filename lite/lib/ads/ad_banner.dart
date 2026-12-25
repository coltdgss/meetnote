import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:material_ui/material_ui.dart';

import '../recording_now.dart';
import 'ad_ids.dart';
import 'ads.dart';

/// A small banner at the bottom of a list screen. Shows nothing when the
/// user removed ads, before consent, while a meeting is being recorded, or
/// when no ad loads. Used only on the meetings list and the packs screen.
class AdBanner extends StatefulWidget {
  const AdBanner({super.key});
  @override
  State<AdBanner> createState() => _AdBannerState();
}

class _AdBannerState extends State<AdBanner> {
  BannerAd? _ad;
  bool _loaded = false;
  int _width = 0;

  @override
  void initState() {
    super.initState();
    Ads.ready.addListener(_changed);
    Ads.adFree.addListener(_changed);
    recordingNow.addListener(_changed);
  }

  bool get _allowed => Ads.ready.value && !Ads.adFree.value && recordingNow.value == null;

  void _changed() {
    if (!_allowed) _drop();
    if (mounted) setState(() {});
  }

  void _drop() {
    _ad?.dispose();
    _ad = null;
    _loaded = false;
  }

  Future<void> _load(int width) async {
    _width = width;
    _drop();
    final size = await AdSize.getLargeAnchoredAdaptiveBannerAdSizeWithOrientation(
      MediaQuery.orientationOf(context),
      width,
    );
    if (size == null || !mounted || !_allowed) return;
    final ad = BannerAd(
      adUnitId: AdIds.banner,
      size: size,
      request: Ads.request,
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, _) {
          ad.dispose();
          if (identical(_ad, ad)) _ad = null;
        },
      ),
    );
    _ad = ad;
    await ad.load();
  }

  @override
  void dispose() {
    Ads.ready.removeListener(_changed);
    Ads.adFree.removeListener(_changed);
    recordingNow.removeListener(_changed);
    _drop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_allowed) return const SizedBox.shrink();
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth.isFinite ? c.maxWidth.truncate() : MediaQuery.sizeOf(context).width.truncate();
      if (w != _width) WidgetsBinding.instance.addPostFrameCallback((_) => _load(w));
      final ad = _ad;
      if (ad == null || !_loaded) return const SizedBox.shrink();
      return SafeArea(
        top: false,
        child: SizedBox(
          key: const Key('ad_banner'),
          width: ad.size.width.toDouble(),
          height: ad.size.height.toDouble(),
          child: AdWidget(ad: ad),
        ),
      );
    });
  }
}
