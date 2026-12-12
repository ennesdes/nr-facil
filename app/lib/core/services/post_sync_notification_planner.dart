/// Decide o próximo passo após [ContentService.syncMetadata] quando há
/// normas com `hasUpdate`.
enum PostSyncNotificationAction {
  /// Nada a fazer (sync falhou, sem pendências ou permissão já negada).
  none,

  /// Pedir permissão POST_NOTIFICATIONS (uma vez).
  requestPermission,

  /// Exibir notificação local com a contagem de pendências.
  showNotification,
}

/// Política pura — testável sem plugin nativo.
class PostSyncNotificationPlanner {
  const PostSyncNotificationPlanner._();

  static PostSyncNotificationAction decide({
    required bool syncSuccess,
    required int updatesAvailableCount,
    required bool notificationsEnabled,
    required bool permissionPromptCompleted,
  }) {
    if (!syncSuccess || updatesAvailableCount <= 0) {
      return PostSyncNotificationAction.none;
    }
    if (notificationsEnabled) {
      return PostSyncNotificationAction.showNotification;
    }
    if (permissionPromptCompleted) {
      return PostSyncNotificationAction.none;
    }
    return PostSyncNotificationAction.requestPermission;
  }
}
