import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../services/reminder_bridge.dart';
import '../state/pace_store.dart';
import '../theme/pace_theme.dart';
import '../widgets/focus_alarm_modal.dart';
import '../widgets/pace_widgets.dart';

class TodoView extends StatefulWidget {
  const TodoView({super.key, required this.store});
  final PaceStore store;

  @override
  State<TodoView> createState() => _TodoViewState();
}

class _TodoViewState extends State<TodoView> {
  final _quickCtrl = TextEditingController();
  String _filter = 'All';

  @override
  void dispose() {
    _quickCtrl.dispose();
    super.dispose();
  }

  void _quickAdd() {
    final text = _quickCtrl.text.trim();
    if (text.isEmpty) return;
    widget.store.addTodo(
      PaceTodo(
        id: 'todo-${DateTime.now().microsecondsSinceEpoch}',
        title: text,
        dueDate: DateTime.now().toIso8601String().substring(0, 10),
        dueTime: '18:00',
        reminderOffsetMins: 15,
        ringAlarm: true,
      ),
    );
    _quickCtrl.clear();
  }

  Future<void> _openTaskModal({PaceTodo? existing}) async {
    final titleCtrl = TextEditingController(text: existing?.title ?? _quickCtrl.text);
    DateTime pickedDate = DateTime.tryParse(existing?.dueDate ?? '') ?? DateTime.now();
    TimeOfDay pickedTime = _parseTime(existing?.dueTime) ?? const TimeOfDay(hour: 18, minute: 30);
    int? reminderOffset = existing != null ? existing.reminderOffsetMins : 15;
    bool ringAlarm = existing?.ringAlarm ?? true;
    PacePriority priority = existing?.priority ?? PacePriority.medium;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 24),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(existing == null ? 'New Task with Reminder' : 'Edit Task',
                    style: Theme.of(ctx).textTheme.titleMedium),
                const SizedBox(height: 12),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Task title'),
                  autofocus: true,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final d = await showDatePicker(
                            context: ctx,
                            firstDate: DateTime(2025),
                            lastDate: DateTime(2035),
                            initialDate: pickedDate,
                          );
                          if (d != null) setModalState(() => pickedDate = d);
                        },
                        icon: const Icon(Icons.calendar_today_outlined, size: 15),
                        label: Text(pickedDate.toIso8601String().substring(0, 10), maxLines: 1, softWrap: false),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final t = await showTimePicker(context: ctx, initialTime: pickedTime);
                          if (t != null) setModalState(() => pickedTime = t);
                        },
                        icon: const Icon(Icons.schedule_outlined, size: 15),
                        label: Text(pickedTime.format(ctx), maxLines: 1, softWrap: false),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int?>(
                  initialValue: reminderOffsetLabels.containsKey(reminderOffset) ? reminderOffset : -1,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Remind me before due time'),
                  items: [
                    ...reminderOffsetLabels.entries.map(
                      (e) => DropdownMenuItem<int?>(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)),
                    ),
                    DropdownMenuItem<int?>(
                      value: -1,
                      child: Text(
                        (reminderOffset != null && !reminderOffsetLabels.containsKey(reminderOffset))
                            ? 'Custom (${formatReminderOffset(reminderOffset)})'
                            : 'Custom time before…',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  onChanged: (v) async {
                    if (v == -1) {
                      final ctrl = TextEditingController(
                        text: (reminderOffset != null && reminderOffset! > 0) ? '$reminderOffset' : '45',
                      );
                      final customVal = await showDialog<int>(
                        context: ctx,
                        builder: (dCtx) => AlertDialog(
                          title: const Text('Custom Reminder Time'),
                          content: TextField(
                            controller: ctrl,
                            autofocus: true,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Minutes before due time (0 = exact time)',
                              hintText: 'e.g. 5, 10, 45, 60, 120',
                              suffixText: 'min',
                            ),
                            onSubmitted: (_) {
                              final parsed = int.tryParse(ctrl.text.trim());
                              if (parsed != null && parsed >= 0 && parsed <= 10080) {
                                Navigator.pop(dCtx, parsed);
                              }
                            },
                          ),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Cancel')),
                            ElevatedButton(
                              onPressed: () {
                                final parsed = int.tryParse(ctrl.text.trim());
                                if (parsed != null && parsed >= 0 && parsed <= 10080) {
                                  Navigator.pop(dCtx, parsed);
                                }
                              },
                              child: const Text('Set'),
                            ),
                          ],
                        ),
                      );
                      ctrl.dispose();
                      if (customVal != null) {
                        setModalState(() => reminderOffset = customVal);
                      }
                    } else {
                      setModalState(() => reminderOffset = v);
                    }
                  },
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ring notification tone', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                  subtitle: const Text('Shows notification + Snooze (2m, 5m, 10m, Custom)', style: TextStyle(fontSize: 11.5)),
                  value: ringAlarm,
                  onChanged: (v) => setModalState(() => ringAlarm = v),
                ),
                Wrap(
                  spacing: 6,
                  children: PacePriority.values
                      .map((p) => ChoiceChip(
                            label: Text(p.name.toUpperCase()),
                            selected: priority == p,
                            onSelected: (_) => setModalState(() => priority = p),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 14),
                ElevatedButton(
                  onPressed: () {
                    final title = titleCtrl.text.trim();
                    if (title.isEmpty) return;
                    final hh = pickedTime.hour.toString().padLeft(2, '0');
                    final mm = pickedTime.minute.toString().padLeft(2, '0');
                    final task = PaceTodo(
                      id: existing?.id ?? 'todo-${DateTime.now().microsecondsSinceEpoch}',
                      title: title,
                      topicId: existing?.topicId,
                      stageKey: existing?.stageKey,
                      dueDate: pickedDate.toIso8601String().substring(0, 10),
                      dueTime: '$hh:$mm',
                      reminderOffsetMins: reminderOffset,
                      ringAlarm: ringAlarm,
                      priority: priority,
                      completed: existing?.completed ?? false,
                    );
                    if (reminderOffset != null) {
                      requestReminderPermission();
                    }
                    if (existing == null) {
                      widget.store.addTodo(task);
                      _quickCtrl.clear();
                    } else {
                      widget.store.updateTodo(task);
                    }
                    Navigator.pop(ctx);
                  },
                  child: Text(existing == null ? 'Save Task' : 'Update Task', maxLines: 1, softWrap: false),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    titleCtrl.dispose();
  }

  TimeOfDay? _parseTime(String? raw) {
    if (raw == null || !raw.contains(':')) return null;
    final parts = raw.split(':');
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    return TimeOfDay(hour: h.clamp(0, 23), minute: m.clamp(0, 59));
  }

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    final width = MediaQuery.of(context).size.width;
    final isDesktop = width >= 1024;
    final accent = PaceColors.tabAccent(0, Theme.of(context).brightness);

    final all = widget.store.todos;
    final doneCount = all.where((t) => t.completed).length;
    final dueCount = all.where((t) => !t.completed).length;
    final alarmCount = all.where((t) => !t.completed && t.ringAlarm).length;
    final pct = all.isEmpty ? 0.0 : (doneCount / all.length) * 100;

    final filtered = all.where((t) {
      if (_filter == 'From syllabus') return t.topicId != null;
      if (_filter == 'Free tasks') return t.topicId == null;
      if (_filter == 'With reminder') return t.reminderOffsetMins != null;
      return true;
    }).toList();

    final active = filtered.where((t) => !t.completed).toList();
    final completed = filtered.where((t) => t.completed).toList();

    final mainCol = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PaceSummaryCard(
          tabIndex: 0,
          label: 'TO-DO · DAILY PLAN',
          heading: dueCount == 0 ? 'All caught up' : '$dueCount task${dueCount == 1 ? '' : 's'} remaining',
          percent: pct,
          stats: [
            (label: 'Done', value: '$doneCount'),
            (label: 'Remaining', value: '$dueCount'),
            (label: 'Ring alarms', value: '$alarmCount'),
          ],
        ),
        if (!isDesktop) ...[
          FocusTimerCard(
            accent: accent,
            onComplete: () => showRingingAlarmModal(
              context,
              title: 'Focus session complete!',
              subtitle: 'Take a short break and check off your next task.',
              ringToneLabel: widget.store.ringToneLabel,
            ),
          ),
          const SizedBox(height: 11),
        ],
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _quickCtrl,
                decoration: InputDecoration(
                  hintText: 'Add a task and press Enter...',
                  fillColor: tk.surface,
                  prefixIcon: Icon(Icons.add_task_outlined, size: 18, color: tk.textMuted),
                ),
                onSubmitted: (_) => _quickAdd(),
              ),
            ),
            const SizedBox(width: 7),
            OutlinedButton(
              style: OutlinedButton.styleFrom(backgroundColor: tk.surface),
              onPressed: () => _openTaskModal(),
              child: const Text('+ Details', maxLines: 1, softWrap: false),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: ['All', 'From syllabus', 'Free tasks', 'With reminder'].map((f) {
              final sel = _filter == f;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: InkWell(
                  borderRadius: BorderRadius.circular(7),
                  onTap: () => setState(() => _filter = f),
                  child: Container(
                    height: 30,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: sel ? tk.limeTint : tk.surface,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: sel ? tk.doneBorder : tk.border),
                    ),
                    child: Text(
                      f,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: sel ? FontWeight.w700 : FontWeight.w600,
                        color: sel ? tk.limeText : tk.textSoft,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 12),
        if (active.isNotEmpty) ...[
          _SectionHdr(title: 'Active tasks', count: '${active.length}', accent: accent),
          ...active.map((t) => _TodoCard(
                todo: t,
                store: widget.store,
                onEdit: () => _openTaskModal(existing: t),
              )),
        ],
        if (completed.isNotEmpty) ...[
          _SectionHdr(title: 'Completed today', count: '${completed.length}', accent: tk.doneBorder),
          ...completed.map((t) => _TodoCard(
                todo: t,
                store: widget.store,
                onEdit: () => _openTaskModal(existing: t),
              )),
        ],
        if (active.isEmpty && completed.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: tk.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tk.border),
            ),
            child: Column(
              children: [
                Icon(Icons.check_circle_outline, size: 32, color: tk.limeText),
                const SizedBox(height: 8),
                Text('No tasks in "$_filter"', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text('Add a task above or queue the next stage from Syllabus.',
                    textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
      ],
    );

    if (isDesktop) {
      final upcomingAlarms = all.where((t) => !t.completed && t.reminderOffsetMins != null).toList();
      return ListView(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 28),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 15, child: mainCol),
              const SizedBox(width: 16),
              Expanded(
                flex: 10,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FocusTimerCard(
                      accent: accent,
                      onComplete: () => showRingingAlarmModal(
                        context,
                        title: 'Focus session complete!',
                        subtitle: 'Take a short break and check off your next task.',
                        ringToneLabel: widget.store.ringToneLabel,
                      ),
                    ),
                    const SizedBox(height: 11),
                    Container(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: tk.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: tk.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  'Upcoming Reminders',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleMedium,
                                ),
                              ),
                              TextButton(
                                onPressed: () async {
                                  await requestReminderPermission();
                                  showOsNotification(
                                    title: upcomingAlarms.isNotEmpty
                                        ? 'Pace Reminder: ${upcomingAlarms.first.title}'
                                        : 'Pace Test Reminder',
                                    body: 'Ringtone & notification drawer preview',
                                    tag: 'pace-preview',
                                  );
                                  playReminderTone(
                                    tone: widget.store.notifications.ringTone,
                                    repeat: widget.store.notifications.repeatUntilDismissed,
                                  );
                                  if (!context.mounted) return;
                                  await showRingingAlarmModal(
                                    context,
                                    title: upcomingAlarms.isNotEmpty
                                        ? upcomingAlarms.first.title
                                        : 'Test Reminder Alarm',
                                    subtitle: 'Previewing ${widget.store.ringToneLabel}',
                                    ringToneLabel: widget.store.ringToneLabel,
                                    onSnoozeMinutes: (mins) {
                                      if (upcomingAlarms.isNotEmpty) {
                                        widget.store.snoozeTodo(upcomingAlarms.first.id, mins);
                                      }
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(content: Text('Snoozed for $mins min')),
                                        );
                                      }
                                    },
                                  );
                                },
                                child: Text('Test Ring', style: TextStyle(fontSize: 12, color: tk.limeText, fontWeight: FontWeight.w700)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          if (upcomingAlarms.isEmpty)
                            Text('No reminders scheduled.', style: TextStyle(fontSize: 12.5, color: tk.textMuted))
                          else
                            ...upcomingAlarms.map((t) => Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 5),
                                  child: Row(
                                    children: [
                                      Icon(
                                        t.ringAlarm ? Icons.alarm_on_rounded : Icons.notifications_outlined,
                                        size: 16,
                                        color: t.ringAlarm ? tk.limeText : tk.textMuted,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(t.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: tk.text)),
                                      ),
                                      Text(t.dueTime ?? '',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: tk.textMuted,
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                          )),
                                    ],
                                  ),
                                )),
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
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 100),
      children: [mainCol],
    );
  }
}

