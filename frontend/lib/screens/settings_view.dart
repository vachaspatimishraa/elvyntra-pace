import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../services/app_updater.dart';
import '../services/reminder_bridge.dart';
import '../services/update_bridge.dart';
import '../state/pace_store.dart';
import '../theme/pace_theme.dart';
import '../widgets/focus_alarm_modal.dart';
import '../widgets/pace_branding.dart';
import '../widgets/pace_widgets.dart';
import 'admin_screen.dart';
import 'legal_screen.dart';
import 'onboarding_screen.dart';

class SettingsView extends StatelessWidget {
  const SettingsView({super.key, required this.store});
  final PaceStore store;

  Future<void> _openBugDialog(BuildContext context) async {
    final summaryCtrl = TextEditingController();
    final detailsCtrl = TextEditingController();
    String type = 'BUG';
    final send = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Report Bug or Feedback'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'BUG', label: Text('Bug')),
                  ButtonSegment(value: 'FEEDBACK', label: Text('Feedback')),
                ],
                selected: {type},
                onSelectionChanged: (s) => setModalState(() => type = s.first),
              ),
              const SizedBox(height: 10),
              TextField(controller: summaryCtrl, decoration: const InputDecoration(labelText: 'Short summary')),
              const SizedBox(height: 10),
              TextField(controller: detailsCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'What happened?')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Send')),
          ],
        ),
      ),
    );
    if (send == true && summaryCtrl.text.trim().length >= 3 && detailsCtrl.text.trim().length >= 5) {
      try {
        await store.submitBugReport(type: type, summary: summaryCtrl.text, details: detailsCtrl.text);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sent to Pace Ops inbox.')));
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
        }
      }
    }
    summaryCtrl.dispose();
    detailsCtrl.dispose();
  }

  Future<String?> _promptPinDialog(BuildContext context, {required String title}) async {
    final pinCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? err;
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: pinCtrl,
                autofocus: true,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 4,
                decoration: const InputDecoration(labelText: '4-digit PIN'),
              ),
              TextField(
                controller: confirmCtrl,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 4,
                decoration: const InputDecoration(labelText: 'Confirm 4-digit PIN'),
              ),
              if (err != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(err!, style: TextStyle(color: context.tk.danger, fontSize: 12)),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final p = pinCtrl.text.trim();
                final c = confirmCtrl.text.trim();
                if (!RegExp(r'^\d{4}$').hasMatch(p)) {
                  setModalState(() => err = 'Enter exactly 4 digits.');
                  return;
                }
                if (p != c) {
                  setModalState(() => err = 'PINs do not match.');
                  return;
                }
                Navigator.pop(ctx, p);
              },
              child: const Text('Save PIN'),
            ),
          ],
        ),
      ),
    );
    pinCtrl.dispose();
    confirmCtrl.dispose();
    return res;
  }

  Future<void> _openFaqDialog(BuildContext context) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Help & FAQs'),
          content: const SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Does it work offline?', style: TextStyle(fontWeight: FontWeight.w700)),
                Text('Yes. Tap "Continue offline without signing up" on launch — all tracks, tasks & progress stay saved locally on your device.\n'),
                Text('Does my data sync across devices?', style: TextStyle(fontWeight: FontWeight.w700)),
                Text('Yes. When signed in, your tracks, syllabus progress, systems, and tasks automatically sync to the cloud.\n'),
                Text('What files can I import?', style: TextStyle(fontWeight: FontWeight.w700)),
                Text('JSON & CSV only (no PDF import).\n'),
                Text('How do I create custom stages?', style: TextStyle(fontWeight: FontWeight.w700)),
                Text('In Syllabus → + New track (or Edit track) → Stage preset → Custom stages.'),
              ],
            ),
          ),
          actions: [
            ElevatedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Got it')),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    final width = MediaQuery.of(context).size.width;
    final isTwoCol = width >= 768;
    final isDesktop = width >= 1024;
    final user = store.currentUser;
    final isOffline = store.authMode == AppAuthMode.offline;

    final leftCol = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GroupLbl('APPEARANCE'),
        _SettingsCard(
          children: [
            Padding(
              padding: const EdgeInsets.all(13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const SettingsIconBox(icon: Icons.palette_outlined, lime: true),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Theme', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: tk.text)),
                            Text('Defaults to System. App bar stays clean.',
                                style: TextStyle(fontSize: 11.5, color: tk.textMuted)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(value: ThemeMode.system, label: Text('System')),
                        ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                        ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                      ],
                      selected: {store.themeMode},
                      onSelectionChanged: (sel) => store.setThemeMode(sel.first),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        _GroupLbl('SECURITY & DATA'),
        _SettingsCard(
          children: [
            _SwitchRow(
              icon: Icons.lock_outline,
              title: 'App Lock (4-digit PIN)',
              subtitle: store.appLockEnabled ? 'Active · Protected with your PIN' : 'Set a custom PIN to protect your data',
              value: store.appLockEnabled,
              onChanged: (v) async {
                if (v) {
                  final pin = store.lockPin ?? await _promptPinDialog(context, title: 'Set App Lock PIN');
                  if (pin != null) store.configureAppLock(enabled: true, pin: pin);
                } else {
                  store.configureAppLock(enabled: false);
                }
              },
            ),
            if (store.appLockEnabled) ...[
              _NavRow(
                icon: Icons.password_outlined,
                title: 'Change PIN',
                subtitle: 'Update your 4-digit App Lock PIN',
                onTap: () async {
                  final pin = await _promptPinDialog(context, title: 'Change App Lock PIN');
                  if (pin != null && context.mounted) {
                    store.configureAppLock(enabled: true, pin: pin);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('App Lock PIN updated.')),
                    );
                  }
                },
              ),
              _NavRow(
                icon: Icons.phonelink_lock_outlined,
                lime: true,
                title: 'Lock app now',
                subtitle: 'Opens circular PIN keypad',
                onTap: store.lockNow,
              ),
            ],
          ],
        ),
        if (store.isAdmin) ...[
          _GroupLbl('CO-WORKING ADMINS'),
          _SettingsCard(
            children: [
              _NavRow(
                icon: Icons.admin_panel_settings_outlined,
                lime: true,
                title: 'Admin & Ops Portal',
                subtitle: 'Role: ${user?.role} · Templates, bugs & broadcasts',
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AdminScreen(store: store))),
              ),
            ],
          ),
        ],
      ],
    );

    final rightCol = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GroupLbl('NOTIFICATIONS & RING'),
        _SettingsCard(
          children: [
            _SwitchRow(
              icon: Icons.notifications_outlined,
              lime: true,
              title: 'Enable notifications',
              subtitle: 'Master switch for all alerts (uses system tone)',
              value: store.notifications.masterEnabled,
              onChanged: (v) => store.updateNotifications((n) => n.masterEnabled = v),
            ),
            _SwitchRow(
              icon: Icons.repeat_rounded,
              title: 'Repeat ring until dismissed',
              subtitle: 'Keeps ringing until Snooze or Stop',
              value: store.notifications.repeatUntilDismissed,
              onChanged: (v) => store.updateNotifications((n) => n.repeatUntilDismissed = v),
            ),
            _SwitchRow(
              icon: Icons.alarm_outlined,
              title: 'Task reminders & Focus Timer',
              subtitle: 'Alerts at offset before due time',
              value: store.notifications.taskReminders,
              onChanged: (v) => store.updateNotifications((n) => n.taskReminders = v),
            ),
            _SwitchRow(
              icon: Icons.wb_sunny_outlined,
              title: 'Daily morning plan & check-in',
              subtitle: '07:30 morning · 21:30 evening',
              value: store.notifications.morningPlan,
              onChanged: (v) => store.updateNotifications((n) => n.morningPlan = v),
            ),
            _NavRow(
              icon: Icons.ring_volume_outlined,
              lime: true,
              title: 'Test Ring Alarm & Notification',
              subtitle: 'Preview drawer alert + system tone + snooze',
              onTap: () async {
                await requestReminderPermission();
                showOsNotification(
                  title: 'Pace Test Reminder',
                  body: 'Notifications and sound are working properly!',
                  tag: 'pace-test',
                );
                playReminderTone(
                  tone: 'system',
                  repeat: store.notifications.repeatUntilDismissed,
                );
                if (!context.mounted) return;
                await showRingingAlarmModal(
                  context,
                  title: 'Test Reminder Alarm',
                  subtitle: 'Choose a snooze preset (2m, 5m, 10m, 15m, or Custom).',
                  ringToneLabel: store.ringToneLabel,
                  onSnoozeMinutes: (m) => ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text('Snoozed for $m minutes.'))),
                  onMarkDone: () => ScaffoldMessenger.of(context)
                      .showSnackBar(const SnackBar(content: Text('Marked done.'))),
                );
              },
            ),
          ],
        ),
        _GroupLbl('DEVICE PERMISSIONS'),
        const _DevicePermissionsCard(),
        _GroupLbl('SUPPORT & ABOUT'),
        _SettingsCard(
          children: [
            _NavRow(
              icon: Icons.explore_outlined,
              title: 'App Guide (3-page tour)',
              subtitle: 'How Tracks, Systems & Reminders work',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => OnboardingScreen(store: store, isReplay: true),
                ),
              ),
            ),
            _NavRow(
              icon: Icons.help_outline_rounded,
              title: 'Help & FAQs',
              subtitle: 'Offline mode, imports, reminders',
              onTap: () => _openFaqDialog(context),
            ),
            _NavRow(
              icon: Icons.bug_report_outlined,
              title: 'Report a Bug / Feedback',
              subtitle: 'Sends directly to Pace Ops',
              onTap: () => _openBugDialog(context),
            ),
            _NavRow(
              icon: Icons.description_outlined,
              title: 'Terms & Conditions',
              subtitle: 'elvyntra-pace.vercel.app/terms',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const LegalScreen(isPrivacy: false)),
              ),
            ),
            _NavRow(
              icon: Icons.privacy_tip_outlined,
              title: 'Privacy Policy',
              subtitle: 'elvyntra-pace.vercel.app/privacy',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const LegalScreen(isPrivacy: true)),
              ),
            ),
            if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
              _NavRow(
                icon: Icons.system_update_rounded,
                title: 'Check for updates',
                subtitle: 'Opens Pace download page if a newer APK is available',
                onTap: () async {
                  final installed = await getInstalledAppVersion();
                  final info = await checkForAppUpdate(store.api);
                  if (!context.mounted) return;
                  if (info == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Pace v${installed.version} is up to date.'),
                      ),
                    );
                    return;
                  }
                  await showAppUpdateDialog(context, info);
                },
              ),
            Padding(
              padding: const EdgeInsets.all(13),
              child: Row(
                children: [
                  const PaceAppIcon(size: 38),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Pace v1.0.1', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: tk.text)),
                        Text('powered by elvyntra · Offline-First', style: TextStyle(fontSize: 11.5, color: tk.textMuted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );

    return ListView(
      padding: EdgeInsets.fromLTRB(isDesktop ? 22 : 14, 14, isDesktop ? 22 : 14, isDesktop ? 28 : 100),
      children: [
        // Exact prototype `.profile-card`
        Container(
          padding: const EdgeInsets.all(14),
          margin: const EdgeInsets.only(bottom: 4),
          decoration: BoxDecoration(
            color: tk.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: tk.border),
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: tk.doneBorder, width: 1.8),
                ),
                child: CircleAvatar(
                  backgroundColor: tk.limeTint,
                  foregroundColor: tk.limeText,
                  backgroundImage: (user?.avatarUrl != null && user!.avatarUrl!.isNotEmpty)
                      ? NetworkImage(user.avatarUrl!)
                      : null,
                  child: (user?.avatarUrl != null && user!.avatarUrl!.isNotEmpty)
                      ? null
                      : Text(user?.initials ?? 'U', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(user?.name ?? 'Offline Learner',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: tk.text)),
                    Text(
                      isOffline ? 'Offline mode · Local storage active' : (user?.email ?? ''),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: tk.textMuted),
                    ),
                  ],
                ),
              ),
              OutlinedButton(
                onPressed: store.logout,
                child: Text(isOffline ? 'Sign In' : 'Log Out', maxLines: 1, softWrap: false),
              ),
            ],
          ),
        ),
        if (isTwoCol)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: leftCol),
              const SizedBox(width: 14),
              Expanded(child: rightCol),
            ],
          )
        else ...[
          leftCol,
          rightCol,
        ],
      ],
    );
  }
}

