import 'package:flutter_test/flutter_test.dart';
import 'package:nrfacil/core/services/post_sync_notification_planner.dart';

void main() {
  group('PostSyncNotificationPlanner', () {
    test('sync falhou ou sem pendências', () {
      expect(
        PostSyncNotificationPlanner.decide(
          syncSuccess: false,
          updatesAvailableCount: 3,
          notificationsEnabled: true,
          permissionPromptCompleted: false,
        ),
        PostSyncNotificationAction.none,
      );
      expect(
        PostSyncNotificationPlanner.decide(
          syncSuccess: true,
          updatesAvailableCount: 0,
          notificationsEnabled: true,
          permissionPromptCompleted: false,
        ),
        PostSyncNotificationAction.none,
      );
    });

    test('permissão concedida exibe notificação', () {
      expect(
        PostSyncNotificationPlanner.decide(
          syncSuccess: true,
          updatesAvailableCount: 2,
          notificationsEnabled: true,
          permissionPromptCompleted: false,
        ),
        PostSyncNotificationAction.showNotification,
      );
    });

    test('sem permissão e prompt pendente pede permissão', () {
      expect(
        PostSyncNotificationPlanner.decide(
          syncSuccess: true,
          updatesAvailableCount: 1,
          notificationsEnabled: false,
          permissionPromptCompleted: false,
        ),
        PostSyncNotificationAction.requestPermission,
      );
    });

    test('prompt já feito e ainda sem permissão não insiste', () {
      expect(
        PostSyncNotificationPlanner.decide(
          syncSuccess: true,
          updatesAvailableCount: 5,
          notificationsEnabled: false,
          permissionPromptCompleted: true,
        ),
        PostSyncNotificationAction.none,
      );
    });
  });
}
