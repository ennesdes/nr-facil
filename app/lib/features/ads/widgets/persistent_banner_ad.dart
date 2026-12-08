import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:nrfacil/core/constants/app_config.dart';
import 'package:nrfacil/core/constants/semantics/management_semantics_ids.dart';
import 'package:nrfacil/core/services/analytics_service.dart';
import 'package:nrfacil/core/utils/app_logger.dart';
import 'package:nrfacil/features/ads/services/ads_service.dart';

/// Banner AdMob fixo acima da bottom nav na Home (todas as abas, inclusive Autuações).
///
/// Nunca usar no leitor de NR.
class PersistentBannerAd extends StatefulWidget {
  const PersistentBannerAd({super.key});

  @override
  State<PersistentBannerAd> createState() => _PersistentBannerAdState();
}

class _PersistentBannerAdState extends State<PersistentBannerAd> {
  BannerAd? _bannerAd;
  var _isLoaded = false;
  var _isLoading = false;
  var _lastWidth = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Adiar carregamento para pós-frame para garantir que MediaQuery retorne
    // largura estável. Corrige race condition no cold start onde o tamanho
    // da janela ainda não está assentado (documentado no google_mobile_ads).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _loadBannerIfNeeded();
      }
    });
  }

  @override
  void dispose() {
    _bannerAd?.dispose();
    super.dispose();
  }

  Future<void> _loadBannerIfNeeded() async {
    if (!Get.isRegistered<AdsService>()) return;

    final adsService = Get.find<AdsService>();
    if (!adsService.shouldShowAds || kIsWeb) return;

    final width = MediaQuery.sizeOf(context).width.truncate();
    if (width == _lastWidth && (_bannerAd != null || _isLoading)) return;

    _lastWidth = width;
    _bannerAd?.dispose();
    _isLoading = false;
    setState(() {
      _bannerAd = null;
      _isLoaded = false;
    });

    _isLoading = true;

    // Formato padrão (≤90dp): large adaptive ocupa até 150dp e compete com a lista.
    final size =
        await AdSize
        // ignore: deprecated_member_use — UX intencional; large é para vídeo/non-scroll.
        .getCurrentOrientationAnchoredAdaptiveBannerAdSize(width);
    if (!mounted || size == null) {
      _isLoading = false;
      return;
    }

    final banner = BannerAd(
      adUnitId: AppConfig.admobBannerListUnitId,
      size: size,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) {
          unawaited(
            AnalyticsService.maybe?.logAdImpression(
              adFormat: AnalyticsService.adFormatBanner,
            ),
          );
          if (mounted) {
            setState(() {
              _isLoaded = true;
              _isLoading = false;
            });
          }
        },
        onAdFailedToLoad: (ad, error) {
          AppLogger.warning('Banner AdMob falhou: $error');
          ad.dispose();
          if (mounted) {
            setState(() {
              _bannerAd = null;
              _isLoaded = false;
              _isLoading = false;
            });
          }
        },
      ),
    );

    _bannerAd = banner;
    banner.load();
  }

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<AdsService>()) {
      return const SizedBox.shrink();
    }

    final adsService = Get.find<AdsService>();
    return Obx(() {
      if (!adsService.shouldShowAds ||
          kIsWeb ||
          !_isLoaded ||
          _bannerAd == null) {
        return const SizedBox.shrink();
      }

      final colorScheme = Theme.of(context).colorScheme;
      final banner = _bannerAd!;

      return Semantics(
        identifier: ManagementSemanticsIds.adsPersistentBanner,
        child: ColoredBox(
          color: colorScheme.surface,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: colorScheme.outline.withValues(alpha: 0.45),
                ),
              ),
            ),
            child: ClipRect(
              child: SizedBox(
                width: double.infinity,
                height: banner.size.height.toDouble(),
                child: Center(
                  child: SizedBox(
                    width: banner.size.width.toDouble(),
                    height: banner.size.height.toDouble(),
                    child: _NonScrollableBannerHost(
                      child: AdWidget(ad: banner),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}

/// Bloqueia rolagem horizontal/vertical no WebView nativo do anúncio e evita
/// que gestos de arraste propaguem para a lista atrás (Android platform view).
class _NonScrollableBannerHost extends StatelessWidget {
  const _NonScrollableBannerHost({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: (_) => true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) {},
        onHorizontalDragUpdate: (_) {},
        onVerticalDragStart: (_) {},
        onVerticalDragUpdate: (_) {},
        child: child,
      ),
    );
  }
}