class _GroupLbl extends StatelessWidget {
  const _GroupLbl(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: context.tk.textMuted,
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    final separated = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) separated.add(Divider(height: 1, color: tk.border));
      separated.add(children[i]);
    }
    return Container(
      decoration: BoxDecoration(
        color: tk.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tk.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: separated),
    );
  }
}

class _NavRow extends StatelessWidget {
  const _NavRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.lime = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool lime;

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
        child: Row(
          children: [
            SettingsIconBox(icon: icon, lime: lime),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: tk.text)),
                  Text(subtitle, style: TextStyle(fontSize: 11.5, color: tk.textMuted)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: tk.textMuted),
          ],
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.lime = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool lime;

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
      child: Row(
        children: [
          SettingsIconBox(icon: icon, lime: lime),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: tk.text)),
                Text(subtitle, style: TextStyle(fontSize: 11.5, color: tk.textMuted)),
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _DevicePermissionsCard extends StatefulWidget {
  const _DevicePermissionsCard();

  @override
  State<_DevicePermissionsCard> createState() => _DevicePermissionsCardState();
}

class _DevicePermissionsCardState extends State<_DevicePermissionsCard> with WidgetsBindingObserver {
  String _notifStatus = getReminderPermissionStatus();
  String _storageStatus = getStoragePermissionStatus();
  String _exactStatus = getExactAlarmPermissionStatus();