class _SectionHdr extends StatelessWidget {
  const _SectionHdr({required this.title, required this.count, required this.accent});
  final String title;
  final String count;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 10, 2, 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(width: 6, height: 6, decoration: BoxDecoration(color: accent, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Text(title, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: tk.textSoft)),
            ],
          ),
          Text(count, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: tk.textMuted)),
        ],
      ),
    );
  }
}

class _TodoCard extends StatelessWidget {
  const _TodoCard({required this.todo, required this.store, required this.onEdit});
  final PaceTodo todo;
  final PaceStore store;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    final tabSoft = PaceColors.tabSoft(0, Theme.of(context).brightness);
    final tabAccent = PaceColors.tabAccent(0, Theme.of(context).brightness);

    return Opacity(
      opacity: todo.completed ? 0.56 : 1,
      child: Container(
        margin: const EdgeInsets.only(bottom: 7),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: tk.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: tk.border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => store.toggleTodo(todo.id),
              child: Container(
                width: 20,
                height: 20,
                margin: const EdgeInsets.only(top: 2),
                decoration: BoxDecoration(
                  color: todo.completed ? PaceColors.lime : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: todo.completed ? PaceColors.lime : tk.borderStrong,
                    width: 1.5,
                  ),
                ),
                child: todo.completed
                    ? const Icon(Icons.check_rounded, size: 14, color: PaceColors.carbon)
                    : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    todo.title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: tk.text,
                      decoration: todo.completed ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    children: [
                      if (todo.topicId != null)
                        InkWell(
                          borderRadius: BorderRadius.circular(5),
                          onTap: () => store.jumpToTopic(todo.topicId!),
                          child: _TagChip(text: 'Syllabus ↗', bg: tabSoft, fg: tabAccent),
                        ),
                      if (todo.dueDate != null || todo.dueTime != null)
                        _TagChip(
                          text: [if (todo.dueDate != null) todo.dueDate!, if (todo.dueTime != null) todo.dueTime!].join(' · '),
                          bg: tk.surface2,
                          fg: tk.textSoft,
                        ),
                      if (todo.reminderOffsetMins != null)
                        _TagChip(
                          text: todo.ringAlarm
                              ? 'Alarm · ${formatReminderOffset(todo.reminderOffsetMins)}'
                              : formatReminderOffset(todo.reminderOffsetMins),
                          bg: todo.ringAlarm ? tk.limeTint : tk.surface2,
                          fg: todo.ringAlarm ? tk.limeText : tk.textSoft,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            _SmallIconBtn(icon: Icons.edit_outlined, tooltip: 'Edit', onTap: onEdit),
            const SizedBox(width: 4),
            _SmallIconBtn(
              icon: Icons.delete_outline,
              tooltip: 'Delete',
              onTap: () {
                store.deleteTodo(todo.id);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: const Text('Task deleted'),
                    action: SnackBarAction(label: 'Undo', onPressed: store.undoDeleteTodo),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip({required this.text, required this.bg, required this.fg});
  final String text;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(5)),
      child: Text(
        text,
        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }
}

class _SmallIconBtn extends StatelessWidget {
  const _SmallIconBtn({required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: tk.surface2,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: tk.border),
          ),
          child: Icon(icon, size: 15, color: tk.textSoft),
        ),
      ),
    );
  }
}
