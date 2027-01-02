import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';
import '../services/app_updater.dart';
import '../services/reminder_bridge.dart';
import '../state/pace_store.dart';
import '../theme/pace_theme.dart';
import '../widgets/floating_nav_bar.dart';
import '../widgets/focus_alarm_modal.dart';
import '../widgets/pace_branding.dart';
import '../widgets/pace_widgets.dart';
import 'settings_view.dart';
import 'syllabus_view.dart';
import 'systems_view.dart';
import 'todo_view.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.store});
  final PaceStore store;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  Timer? _reminderTimer;
  Timer? _permTimer;
  Timer? _updateTimer;
  bool _alarmOpen = false;
  bool _updateDialogShown = false;

  PaceStore get store => widget.store;

  static const _titles = ['To-Do', 'Syllabus', 'Systems', 'Settings'];

  @override
  void initState() {
    super.initState();
    _reminderTimer = Timer.periodic(const Duration(seconds: 5), (_) => _checkReminders());
    unawaited(_bootstrapNativePermissions());
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      _updateTimer = Timer(const Duration(seconds: 2), _checkForUpdate);
    }
  }

  Future<void> _checkForUpdate() async {
    if (!mounted || _updateDialogShown) return;
    final info = await checkForAppUpdate(store.api);
    if (!mounted || info == null || _updateDialogShown) return;
    _updateDialogShown = true;
    await showAppUpdateDialog(context, info);
  }

  Future<void> _bootstrapNativePermissions() async {
    await initReminders();
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('pace_android_perms_prompted') == true) return;
      await prefs.setBool('pace_android_perms_prompted', true);
      if (!mounted) return;
      _permTimer = Timer(const Duration(milliseconds: 500), () {
        if (!mounted) return;
        unawaited(requestStartupPermissions());
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _reminderTimer?.cancel();
    _permTimer?.cancel();
    _updateTimer?.cancel();
    super.dispose();
  }

  void _checkReminders() {
    if (!mounted || _alarmOpen) return;
    final dueList = store.takeDueReminders();
    if (dueList.isEmpty) return;
    final task = dueList.first;
    final subtitle = [
      if (task.dueTime != null) 'Due at ${task.dueTime}',
      if (task.reminderOffsetMins != null) formatReminderOffset(task.reminderOffsetMins),
    ].join(' · ');

    showOsNotification(
      title: 'Pace Reminder: ${task.title}',
      body: subtitle.isEmpty ? 'Time to work on this task!' : subtitle,
      tag: 'pace-todo-${task.id}',
    );
    if (task.ringAlarm) {
      playReminderTone(
        tone: 'system',
        repeat: store.notifications.repeatUntilDismissed,
      );
    }

    _alarmOpen = true;
    showRingingAlarmModal(
      context,
      title: task.title,
      subtitle: subtitle.isEmpty ? 'Scheduled task reminder' : subtitle,
      ringToneLabel: store.ringToneLabel,
      onSnoozeMinutes: (mins) {
        store.snoozeTodo(task.id, mins);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Snoozed "${task.title}" for $mins min.')),
          );
        }
      },
      onMarkDone: () => store.toggleTodo(task.id),
      onDismiss: () => store.clearTodoSnooze(task.id),
    ).whenComplete(() => _alarmOpen = false);
  }

  Widget _activePage() {
    final page = switch (store.activeTab) {
      0 => TodoView(key: const ValueKey('tab-todo'), store: store),
      1 => SyllabusView(key: const ValueKey('tab-syllabus'), store: store),
      2 => SystemsView(key: const ValueKey('tab-systems'), store: store),
      _ => SettingsView(key: const ValueKey('tab-settings'), store: store),
    };
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 170),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: page,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    final width = MediaQuery.of(context).size.width;
    final isDesktop = width >= 1024;
    final isTabletUp = width >= 768;
    final brightness = Theme.of(context).brightness;

    if (isDesktop) {
      return Scaffold(
        body: Row(
          children: [
            // Persistent 228px Desktop Sidebar matching prototype `.sidebar`
            Container(
              width: 228,
              decoration: BoxDecoration(
                color: tk.surface,
                border: Border(right: BorderSide(color: tk.border)),
              ),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.fromLTRB(6, 2, 6, 14),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          border: Border(bottom: BorderSide(color: tk.border)),
                        ),
                        child: const Align(
                          alignment: Alignment.centerLeft,
                          child: PaceSidebarBrand(),
                        ),
                      ),
                      ...List.generate(4, (i) {
                        const outlineIcons = [
                          Icons.check_box_outlined,
                          Icons.menu_book_outlined,
                          Icons.hub_outlined,
                          Icons.settings_outlined,
                        ];
                        const filledIcons = [
                          Icons.check_box_rounded,
                          Icons.menu_book_rounded,
                          Icons.hub_rounded,
                          Icons.settings_rounded,
                        ];
                        final active = store.activeTab == i;
                        final accent = PaceColors.tabAccent(i, brightness);
                        final soft = PaceColors.tabSoft(i, brightness);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(9),
                            onTap: () => store.setTab(i),
                            child: Container(
                              height: 38,
                              decoration: BoxDecoration(
                                color: active ? soft : Colors.transparent,
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 3,
                                    height: active ? 20 : 0,
                                    decoration: BoxDecoration(
                                      color: accent,
                                      borderRadius: const BorderRadius.horizontal(right: Radius.circular(3)),
                                    ),
                                  ),
                                  const SizedBox(width: 9),
                                  Icon(
                                    active ? filledIcons[i] : outlineIcons[i],
                                    size: 18,
                                    color: active ? tk.text : tk.textSoft,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      _titles[i],
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                                        color: active ? tk.text : tk.textSoft,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                      const Spacer(),
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => store.setTab(3),
                        child: Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: tk.surface2,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: tk.border),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: store.activeTab == 3 ? PaceColors.lime : tk.borderStrong,
                                    width: 1.5,
                                  ),
                                ),
                                child: CircleAvatar(
                                  backgroundColor: tk.limeTint,
                                  foregroundColor: tk.limeText,
                                  child: Text(
                                    store.currentUser?.initials ?? 'U',
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      store.currentUser?.name ?? 'Offline Learner',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: tk.text),
                                    ),
                                    Text(
                                      store.currentUser?.email.isNotEmpty == true
                                          ? store.currentUser!.email
                                          : 'Offline mode',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 10.5, color: tk.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: Column(
                children: [
                  _PaceHeader(
                    isDesktop: true,
                    showSearchLabel: true,
                    title: _titles[store.activeTab],
                    tabIndex: store.activeTab,
                    onSearch: () => showGlobalSearchModal(context, store),
                  ),
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1120),
                        child: _activePage(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      extendBody: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(56),
        child: _PaceHeader(
          isDesktop: false,
          showSearchLabel: isTabletUp,
          title: _titles[store.activeTab],
          tabIndex: store.activeTab,
          onSearch: () => showGlobalSearchModal(context, store),
        ),
      ),
      body: _activePage(),
      bottomNavigationBar: FloatingPillBottomNav(
        activeIndex: store.activeTab,
        user: store.currentUser,
        onSelect: store.setTab,
      ),
    );
  }
}

class _PaceHeader extends StatelessWidget {
  const _PaceHeader({
    required this.isDesktop,
    required this.showSearchLabel,
    required this.title,
    required this.tabIndex,
    required this.onSearch,
  });

  final bool isDesktop;
  final bool showSearchLabel;
  final String title;
  final int tabIndex;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    final accent = PaceColors.tabAccent(tabIndex, Theme.of(context).brightness);

    return Container(
      decoration: BoxDecoration(
        color: tk.surface,
        border: Border(bottom: BorderSide(color: tk.border)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: isDesktop ? 22 : 14, vertical: 10),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (isDesktop)
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.02,
                            color: tk.text,
                          ),
                        ),
                      ],
                    )
                  else
                    const PaceWordmark(height: 22),
                  InkWell(
                    borderRadius: BorderRadius.circular(9),
                    onTap: onSearch,
                    child: Container(
                      height: 35,
                      padding: EdgeInsets.symmetric(horizontal: showSearchLabel ? 12 : 10),
                      decoration: BoxDecoration(
                        color: tk.surface2,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: tk.border),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.search_rounded, size: 16, color: tk.textSoft),
                          if (showSearchLabel) ...[
                            const SizedBox(width: 7),
                            Text(
                              'Search',
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: tk.textSoft),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
