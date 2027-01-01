import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../state/pace_store.dart';
import '../theme/pace_theme.dart';
import '../widgets/pace_widgets.dart';

class SystemsView extends StatefulWidget {
  const SystemsView({super.key, required this.store});
  final PaceStore store;

  @override
  State<SystemsView> createState() => _SystemsViewState();
}

class _SystemsViewState extends State<SystemsView> {
  int? _phaseFilter;
  bool _gridView = false;

  Future<void> _openNewRuleDialog() async {
    final nameCtrl = TextEditingController();
    final tagsCtrl = TextEditingController();
    final kwCtrl = TextEditingController();
    int phase = 1;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('New System Rule'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'System name')),
              const SizedBox(height: 10),
              TextField(controller: tagsCtrl, decoration: const InputDecoration(labelText: 'Exact tags (comma-separated)')),
              const SizedBox(height: 10),
              TextField(controller: kwCtrl, decoration: const InputDecoration(labelText: 'Whole-word keywords (comma-separated)')),
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                initialValue: phase,
                decoration: const InputDecoration(labelText: 'Phase'),
                items: [1, 2, 3, 4].map((p) => DropdownMenuItem(value: p, child: Text('Phase $p'))).toList(),
                onChanged: (v) => setModalState(() => phase = v ?? 1),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;
                List<String> split(String s) =>
                    s.split(',').map((e) => e.trim().toLowerCase()).where((e) => e.isNotEmpty).toList();
                widget.store.addSystemRule(
                  PaceSystemRule(
                    id: 'sys-${DateTime.now().microsecondsSinceEpoch}',
                    trackId: widget.store.activeTrack.id,
                    name: name,
                    phase: phase,
                    tags: split(tagsCtrl.text),
                    keywords: split(kwCtrl.text),
                  ),
                );
                Navigator.pop(ctx);
              },
              child: const Text('Save Rule', maxLines: 1, softWrap: false),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    tagsCtrl.dispose();
    kwCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    final brightness = Theme.of(context).brightness;
    final isDesktop = MediaQuery.of(context).size.width >= 1024;
    final accent = PaceColors.tabAccent(2, brightness);
    final soft = PaceColors.tabSoft(2, brightness);
    final trackOrNull = widget.store.activeTrackOrNull;
    if (trackOrNull == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: tk.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: tk.border),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.hub_outlined, size: 40, color: accent),
                  const SizedBox(height: 12),
                  Text('No systems yet',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: tk.text)),
                  const SizedBox(height: 6),
                  Text(
                    'Create or import a syllabus track with tags first — Systems will automatically map related topics across subjects.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: tk.textMuted, height: 1.45),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    onPressed: () => widget.store.setTab(1),
                    icon: const Icon(Icons.menu_book_outlined, size: 18),
                    label: const Text('Go to Syllabus'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    final track = trackOrNull;

    final allRules = widget.store.systemRules.where((r) => r.trackId == track.id).toList();
    final rules = allRules.where((r) => _phaseFilter == null || r.phase == _phaseFilter).toList();
    final phases = allRules.map((r) => r.phase).toSet().toList()..sort();

    final flatTopics = track.subjects
        .expand((s) => s.units.expand((u) => u.topics.map((t) => (topic: t, unit: u.name))))
        .toList();

    final matchedTotal = rules.fold<int>(
      0,
      (sum, r) => sum + flatTopics.where((e) => r.matchesTopic(e.topic, e.unit)).length,
    );

    return ListView(
      padding: EdgeInsets.fromLTRB(isDesktop ? 22 : 14, 14, isDesktop ? 22 : 14, isDesktop ? 28 : 100),
      children: [
        PaceSummaryCard(
          tabIndex: 2,
          label: 'SYSTEMS · ${track.title.toUpperCase()}',
          heading: 'Cross-cutting topic map',
          percent: widget.store.trackProgressPercent(track),
          stats: [
            (label: 'Systems', value: '${allRules.length}'),
            (label: 'Phases', value: '${phases.length}'),
            (label: 'Linked topics', value: '$matchedTotal'),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _PhasePill(
                      label: 'All Phases',
                      active: _phaseFilter == null,
                      onTap: () => setState(() => _phaseFilter = null),
                    ),
                    ...phases.map(
                      (p) => _PhasePill(
                        label: 'Phase $p',
                        active: _phaseFilter == p,
                        onTap: () => setState(() => _phaseFilter = p),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: 'New system rule',
              icon: Icon(Icons.add_circle_outline, size: 20, color: tk.textSoft),
              onPressed: _openNewRuleDialog,
            ),
            IconButton(
              tooltip: _gridView ? 'List view' : 'Grid view',
              icon: Icon(_gridView ? Icons.view_list_outlined : Icons.grid_view_outlined, size: 20, color: tk.textSoft),
              onPressed: () => setState(() => _gridView = !_gridView),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (rules.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: tk.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tk.border),
            ),
            child: Column(
              children: [
                Icon(Icons.hub_outlined, size: 32, color: accent),
                const SizedBox(height: 8),
                Text('No systems configured for ${track.title}',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 3),
                Text('Add a rule using explicit tags and whole-word keywords.',
                    style: TextStyle(fontSize: 12.5, color: tk.textMuted)),
              ],
            ),
          )
        else
          LayoutBuilder(
            builder: (ctx, constraints) {
              final cols = _gridView ? (constraints.maxWidth >= 700 ? 3 : 2) : 1;
              const gap = 10.0;
              final itemW = (constraints.maxWidth - gap * (cols - 1)) / cols;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: rules.map((rule) {
                  final matched = flatTopics.where((e) => rule.matchesTopic(e.topic, e.unit)).toList();
                  var done = 0;
                  final total = matched.length * track.stages.length;
                  for (final m in matched) {
                    for (final st in track.stages) {
                      if (widget.store.isStageDone(m.topic.id, st.key)) done++;
                    }
                  }
                  final rulePct = total == 0 ? 0.0 : (done / total) * 100;

                  return SizedBox(
                    width: itemW,
                    child: Container(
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
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(5)),
                                child: Text('Phase ${rule.phase}',
                                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: accent)),
                              ),
                              Text('${rulePct.round()}%',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: tk.limeText,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  )),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(rule.name, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: tk.text)),
                          const SizedBox(height: 2),
                          Text(
                            '${matched.length} topics · tags: ${rule.tags.join(', ')}',
                            style: TextStyle(fontSize: 11.5, color: tk.textMuted),
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: LinearProgressIndicator(
                              value: rulePct / 100,
                              minHeight: 4.5,
                              backgroundColor: tk.barTrack,
                              color: tk.barFill,
                            ),
                          ),
                          const SizedBox(height: 9),
                          ...matched.take(_gridView ? 4 : 25).map((m) => Container(
                                padding: const EdgeInsets.symmetric(vertical: 6),
                                decoration: BoxDecoration(
                                  border: Border(top: BorderSide(color: tk.border)),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        m.topic.title,
                                        maxLines: _gridView ? 1 : 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: tk.text),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Wrap(
                                      spacing: 3,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        ...track.stages.map((st) {
                                          final isDone = widget.store.isStageDone(m.topic.id, st.key);
                                          return InkWell(
                                            borderRadius: BorderRadius.circular(5),
                                            onTap: () => widget.store.toggleStage(m.topic.id, st.key),
                                            child: Container(
                                              width: 24,
                                              height: 24,
                                              alignment: Alignment.center,
                                              decoration: BoxDecoration(
                                                color: isDone ? tk.doneBg : tk.surface2,
                                                borderRadius: BorderRadius.circular(5),
                                                border: Border.all(color: isDone ? tk.doneBorder : tk.border),
                                              ),
                                              child: Text(
                                                st.shortLabel,
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: isDone ? tk.doneText : tk.textMuted,
                                                ),
                                              ),
                                            ),
                                          );
                                        }),
                                        if (!_gridView)
                                          InkWell(
                                            borderRadius: BorderRadius.circular(5),
                                            onTap: () {
                                              final added = widget.store.queueNextStage(m.topic);
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                SnackBar(content: Text('Queued to To-Do: ${added.title}')),
                                              );
                                            },
                                            child: Container(
                                              width: 24,
                                              height: 24,
                                              alignment: Alignment.center,
                                              decoration: BoxDecoration(
                                                color: tk.surface2,
                                                borderRadius: BorderRadius.circular(5),
                                                border: Border.all(color: tk.border),
                                              ),
                                              child: Icon(Icons.add, size: 13, color: tk.textSoft),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              )),
                          if (_gridView && matched.length > 4)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text('+${matched.length - 4} more topics (switch to List view)',
                                  style: TextStyle(fontSize: 11, color: tk.textMuted)),
                            ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
      ],
    );
  }
}

class _PhasePill extends StatelessWidget {
  const _PhasePill({required this.label, required this.active, required this.onTap});
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? tk.limeTint : tk.surface,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: active ? tk.doneBorder : tk.border),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: active ? FontWeight.w700 : FontWeight.w600,
              color: active ? tk.limeText : tk.textSoft,
            ),
          ),
        ),
      ),
    );
  }
}
