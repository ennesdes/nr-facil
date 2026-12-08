import 'dart:async';

import 'package:get/get.dart';
import 'package:nrfacil/core/constants/storage_keys.dart';
import 'package:nrfacil/core/models/manifest.dart';
import 'package:nrfacil/core/services/analytics_service.dart';
import 'package:nrfacil/core/services/content_service.dart';
import 'package:nrfacil/core/services/storage_service.dart';
import 'package:nrfacil/features/onboarding/onboarding_activation_logic.dart';

/// Coachmark de primeiro favorito e helpers de ativação pós-onboarding.
class OnboardingActivationController extends GetxController {
  OnboardingActivationController({
    required this.contentService,
    required this.storageService,
  });

  final ContentService contentService;
  final StorageService storageService;

  final showFavoriteTooltip = false.obs;
  final favoriteCoachmarkNrId = RxnString();
  var _loggedFavoriteTooltipShown = false;

  Worker? _favoritesWorker;

  Set<String> get _availableNrIds {
    final manifest = contentService.manifest.value;
    if (manifest == null) return {};
    return manifest.nrs.where((e) => !e.isRevoked).map((e) => e.id).toSet();
  }

  String get popularNrId =>
      resolvePopularNrId(availableNrIds: _availableNrIds);

  ManifestEntry? get popularNrEntry {
    final manifest = contentService.manifest.value;
    if (manifest == null) return null;
    final id = popularNrId;
    for (final entry in manifest.nrs) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  @override
  void onInit() {
    super.onInit();
    _favoritesWorker = ever(contentService.favoriteIds, (_) {
      if (contentService.favoriteIds.isNotEmpty) {
        unawaited(_markFavoriteTooltipSeen());
      }
      refreshFavoriteTooltip();
    });
    once(contentService.manifest, (_) => refreshFavoriteTooltip());
    refreshFavoriteTooltip();
  }

  @override
  void onClose() {
    _favoritesWorker?.dispose();
    super.onClose();
  }

  bool get hasSeenOnboarding =>
      storageService.read(StorageKeys.hasSeenOnboarding) == true;

  void refreshFavoriteTooltip() {
    if (!hasSeenOnboarding) {
      showFavoriteTooltip.value = false;
      return;
    }
    if (storageService.read(StorageKeys.hasSeenFavoriteTooltip) == true) {
      showFavoriteTooltip.value = false;
      return;
    }
    if (contentService.favoriteIds.isNotEmpty) {
      showFavoriteTooltip.value = false;
      return;
    }

    final targetId = resolvePopularNrId(availableNrIds: _availableNrIds);
    favoriteCoachmarkNrId.value = targetId;
    showFavoriteTooltip.value = true;

    if (!_loggedFavoriteTooltipShown) {
      _loggedFavoriteTooltipShown = true;
      unawaited(
        AnalyticsService.maybe?.logFavoriteTooltipShown(targetId),
      );
    }
  }

  Future<void> dismissFavoriteTooltip() async {
    final nrId = favoriteCoachmarkNrId.value ?? popularNrId;
    await AnalyticsService.maybe?.logFavoriteTooltipDismiss(nrId);
    await _markFavoriteTooltipSeen();
    showFavoriteTooltip.value = false;
  }

  Future<void> _markFavoriteTooltipSeen() async {
    if (storageService.read(StorageKeys.hasSeenFavoriteTooltip) == true) {
      return;
    }
    await storageService.write(StorageKeys.hasSeenFavoriteTooltip, true);
  }
}