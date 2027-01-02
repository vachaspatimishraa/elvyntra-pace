import 'dart:js_interop';

class InstalledAppVersion {
  const InstalledAppVersion({required this.version, required this.build});
  final String version;
  final int build;
}

@JS('open')
external JSAny? _jsOpen(JSString url, JSString target);

Future<InstalledAppVersion> getInstalledAppVersion() async =>
    const InstalledAppVersion(version: '1.0.0', build: 1);

Future<bool> openExternalUrl(String url) async {
  try {
    if (!url.startsWith('https://') && !url.startsWith('http://')) return false;
    _jsOpen(url.toJS, '_blank'.toJS);
    return true;
  } catch (_) {
    return false;
  }
}
