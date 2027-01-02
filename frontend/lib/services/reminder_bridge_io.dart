import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
bool _initialized = false;
String _cachedNotifStatus = 'default';
String _cachedStorageStatus = 'default';
String _cachedExactAlarmStatus = 'default';

bool get _isMobile => Platform.isAndroid || Platform.isIOS;

String _statusLabel(PermissionStatus s) => switch (s) {
      PermissionStatus.granted => 'granted',
      PermissionStatus.limited => 'granted',
      PermissionStatus.provisional => 'granted',
      PermissionStatus.permanentlyDenied => 'blocked',
      PermissionStatus.restricted => 'restricted',
      PermissionStatus.denied => 'denied',
    };

int _notifIdFromTag(String tag) {
  var hash = 0;
  for (final code in tag.codeUnits) {
    hash = ((hash * 31) + code) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}

AndroidNotificationDetails _androidDetails({bool silent = false, String? tag}) {
  final channelId = silent ? 'pace_reminders_silent' : 'pace_reminders_system';
  final channelName = silent ? 'Pace Reminders (Silent)' : 'Pace Reminders';
  return AndroidNotificationDetails(
    channelId,
    channelName,
    channelDescription: 'Task reminders, snooze alerts, and focus alarms using your default system tone.',
    icon: '@mipmap/ic_launcher',
    importance: silent ? Importance.defaultImportance : Importance.max,
    priority: silent ? Priority.defaultPriority : Priority.high,
    playSound: !silent,
    sound: null,
    enableVibration: true,
    category: AndroidNotificationCategory.reminder,
    visibility: NotificationVisibility.public,
    audioAttributesUsage: AudioAttributesUsage.notification,
    tag: tag,
  );
}

Future<void> initReminders() async {
  if (!_isMobile || _initialized) return;
  try {
    tz_data.initializeTimeZones();
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosInit = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      settings: const InitializationSettings(android: androidInit, iOS: iosInit),
    );
    _initialized = true;
    await refreshPermissionStatuses();
  } catch (_) {}
}

Future<void> refreshPermissionStatuses() async {
  if (!_isMobile) return;
  try {
    final notif = await Permission.notification.status;
    _cachedNotifStatus = _statusLabel(notif);
    if (Platform.isAndroid) {
      final storage = await Permission.storage.status;
      // Android 13+ uses Scoped Storage / system file picker instead of broad storage permission.
      _cachedStorageStatus = storage.isGranted ? 'granted' : 'picker';
      final exact = await Permission.scheduleExactAlarm.status;
      _cachedExactAlarmStatus = _statusLabel(exact);
    }
  } catch (_) {}
}

Future<bool> requestReminderPermission() async {
  if (!_isMobile) return true;
  try {
    await initReminders();
    if (Platform.isAndroid) {
      final status = await Permission.notification.request();
      final pluginGranted = await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      final granted = status.isGranted || (pluginGranted ?? false);
      _cachedNotifStatus = granted ? 'granted' : _statusLabel(status);
      return granted;
    }
    final status = await Permission.notification.request();
    _cachedNotifStatus = _statusLabel(status);
    return status.isGranted || status.isProvisional;
  } catch (_) {
    return false;
  }
}

/// Requests legacy storage permission on Android <=12.
/// On Android 13+, Scoped Storage / system file picker handles JSON & CSV files
/// without broad storage permission, so this returns true gracefully.
Future<bool> requestStoragePermission() async {
  if (!Platform.isAndroid) return true;
  try {
    final status = await Permission.storage.request();
    if (status.isGranted) {
      _cachedStorageStatus = 'granted';
      return true;
    }
    // On Android 13+, OS auto-denies legacy READ_EXTERNAL_STORAGE because SAF handles file access.
    _cachedStorageStatus = 'picker';
    return true;
  } catch (_) {
    _cachedStorageStatus = 'picker';
    return true;
  }
}

Future<bool> requestExactAlarmPermission() async {
  if (!Platform.isAndroid) return true;
  try {
    await initReminders();
    final granted = await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestExactAlarmsPermission();
    final status = await Permission.scheduleExactAlarm.status;
    _cachedExactAlarmStatus = (granted == true || status.isGranted) ? 'granted' : _statusLabel(status);
    return granted == true || status.isGranted;
  } catch (_) {
    return false;
  }
}

Future<void> requestStartupPermissions() async {
  if (!_isMobile) return;
  try {
    await initReminders();
    await requestReminderPermission();
    if (Platform.isAndroid) {
      await requestStoragePermission();
    }
    await refreshPermissionStatuses();
  } catch (_) {}
}

Future<bool> openDeviceAppSettings() async {
  if (!_isMobile) return false;
  try {
    return await openAppSettings();
  } catch (_) {
    return false;
  }
}

String getReminderPermissionStatus() => _cachedNotifStatus;
String getStoragePermissionStatus() => _cachedStorageStatus;
String getExactAlarmPermissionStatus() => _cachedExactAlarmStatus;

void showOsNotification({
  required String title,
  required String body,
  required String tag,
  bool silent = false,
}) {
  if (!_isMobile) return;
  () async {
    try {
      await initReminders();
      final details = NotificationDetails(
        android: _androidDetails(silent: silent, tag: tag),
        iOS: const DarwinNotificationDetails(presentAlert: true, presentSound: true),
      );
      await _plugin.show(
        id: _notifIdFromTag(tag),
        title: title,
        body: body,
        notificationDetails: details,
        payload: tag,
      );
    } catch (_) {}
  }();
}

Future<void> scheduleOsNotification({
  required String tag,
  required String title,
  required String body,
  required DateTime when,
  bool silent = false,
}) async {
  if (!_isMobile) return;
  if (!when.isAfter(DateTime.now())) return;
  try {
    await initReminders();
    final tzWhen = tz.TZDateTime.fromMillisecondsSinceEpoch(
      tz.UTC,
      when.millisecondsSinceEpoch,
    );
    final details = NotificationDetails(
      android: _androidDetails(silent: silent),
      iOS: const DarwinNotificationDetails(presentAlert: true, presentSound: true),
    );
    try {
      await _plugin.zonedSchedule(
        id: _notifIdFromTag(tag),
        title: title,
        body: body,
        scheduledDate: tzWhen,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: tag,
      );
    } catch (_) {
      // Graceful fallback when exact alarm permission is not enabled on Android 12+
      await _plugin.zonedSchedule(
        id: _notifIdFromTag(tag),
        title: title,
        body: body,
        scheduledDate: tzWhen,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: tag,
      );
    }
  } catch (_) {}
}

Future<void> cancelOsNotification(String tag) async {
  if (!_isMobile) return;
  try {
    await initReminders();
    await _plugin.cancel(id: _notifIdFromTag(tag));
  } catch (_) {}
}

Future<void> cancelAllScheduledNotifications() async {
  if (!_isMobile) return;
  try {
    await initReminders();
    await _plugin.cancelAllPendingNotifications();
  } catch (_) {}
}

void playReminderTone({required String tone, required bool repeat}) {
  if (!_isMobile || tone == 'silent') return;
  try {
    SystemSound.play(SystemSoundType.alert);
    HapticFeedback.heavyImpact();
  } catch (_) {}
}

void stopReminderTone() {}
