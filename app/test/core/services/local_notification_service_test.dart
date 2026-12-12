import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:nrfacil/core/constants/storage_keys.dart';
import 'package:nrfacil/core/services/analytics_service.dart';
import 'package:nrfacil/core/services/local_notification_service.dart';
import 'package:nrfacil/core/services/storage_service.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../../support/fake_analytics_service.dart';

class _FakePathProviderPlatform extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProviderPlatform(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory storageDir;

  setUpAll(() async {
    storageDir = await Directory.systemTemp.createTemp('nr_facil_storage_');
    PathProviderPlatform.instance = _FakePathProviderPlatform(storageDir.path);
    await GetStorage.init();
  });

  tearDown(() {
    Get.reset();
    GetStorage().erase();
  });

  group('LocalNotificationService', () {
    late FakeAnalyticsService analytics;
    late StorageService storage;
    late List<({String title, String body})> shownNotifications;

    setUp(() {
      analytics = FakeAnalyticsService();
      storage = StorageService();
      shownNotifications = [];

      Get.put<AnalyticsService>(analytics);
      Get.put<StorageService>(storage);
    });

    LocalNotificationService buildService({
      bool notificationsEnabled = true,
      Future<bool?> Function()? requestPermission,
    }) {
      return LocalNotificationService(
        disableNativeInit: true,
        storageService: storage,
        notificationsEnabled: () async => notificationsEnabled,
        requestPermission:
            requestPermission ?? (() async => notificationsEnabled),
        showNotification:
            ({
              required int notificationId,
              required String title,
              required String body,
              String? payload,
            }) async {
              shownNotifications.add((title: title, body: body));
            },
      );
    }

    test('sync com pendências e permissão exibe notificação', () async {
      final service = buildService();
      Get.put(service);

      await service.onSyncMetadataCompleted(
        success: true,
        updatesAvailableCount: 2,
      );

      expect(shownNotifications, hasLength(1));
      expect(shownNotifications.single.title, 'Normas para revisar');
      expect(
        shownNotifications.single.body,
        '2 normas com atualização disponível.',
      );
      expect(analytics.events, isEmpty);
    });

    test('pluralização singular', () async {
      final service = buildService();
      Get.put(service);

      await service.onSyncMetadataCompleted(
        success: true,
        updatesAvailableCount: 1,
      );

      expect(
        shownNotifications.single.body,
        '1 norma com atualização disponível.',
      );
    });

    test(
      'primeiro sync com pendências sem permissão pede e registra analytics',
      () async {
        final service = buildService(
          notificationsEnabled: false,
          requestPermission: () async => true,
        );
        Get.put(service);

        await service.onSyncMetadataCompleted(
          success: true,
          updatesAvailableCount: 3,
        );

        expect(
          storage.read(StorageKeys.notificationPermissionPromptCompleted),
          isTrue,
        );
        expect(shownNotifications, hasLength(1));
        expect(
          analytics.events.map(
            (e) => (e.$1, e.$2[AnalyticsService.paramAction]),
          ),
          [
            (
              AnalyticsService.eventNotificationPrompt,
              AnalyticsService.notificationPromptShown,
            ),
            (
              AnalyticsService.eventNotificationPrompt,
              AnalyticsService.notificationPromptGranted,
            ),
          ],
        );
      },
    );

    test('negação de permissão grava flag e não exibe notificação', () async {
      final service = buildService(
        notificationsEnabled: false,
        requestPermission: () async => false,
      );
      Get.put(service);

      await service.onSyncMetadataCompleted(
        success: true,
        updatesAvailableCount: 1,
      );

      expect(shownNotifications, isEmpty);
      expect(
        analytics.events.last.$2[AnalyticsService.paramAction],
        AnalyticsService.notificationPromptDenied,
      );
    });

    test('sync sem pendências não faz nada', () async {
      final service = buildService();
      Get.put(service);

      await service.onSyncMetadataCompleted(
        success: true,
        updatesAvailableCount: 0,
      );

      expect(shownNotifications, isEmpty);
    });
  });
}
