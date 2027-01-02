import 'dart:js_interop';

@JS('paceRequestNotifPermission')
external JSPromise<JSBoolean> _jsRequestNotifPermission();

@JS('paceNotifStatus')
external JSString _jsNotifStatus();

@JS('paceShowNotification')
external void _jsShowNotification(JSString title, JSString body, JSString tag);

@JS('pacePlayTone')
external void _jsPlayTone(JSString tone, JSBoolean repeat);

@JS('paceStopTone')
external void _jsStopTone();

Future<void> initReminders() async {}

Future<void> refreshPermissionStatuses() async {}

Future<bool> requestReminderPermission() async {
  try {
    final res = await _jsRequestNotifPermission().toDart;
    return res.toDart;
  } catch (_) {
    return false;
  }
}

Future<bool> requestStoragePermission() async => true;

Future<bool> requestExactAlarmPermission() async => true;

Future<void> requestStartupPermissions() async {}

Future<bool> openDeviceAppSettings() async => false;

String getReminderPermissionStatus() {
  try {
    return _jsNotifStatus().toDart;
  } catch (_) {
    return 'unsupported';
  }
}

String getStoragePermissionStatus() => 'browser';

String getExactAlarmPermissionStatus() => 'browser';

void showOsNotification({
  required String title,
  required String body,
  required String tag,
  bool silent = false,
}) {
  try {
    _jsShowNotification(title.toJS, body.toJS, tag.toJS);
  } catch (_) {}
}

Future<void> scheduleOsNotification({
  required String tag,
  required String title,
  required String body,
  required DateTime when,
  bool silent = false,
}) async {}

Future<void> cancelOsNotification(String tag) async {}

Future<void> cancelAllScheduledNotifications() async {}

void playReminderTone({required String tone, required bool repeat}) {
  try {
    _jsPlayTone(tone.toJS, repeat.toJS);
  } catch (_) {}
}

void stopReminderTone() {
  try {
    _jsStopTone();
  } catch (_) {}
}