  bool get _isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    await refreshPermissionStatuses();
    if (!mounted) return;
    setState(() {
      _notifStatus = getReminderPermissionStatus();
      _storageStatus = getStoragePermissionStatus();
      _exactStatus = getExactAlarmPermissionStatus();
    });
  }

  @override
  Widget build(BuildContext context) {
    return _SettingsCard(
      children: [
        _NavRow(
          icon: Icons.notifications_active_outlined,
          lime: _notifStatus != 'granted',
          title: 'Notifications permission',
          subtitle: _notifStatus == 'granted'
              ? 'Allowed · Reminders appear in notification drawer'
              : _notifStatus == 'blocked'
                  ? 'Blocked · Tap to open app settings'
                  : 'Status: $_notifStatus · Tap to allow drawer alerts',
          onTap: () async {
            final granted = await requestReminderPermission();
            await _refresh();
            if (!granted && _notifStatus == 'blocked') {
              await openDeviceAppSettings();
            }
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  granted
                      ? 'Notifications enabled! Reminders will appear in your drawer.'
                      : 'Allow notifications in your phone/browser settings to see alerts.',
                ),
              ),
            );
          },
        ),
        if (_isAndroid) ...[
          _NavRow(
            icon: Icons.alarm_on_outlined,
            lime: _exactStatus != 'granted',
            title: 'Exact reminder alarms',
            subtitle: _exactStatus == 'granted'
                ? 'Allowed · Alerts ring on the exact minute'
                : 'Tap to let reminders fire on time when app is closed',
            onTap: () async {
              final ok = await requestExactAlarmPermission();
              await _refresh();
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    ok
                        ? 'Exact alarms enabled!'
                        : 'You can enable "Alarms & reminders" in Android settings.',
                  ),
                ),
              );
            },
          ),
          _NavRow(
            icon: Icons.folder_open_outlined,
            title: 'Storage & file access',
            subtitle: _storageStatus == 'granted'
                ? 'Storage permission allowed · JSON & CSV ready'
                : 'Android 13+ uses system file picker (no popup needed)',
            onTap: () async {
              await requestStoragePermission();
              await _refresh();
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    _storageStatus == 'granted'
                        ? 'Storage access granted.'
                        : 'On Android 13+, the system file picker grants access only to the JSON/CSV file you pick.',
                  ),
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}
