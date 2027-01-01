Future<bool> requestReminderPermission() async => true;

String getReminderPermissionStatus() => 'default';

void showOsNotification({
  required String title,
  required String body,
  required String tag,
}) {}

void playReminderTone({required String tone, required bool repeat}) {}

void stopReminderTone() {}
