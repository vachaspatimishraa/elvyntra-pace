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

Future<bool> requestReminderPermission() async {
  try {
    final res = await _jsRequestNotifPermission().toDart;
    return res.toDart;
  } catch (_) {
    return false;
  }
}

String getReminderPermissionStatus() {
  try {
    return _jsNotifStatus().toDart;
  } catch (_) {
    return 'unsupported';
  }
}

void showOsNotification({
  required String title,
  required String body,
  required String tag,
}) {
  try {
    _jsShowNotification(title.toJS, body.toJS, tag.toJS);
  } catch (_) {}
}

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
