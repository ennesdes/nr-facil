import 'dart:async';

import 'package:get/get.dart';
import 'package:nrfacil/core/constants/storage_keys.dart';
import 'package:nrfacil/core/models/manifest.dart';
import 'package:nrfacil/core/services/analytics_service.dart';
import 'package:nrfacil/core/services/compliance_service.dart';
import 'package:nrfacil/core/services/content_service.dart';
import 'package:nrfacil/core/services/storage_service.dart';
import 'package:nrfacil/features/onboarding/onboarding_activation_logic.dart';

/// Fluxo de onboarding pós-manifest (valor → segmento → downloads).
class OnboardingController extends GetxController {
  OnboardingController({
    required this.contentService,
    required this.complianceService,
    required this.storageService,
  });

  final ContentService contentService;
  final ComplianceService complianceService;
  final StorageService storageService;

  final pageIndex = 0.obs;
  final segmentoIdSelected = RxnString();
  final selectedNrIds = <String>{}.obs;
  final isDownloading = false.obs;

  static const pageWelcome = 0;
  static const pageSegment = 1;
  static const pageDownloads = 2;

  Set<String> get _availableNrIds {
    final manifest = contentService.manifest.value;
    if (manifest == null) return {};
    return manifest.nrs.where((e) => !e.isRevoked).map((e) => e.id).toSet();
  }

  List<Segment> get segments => complianceService.getSegments();

  List<ManifestEntry> get suggestedEntries {
    final manifest = contentService.manifest.value;
    if (manifest == null) return [];
    final ids = suggestOnboardingNrIds(
      segmentoId: segmentoIdSelected.value,
      segments: segments,
      availableNrIds: _availableNrIds,
    );
    final byId = {for (final e in manifest.nrs) e.id: e};
    return ids
        .map((id) => byId[id])
        .whereType<ManifestEntry>()
        .toList(growable: false);
  }

  static void ensureRegistered() {
    if (Get.isRegistered<OnboardingController>()) return;
    Get.put(
      OnboardingController(
        contentService: Get.find(),
        complianceService: Get.find(),
        storageService: Get.find(),
      ),
    );
  }

  @override
  void onInit() {
    super.onInit();
    _syncSelectedNrIds();
    unawaited(_logScreenForPage(pageWelcome));
  }

  void _syncSelectedNrIds() {
    final ids = suggestedEntries.map((e) => e.id).toSet();
    selectedNrIds
      ..clear()
      ..addAll(ids);
  }

  Future<void> goNextFromWelcome() async {
    if (segments.isEmpty) {
      segmentoIdSelected.value = null;
      await _openDownloadsStep();
      return;
    }
    pageIndex.value = pageSegment;
    await _logScreenForPage(pageSegment);
  }

  Future<void> skipSegment() async {
    segmentoIdSelected.value = null;
    await AnalyticsService.maybe?.logOnboardingSkipSegment();
    await _openDownloadsStep();
  }

  Future<void> goNextFromSegment() async {
    if (segmentoIdSelected.value == null ||
        segmentoIdSelected.value!.isEmpty) {
      await skipSegment();
      return;
    }
    await _openDownloadsStep();
  }

  Future<void> _openDownloadsStep() async {
    _syncSelectedNrIds();
    pageIndex.value = pageDownloads;
    await _logScreenForPage(pageDownloads);
  }

  Future<void> finishWithoutDownloads() async {
    await _completeOnboarding(downloadsRequested: 0);
  }

  Future<void> downloadSelectedAndFinish() async {
    final ids = selectedNrIds.toList(growable: false);
    if (ids.isEmpty) {
      await finishWithoutDownloads();
      return;
    }

    isDownloading.value = true;
    try {
      for (final nrId in ids) {
        if (contentService.isNrFullyCached(nrId)) continue;
        await contentService.downloadNrIfNeeded(nrId);
      }
    } finally {
      isDownloading.value = false;
    }
    await _completeOnboarding(downloadsRequested: ids.length);
  }

  void toggleNrSelection(String nrId, bool selected) {
    if (selected) {
      selectedNrIds.add(nrId);
    } else {
      selectedNrIds.remove(nrId);
    }
  }

  Future<void> _completeOnboarding({required int downloadsRequested}) async {
    await storageService.write(StorageKeys.hasSeenOnboarding, true);
    await AnalyticsService.maybe?.logOnboardingComplete(
      segmentoId: segmentoIdSelected.value ?? '',
      downloadsRequested: downloadsRequested,
    );
    Get.back(result: true);
  }

  Future<void> _logScreenForPage(int index) async {
    final screen = switch (index) {
      pageWelcome => AnalyticsService.screenOnboardingWelcome,
      pageSegment => AnalyticsService.screenOnboardingSegment,
      pageDownloads => AnalyticsService.screenOnboardingDownloads,
      _ => null,
    };
    if (screen != null) {
      await AnalyticsService.maybe?.logScreen(screen);
    }
  }
}