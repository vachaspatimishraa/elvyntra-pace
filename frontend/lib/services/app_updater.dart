import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'api_client.dart';
import 'update_bridge.dart';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.installedVersion,
    required this.installedBuild,
    required this.latestVersion,
    required this.latestBuild,
    required this.minBuild,
    required this.forceUpdate,
    required this.downloadUrl,
    required this.apkUrl,
    required this.releaseNotes,
  });

  final String installedVersion;
  final int installedBuild;
  final String latestVersion;
  final int latestBuild;
  final int minBuild;
  final bool forceUpdate;
  final String downloadUrl;
  final String apkUrl;
  final String releaseNotes;

  bool get isRequired => forceUpdate || installedBuild < minBuild;
}

/// Compares dotted semantic version strings like "1.0.2" vs "1.0.10".
int compareSemver(String a, String b) {
  final pa = a.split('.').map((e) => int.tryParse(e.trim()) ?? 0).toList();
  final pb = b.split('.').map((e) => int.tryParse(e.trim()) ?? 0).toList();
  final len = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < len; i++) {
    final va = i < pa.length ? pa[i] : 0;
    final vb = i < pb.length ? pb[i] : 0;
    if (va != vb) return va.compareTo(vb);
  }
  return 0;
}

Future<AppUpdateInfo?> checkForAppUpdate(PaceApiClient api) async {
  try {
    final installed = await getInstalledAppVersion();
    final data = await api.get('/v1/app/version');
    final latestVersion = (data['latestVersion'] ?? installed.version).toString().trim();
    final latestBuild = (data['latestBuild'] as num?)?.toInt() ?? installed.build;
    final minBuild = (data['minBuild'] as num?)?.toInt() ?? 1;
    final forceUpdate = data['forceUpdate'] == true;
    final downloadUrl = (data['downloadUrl'] ?? 'https://elvyntra-pace.vercel.app/download').toString();
    final apkUrl = (data['apkUrl'] ?? downloadUrl).toString();
    final releaseNotes = (data['releaseNotes'] ?? 'Bug fixes and performance improvements.').toString();

    final hasNewerBuild = latestBuild > installed.build;
    final hasNewerVersion = compareSemver(latestVersion, installed.version) > 0;
    if (!hasNewerBuild && !hasNewerVersion) return null;

    return AppUpdateInfo(
      installedVersion: installed.version,
      installedBuild: installed.build,
      latestVersion: latestVersion,
      latestBuild: latestBuild,
      minBuild: minBuild,
      forceUpdate: forceUpdate,
      downloadUrl: downloadUrl,
      apkUrl: apkUrl,
      releaseNotes: releaseNotes,
    );
  } catch (_) {
    return null;
  }
}

Future<void> showAppUpdateDialog(BuildContext context, AppUpdateInfo info) {
  return showDialog<void>(
    context: context,
    barrierDismissible: !info.isRequired,
    builder: (ctx) => PopScope(
      canPop: !info.isRequired,
      child: AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.system_update_rounded),
            const SizedBox(width: 8),
            Expanded(
              child: Text('Update Available · v${info.latestVersion}'),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Installed: v${info.installedVersion} (build ${info.installedBuild})\n'
              'Latest: v${info.latestVersion} (build ${info.latestBuild})',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            Text(info.releaseNotes, style: const TextStyle(fontSize: 13.5)),
            if (info.isRequired) ...[
              const SizedBox(height: 10),
              const Text(
                'This update is required to continue using Pace.',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ],
          ],
        ),
        actions: [
          if (!info.isRequired)
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Later'),
            ),
          ElevatedButton.icon(
            onPressed: () async {
              final opened = await openExternalUrl(info.downloadUrl);
              if (!opened) {
                await Clipboard.setData(ClipboardData(text: info.downloadUrl));
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(content: Text('Download link copied: ${info.downloadUrl}')),
                  );
                }
              }
              if (!info.isRequired && ctx.mounted) {
                Navigator.pop(ctx);
              }
            },
            icon: const Icon(Icons.download_rounded, size: 18),
            label: const Text('Update Now'),
          ),
        ],
      ),
    ),
  );
}
