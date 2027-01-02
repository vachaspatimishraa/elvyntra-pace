import 'dart:io';
import 'package:flutter/services.dart';

class InstalledAppVersion {
  const InstalledAppVersion({required this.version, required this.build});
  final String version;
  final int build;
}

const _channel = MethodChannel('com.elvyntra.elvyntra_pace/app_info');

Future<InstalledAppVersion> getInstalledAppVersion() async {
  if (!Platform.isAndroid) {
    return const InstalledAppVersion(version: '1.0.0', build: 1);
  }
  try {
    final res = await _channel.invokeMapMethod<String, dynamic>('getAppVersion');
    final version = (res?['version'] ?? '1.0.0').toString();
    final build = (res?['build'] as num?)?.toInt() ?? 1;
    return InstalledAppVersion(version: version, build: build);
  } catch (_) {
    return const InstalledAppVersion(version: '1.0.0', build: 1);
  }
}

Future<bool> openExternalUrl(String url) async {
  if (!url.startsWith('https://') && !url.startsWith('http://')) return false;
  if (!Platform.isAndroid) return false;
  try {
    final ok = await _channel.invokeMethod<bool>('openUrl', {'url': url});
    return ok == true;
  } catch (_) {
    return false;
  }
}
