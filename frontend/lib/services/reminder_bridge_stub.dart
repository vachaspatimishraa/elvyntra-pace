Future<void> initReminders() async {}

Future<void> refreshPermissionStatuses() async {}

Future<bool> requestReminderPermission() async => true;

Future<bool> requestStoragePermission() async => true;

Future<bool> requestExactAlarmPermission() async => true;

Future<void> requestStartupPermissions() async {}

Future<bool> openDeviceAppSettings() async => false;

String getReminderPermissionStatus() => 'default';

String getStoragePermissionStatus() => 'default';

String getExactAlarmPermissionStatus() => 'default';

void showOsNotification({
  required String title,
  required String body,
  required String tag,
  bool silent = false,
}) {}

Future<void> scheduleOsNotification({
  required String tag,
  required String title,
  required String body,
  required DateTime when,
  bool silent = false,
}) async {}

Future<void> cancelOsNotification(String tag) async {}

Future<void> cancelAllScheduledNotifications() async {}

void playReminderTone({required String tone, required bool repeat}) {}

void stopReminderTone() {}
