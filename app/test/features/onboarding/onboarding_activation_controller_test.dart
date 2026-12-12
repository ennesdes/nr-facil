import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:nrfacil/core/constants/storage_keys.dart';
import 'package:nrfacil/core/models/manifest.dart';
import 'package:nrfacil/core/services/content_service.dart';
import 'package:nrfacil/features/onboarding/controllers/onboarding_activation_controller.dart';

import '../compliance/fakes.dart';

class _FakeContentService implements ContentService {
  @override
  final favoriteIds = <String>[].obs;

  @override
  final manifest = Rxn<Manifest>();

  @override
  int get downloadedNrCount => 0;

  @override
  bool get hasManifest => manifest.value?.nrs.isNotEmpty ?? false;

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Manifest _minimalManifest() {
  return Manifest.fromMap({
    'generated_at': '2026-01-01T00:00:00.000Z',
    'version': 1,
    'nrs': [
      {
        'id': 'nr-06',
        'title': 'EPI',
        'hash': 'h6',
        'revogada': false,
        'pdf_url': 'https://example.com/nr06.pdf',
      },
      {
        'id': 'nr-01',
        'title': 'Disposições Gerais',
        'hash': 'h1',
        'revogada': false,
        'pdf_url': 'https://example.com/nr01.pdf',
      },
    ],
  });
}

void main() {
  group('OnboardingActivationController', () {
    late FakeStorageService storage;
    late _FakeContentService content;

    setUp(() async {
      Get.testMode = true;
      storage = FakeStorageService();
      await storage.onInit();
      content = _FakeContentService();
      content.manifest.value = _minimalManifest();
    });

    tearDown(() {
      Get.reset();
    });

    test('não mostra coachmark antes do onboarding', () {
      final controller = OnboardingActivationController(
        contentService: content,
        storageService: storage,
      );
      controller.onInit();
      controller.refreshFavoriteTooltip();

      expect(controller.showFavoriteTooltip.value, isFalse);
    });

    test('mostra coachmark após onboarding sem favoritos', () async {
      await storage.write(StorageKeys.hasSeenOnboarding, true);

      final controller = OnboardingActivationController(
        contentService: content,
        storageService: storage,
      );
      controller.onInit();
      controller.refreshFavoriteTooltip();

      expect(controller.showFavoriteTooltip.value, isTrue);
      expect(controller.favoriteCoachmarkNrId.value, 'nr-06');
    });

    test('dismiss persiste has_seen_favorite_tooltip', () async {
      await storage.write(StorageKeys.hasSeenOnboarding, true);

      final controller = OnboardingActivationController(
        contentService: content,
        storageService: storage,
      );
      controller.onInit();
      controller.refreshFavoriteTooltip();

      await controller.dismissFavoriteTooltip();

      expect(storage.read(StorageKeys.hasSeenFavoriteTooltip), isTrue);
      expect(controller.showFavoriteTooltip.value, isFalse);
    });
  });
}
