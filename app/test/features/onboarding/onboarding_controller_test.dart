import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:nrfacil/core/constants/storage_keys.dart';
import 'package:nrfacil/core/services/compliance_service.dart';
import 'package:nrfacil/core/services/content_service.dart';
import 'package:nrfacil/features/onboarding/controllers/onboarding_controller.dart';

import '../compliance/fakes.dart';

class _FakeContentService implements ContentService {
  @override
  final manifest = Rxn();

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('OnboardingController', () {
    late FakeStorageService storage;
    late ComplianceService compliance;
    late _FakeContentService content;

    setUp(() async {
      Get.testMode = true;
      storage = FakeStorageService();
      await storage.onInit();

      compliance = ComplianceService();
      await compliance.onInit();

      content = _FakeContentService();
    });

    tearDown(() {
      Get.reset();
    });

    testWidgets('finishWithoutDownloads persiste has_seen_onboarding', (
      tester,
    ) async {
      await tester.pumpWidget(
        GetMaterialApp(home: const Scaffold(body: SizedBox.shrink())),
      );

      final controller = OnboardingController(
        contentService: content,
        complianceService: compliance,
        storageService: storage,
      );
      Get.put(controller);

      await controller.finishWithoutDownloads();

      expect(storage.read(StorageKeys.hasSeenOnboarding), isTrue);
    });

    test('skipSegment limpa segmento e avança para downloads', () async {
      final controller = OnboardingController(
        contentService: content,
        complianceService: compliance,
        storageService: storage,
      );
      Get.put(controller);
      controller.segmentoIdSelected.value = 'industria';

      await controller.skipSegment();

      expect(controller.segmentoIdSelected.value, isNull);
      expect(controller.pageIndex.value, OnboardingController.pageDownloads);
    });
  });
}
