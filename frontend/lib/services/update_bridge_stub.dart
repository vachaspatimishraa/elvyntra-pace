class InstalledAppVersion {
  const InstalledAppVersion({required this.version, required this.build});
  final String version;
  final int build;
}

Future<InstalledAppVersion> getInstalledAppVersion() async =>
    const InstalledAppVersion(version: '1.0.0', build: 1);

Future<bool> openExternalUrl(String url) async => false;
