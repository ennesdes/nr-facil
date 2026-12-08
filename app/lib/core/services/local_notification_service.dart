import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:get/get.dart';

import '../constants/storage_keys.dart';
import 'analytics_service.dart';
import 'post_sync_notification_planner.dart';
import 'storage_service.dart';
import '../../features/updates/bindings/updates_binding.dart';
import '../../features/updates/views/updates_page.dart';
import '../utils/app_logger.dart';

/// Notificações locais do sistema — aviso pós-sync quando há normas para revisar.
///
/// Sem backend/FCM. Copy em pt_BR; canal dedicado no Android 8+.
/// Catálogo: `spec/capabilities/updates/03-notificacoes-locais-sync.md`.
class LocalNotificationService extends GetxService {
  LocalNotificationService({
    FlutterLocalNotificationsPlugin? plugin,
    this._storageService,
    Future<bool> Function()? notificationsEnabled,
    Future<bool?> Function()? requestPermission,
    Future<void> Function({
      required int notificationId,
      required String title,
      required String body,
      String? payload,
    })?
    showNotification,
    @visibleForTesting this.disableNativeInit = false,
  })  : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
        _notificationsEnabledOverride = notificationsEnabled,
        _requestPermissionOverride = requestPermission,
        _showNotificationOverride = showNotification;

  @visibleForTesting
  final bool disableNativeInit;

  static const _updatesNotificationId = 1001;
  static const _updatesChannelId = 'nr_content_updates';
  static const _updatesChannelName = 'Atualizações de normas';
  static const _updatesChannelDescription =
      'Avisos quando há normas para revisar após sincronização';
  static const payloadOpenUpdates = 'open_updates';

  static LocalNotificationService? get maybe =>
      Get.isRegistered<LocalNotificationService>()
      ? Get.find<LocalNotificationService>()
      : null;

  final FlutterLocalNotificationsPlugin _plugin;
  final StorageService? _storageService;
  final Future<bool> Function()? _notificationsEnabledOverride;
  final Future<bool?> Function()? _requestPermissionOverride;
  final Future<void> Function({
    required int notificationId,
    required String title,
    required String body,
    String? payload,
  })?
  _showNotificationOverride;

  var _initialized = false;

  StorageService get _storage =>
      _storageService ?? Get.find<StorageService>();

  @override
  Future<void> onInit() async {
    super.onInit();
    if (kIsWeb) return;
    await _ensureInitialized();
  }

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    if (disableNativeInit) {
      _initialized = true;
      return;
    }

    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidSettings);

    try {
      await _plugin.initialize(
        initSettings,
        onDidReceiveNotificationResponse: _onNotificationResponse,
        onDidReceiveBackgroundNotificationResponse:
            _onBackgroundNotificationResponse,
      );

      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _updatesChannelId,
          _updatesChannelName,
          description: _updatesChannelDescription,
          importance: Importance.defaultImportance,
        ),
      );

      _initialized = true;
    } catch (e, st) {
      AppLogger.error('Falha ao inicializar notificações locais', e, st);
    }
  }

  /// Chamado ao fim de [ContentService.syncMetadata] (fire-and-forget).
  Future<void> onSyncMetadataCompleted({
    required bool success,
    required int updatesAvailableCount,
  }) async {
    if (kIsWeb) return;
    await _ensureInitialized();
    if (!_initialized) return;

    final permissionPromptCompleted =
        _storage.read(StorageKeys.notificationPermissionPromptCompleted) ==
        true;

    final enabled = await _areNotificationsEnabled();
    final action = PostSyncNotificationPlanner.decide(
      syncSuccess: success,
      updatesAvailableCount: updatesAvailableCount,
      notificationsEnabled: enabled,
      permissionPromptCompleted: permissionPromptCompleted,
    );

    switch (action) {
      case PostSyncNotificationAction.none:
        return;
      case PostSyncNotificationAction.requestPermission:
        await _requestPermissionFlow(updatesAvailableCount);
      case PostSyncNotificationAction.showNotification:
        await _showUpdatesNotification(updatesAvailableCount);
    }
  }

  Future<void> _requestPermissionFlow(int updatesAvailableCount) async {
    unawaited(
      AnalyticsService.maybe?.logNotificationPrompt(
        AnalyticsService.notificationPromptShown,
      ),
    );

    final granted = await _requestNotificationsPermission();
    await _storage.write(
      StorageKeys.notificationPermissionPromptCompleted,
      true,
    );

    if (granted == true) {
      unawaited(
        AnalyticsService.maybe?.logNotificationPrompt(
          AnalyticsService.notificationPromptGranted,
        ),
      );
      await _showUpdatesNotification(updatesAvailableCount);
      return;
    }

    unawaited(
      AnalyticsService.maybe?.logNotificationPrompt(
        AnalyticsService.notificationPromptDenied,
      ),
    );
  }

  Future<bool> _areNotificationsEnabled() async {
    if (_notificationsEnabledOverride != null) {
      return _notificationsEnabledOverride();
    }
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    return await android?.areNotificationsEnabled() ?? false;
  }

  Future<bool?> _requestNotificationsPermission() async {
    if (_requestPermissionOverride != null) {
      return _requestPermissionOverride();
    }
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    return android?.requestNotificationsPermission();
  }

  Future<void> _showUpdatesNotification(int count) async {
    final title = 'Normas para revisar';
    final body = count == 1
        ? '1 norma com atualização disponível.'
        : '$count normas com atualização disponível.';

    try {
      if (_showNotificationOverride != null) {
        await _showNotificationOverride(
          notificationId: _updatesNotificationId,
          title: title,
          body: body,
          payload: payloadOpenUpdates,
        );
        return;
      }

      const androidDetails = AndroidNotificationDetails(
        _updatesChannelId,
        _updatesChannelName,
        channelDescription: _updatesChannelDescription,
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
      );
      const details = NotificationDetails(android: androidDetails);

      await _plugin.show(
        _updatesNotificationId,
        title,
        body,
        details,
        payload: payloadOpenUpdates,
      );
    } catch (e, st) {
      AppLogger.error('Falha ao exibir notificação de atualizações', e, st);
    }
  }

  void _onNotificationResponse(NotificationResponse response) {
    if (response.payload != payloadOpenUpdates) return;
    unawaited(_openUpdatesInbox());
  }

  static void _onBackgroundNotificationResponse(NotificationResponse response) {
    // Navegação GetX exige isolate principal — payload tratado no resume via plugin.
  }

  Future<void> _openUpdatesInbox() async {
    final analytics = AnalyticsService.maybe;
    if (analytics != null) {
      unawaited(analytics.logOpenUpdates());
      unawaited(analytics.logScreen(AnalyticsService.screenUpdates));
    }
    if (Get.key.currentContext == null) {
      AppLogger.warning(
        'Toque na notificação de atualizações sem contexto de navegação',
      );
      return;
    }
    await Get.to(() => const UpdatesPage(), binding: UpdatesBinding());
  }
}