import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../state/pace_store.dart';
import '../theme/pace_theme.dart';
import '../widgets/pace_widgets.dart';

class SyllabusView extends StatelessWidget {
  const SyllabusView({super.key, required this.store});
  final PaceStore store;

  Future<void> _openNewTrackDialog(BuildContext context) async {
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    String preset = 'VRQ';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('New Syllabus Track'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Track name (e.g. GATE CS, Reading)')),
              const SizedBox(height: 10),
              TextField(controller: descCtrl, decoration: const InputDecoration(labelText: 'Short description')),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: preset,
                decoration: const InputDecoration(labelText: 'Stage preset'),
                items: const [
                  DropdownMenuItem(value: 'VRQ', child: Text('V / R / Q (Video · Revision · Practice)')),
                  DropdownMenuItem(value: 'RNS', child: Text('R / N / S (Read · Notes · Summary)')),
                  DropdownMenuItem(value: 'LPB', child: Text('L / P / B (Learn · Practice · Build)')),
                  DropdownMenuItem(value: 'DONE', child: Text('Single checkbox (Done)')),
                ],
                onChanged: (v) => setModalState(() => preset = v ?? 'VRQ'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final title = titleCtrl.text.trim();
                if (title.isEmpty) return;
                final stages = switch (preset) {
                  'RNS' => const [
                      StageDef(key: 'R', label: 'Read', shortLabel: 'R'),
                      StageDef(key: 'N', label: 'Notes', shortLabel: 'N'),
                      StageDef(key: 'S', label: 'Summary', shortLabel: 'S'),
                    ],
                  'LPB' => const [
                      StageDef(key: 'L', label: 'Learn', shortLabel: 'L'),
                      StageDef(key: 'P', label: 'Practice', shortLabel: 'P'),
                      StageDef(key: 'B', label: 'Build', shortLabel: 'B'),
                    ],
                  'DONE' => const [StageDef(key: 'D', label: 'Done', shortLabel: '✓')],
                  _ => const [
                      StageDef(key: 'V', label: 'Video', shortLabel: 'V'),
                      StageDef(key: 'R', label: 'Revision', shortLabel: 'R'),
                      StageDef(key: 'Q', label: 'Practice', shortLabel: 'Q'),
                    ],
                };
                final nowId = DateTime.now().microsecondsSinceEpoch.toString();
                store.addTrack(
                  PaceTrack(
                    id: 'trk-$nowId',
                    title: title,
                    description: descCtrl.text.trim().isEmpty
                        ? 'Custom UUID-keyed learning track.'
                        : descCtrl.text.trim(),
                    stages: stages,
                    subjects: [
                      PaceSubject(
                        id: 'sub-$nowId',
                        name: 'Module 1',
                        units: [
                          PaceUnit(
                            id: 'unit-$nowId',
                            name: 'Getting Started',
                            topics: [
                              PaceTopic(
                                id: 'top-$nowId-1',
                                title: 'Core Fundamentals',
                                estMinutes: 30,
                                phase: 1,
                                tags: const ['core'],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                );
                Navigator.pop(ctx);
              },
              child: const Text('Create Track', maxLines: 1, softWrap: false),
            ),
          ],
        ),
      ),
    );
    titleCtrl.dispose();
    descCtrl.dispose();
  }

  double _stagePct(PaceTrack track, String stageKey) {
    num done = 0;
    num total = 0;
    for (final s in track.subjects) {
      for (final u in s.units) {
        for (final t in u.topics) {
          final w = track.weightByTime ? t.estMinutes : 1;
          total += w;
          if (store.isStageDone(t.id, stageKey)) done += w;
        }
      }
    }
    return total == 0 ? 0 : (done / total) * 100;
  }

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    final isDesktop = MediaQuery.of(context).size.width >= 1024;
    final track = store.activeTrack;
    final pct = store.trackProgressPercent(track);
    final accent = PaceColors.tabAccent(1, Theme.of(context).brightness);

    final allTopics = track.subjects.expand((s) => s.units.expand((u) => u.topics)).toList();
    final totalMins = allTopics.fold<int>(0, (acc, t) => acc + t.estMinutes * track.stages.length);
    var doneStagesCount = 0;
    var doneMins = 0;
    for (final t in allTopics) {
      for (final st in track.stages) {
        if (store.isStageDone(t.id, st.key)) {
          doneStagesCount++;
          doneMins += t.estMinutes;
        }
      }
    }
    final remainingHrs = ((totalMins - doneMins) / 60).clamp(0, 9999).toStringAsFixed(1);

    final trackStrip = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          ...store.tracks.map((t) {
            final sel = t.id == track.id;
            return Padding(
              padding: const EdgeInsets.only(right: 6),
              child: InkWell(
                borderRadius: BorderRadius.circular(7),
                onTap: () => store.setActiveTrack(t.id),
                child: Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: sel ? tk.limeTint : tk.surface2,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: sel ? tk.doneBorder : Colors.transparent),
                  ),
                  child: Text(
                    t.title,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: sel ? FontWeight.w700 : FontWeight.w600,
                      color: sel ? tk.limeText : tk.textSoft,
                    ),
                  ),
                ),
              ),
            );
          }),
          InkWell(
            borderRadius: BorderRadius.circular(7),
            onTap: () => _openNewTrackDialog(context),
            child: Container(
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: tk.borderStrong),
              ),
              child: Text('+ New track', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: tk.textMuted)),
            ),
          ),
        ],
      ),
    );

    final analyticsCard = Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tk.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tk.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Progress & Pace', style: Theme.of(context).textTheme.titleMedium),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Time')),
                  ButtonSegment(value: false, label: Text('Count')),
                ],
                selected: {track.weightByTime},
                onSelectionChanged: (_) => store.toggleWeightMode(),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: PaceRingBox(label: 'Overall', percent: pct)),
              for (final st in track.stages) ...[
                const SizedBox(width: 7),
                Expanded(
                  child: PaceRingBox(
                    label: st.label,
                    percent: _stagePct(track, st.key),
                    color: accent,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: BoxDecoration(color: tk.surface2, borderRadius: BorderRadius.circular(9)),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Remaining workload', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: tk.textSoft)),
                Text(
                  '${remainingHrs}h left',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: tk.limeText,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final accordions = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PaceSummaryCard(
          tabIndex: 1,
          label: 'SYLLABUS · ${track.title.toUpperCase()}',
          heading: track.description,
          percent: pct,
          stats: [
            (label: 'Topics', value: '${allTopics.length}'),
            (label: 'Stages done', value: '$doneStagesCount/${allTopics.length * track.stages.length}'),
            (label: 'Est. left', value: '${remainingHrs}h'),
          ],
        ),
        if (!isDesktop) analyticsCard,
        ...track.subjects.map((sub) {
          final subTopics = sub.units.expand((u) => u.topics).toList();
          var subDone = 0;
          for (final t in subTopics) {
            for (final st in track.stages) {
              if (store.isStageDone(t.id, st.key)) subDone++;
            }
          }
          final subTotal = subTopics.length * track.stages.length;
          final subPct = subTotal == 0 ? 0.0 : (subDone / subTotal) * 100;

          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: tk.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tk.border),
            ),
            child: Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                initiallyExpanded: true,
                tilePadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 2),
                title: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(sub.name, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: tk.text)),
                    ),
                    Text(
                      '${subPct.round()}%',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: tk.textSoft,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${subTopics.length} topics · $subDone/$subTotal stages',
                        style: TextStyle(fontSize: 11.5, color: tk.textMuted)),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: subPct / 100,
                        minHeight: 4.5,
                        backgroundColor: tk.barTrack,
                        color: tk.barFill,
                      ),
                    ),
                  ],
                ),
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                    decoration: BoxDecoration(
                      color: tk.bg,
                      border: Border(top: BorderSide(color: tk.border)),
                      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12)),
                    ),
                    child: Column(
                      children: sub.units.map((unit) {
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.fromLTRB(11, 8, 9, 4),
                          decoration: BoxDecoration(
                            color: tk.surface,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(color: tk.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(unit.name,
                                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: tk.textSoft)),
                              const SizedBox(height: 4),
                              ...unit.topics.map((topic) => Container(
                                    padding: const EdgeInsets.symmetric(vertical: 7),
                                    decoration: BoxDecoration(
                                      border: Border(top: BorderSide(color: tk.border)),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(topic.title,
                                                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: tk.text)),
                                              Text('${topic.estMinutes} min · Phase ${topic.phase}',
                                                  style: TextStyle(fontSize: 11, color: tk.textMuted)),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Wrap(
                                          spacing: 3,
                                          crossAxisAlignment: WrapCrossAlignment.center,
                                          children: [
                                            ...track.stages.map((st) {
                                              final done = store.isStageDone(topic.id, st.key);
                                              return InkWell(
                                                borderRadius: BorderRadius.circular(6),
                                                onTap: () => store.toggleStage(topic.id, st.key),
                                                child: Container(
                                                  width: 28,
                                                  height: 28,
                                                  alignment: Alignment.center,
                                                  decoration: BoxDecoration(
                                                    color: done ? tk.doneBg : tk.surface2,
                                                    borderRadius: BorderRadius.circular(6),
                                                    border: Border.all(color: done ? tk.doneBorder : tk.border),
                                                  ),
                                                  child: Text(
                                                    st.shortLabel,
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      fontWeight: FontWeight.w700,
                                                      color: done ? tk.doneText : tk.textMuted,
                                                    ),
                                                  ),
                                                ),
                                              );
                                            }),
                                            InkWell(
                                              borderRadius: BorderRadius.circular(6),
                                              onTap: () {
                                                final added = store.queueNextStage(topic);
                                                ScaffoldMessenger.of(context).showSnackBar(
                                                  SnackBar(content: Text('Queued: ${added.title}')),
                                                );
                                              },
                                              child: Container(
                                                width: 28,
                                                height: 28,
                                                alignment: Alignment.center,
                                                decoration: BoxDecoration(
                                                  color: tk.surface2,
                                                  borderRadius: BorderRadius.circular(6),
                                                  border: Border.all(color: tk.border),
                                                ),
                                                child: Icon(Icons.add, size: 15, color: tk.textSoft),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  )),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );

    if (isDesktop) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
        children: [
          trackStrip,
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 15, child: accordions),
              const SizedBox(width: 16),
              Expanded(flex: 10, child: analyticsCard),
            ],
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 100),
      children: [
        trackStrip,
        const SizedBox(height: 12),
        accordions,
      ],
    );
  }
}
