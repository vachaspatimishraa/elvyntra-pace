import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../state/pace_store.dart';
import '../theme/pace_theme.dart';
import '../widgets/pace_widgets.dart';
import 'track_editor_sheet.dart';

class SyllabusView extends StatelessWidget {
  const SyllabusView({super.key, required this.store});
  final PaceStore store;

  Future<void> _openNewTrackDialog(BuildContext context) => showNewTrackSheet(context, store);

  Future<void> _confirmDeleteTrack(BuildContext context, PaceTrack track) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Delete Track?'),
        content: Text(
          'Delete "${track.title}" and its stage progress? Linked tasks will remain unlinked.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: context.tk.danger),
            onPressed: () => Navigator.pop(dCtx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      final deleted = store.deleteTrack(track.id);
      if (deleted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Deleted "${track.title}".')),
        );
      }
    }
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
    final trackOrNull = store.activeTrackOrNull;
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
                  Icon(Icons.menu_book_outlined, size: 40, color: tk.limeText),
                  const SizedBox(height: 12),
                  Text('No syllabus tracks yet',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: tk.text)),
                  const SizedBox(height: 6),
                  Text(
                    'Create your first track manually, or import your syllabus from CSV or JSON — with custom stages.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: tk.textMuted, height: 1.45),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    onPressed: () => _openNewTrackDialog(context),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Create First Track'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    final track = trackOrNull;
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
          const SizedBox(width: 6),
          PopupMenuButton<String>(
            tooltip: 'Track options',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 168),
            onSelected: (value) {
              if (value == 'edit') {
                showEditTrackSheet(context, store, track);
              } else if (value == 'delete') {
                _confirmDeleteTrack(context, track);
              }
            },
            itemBuilder: (ctx) => [
              PopupMenuItem<String>(
                value: 'edit',
                child: Row(
                  children: [
                    Icon(Icons.edit_outlined, size: 17, color: tk.textSoft),
                    const SizedBox(width: 10),
                    Text('Edit track', style: TextStyle(color: tk.text, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                value: 'delete',
                child: Row(
                  children: [
                    Icon(Icons.delete_outline, size: 17, color: tk.danger),
                    const SizedBox(width: 10),
                    Text('Delete track', style: TextStyle(color: tk.danger, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ],
            child: Container(
              width: 30,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: tk.surface2,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: tk.border),
              ),
              child: Icon(Icons.more_vert, size: 17, color: tk.textSoft),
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
              Expanded(
                child: Text(
                  'Progress & Pace',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              const SizedBox(width: 8),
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

          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: tk.surface,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: tk.border),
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
                    const SizedBox(width: 4),
                    InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => showSubjectDialog(context, store, track.id, existing: sub),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(Icons.edit_outlined, size: 15, color: tk.textMuted),
                      ),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => showUnitDialog(context, store, track.id, sub.id),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(Icons.playlist_add, size: 16, color: tk.limeText),
                      ),
                    ),
                  ],
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        '${subTopics.length} topics',
                        '$subDone/$subTotal stages',
                        if (sub.examDate != null && sub.examDate!.isNotEmpty) 'Exam ${sub.examDate}',
                      ].join(' · '),
                      style: TextStyle(fontSize: 11.5, color: tk.textMuted),
                    ),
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
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(unit.name,
                                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: tk.textSoft)),
                                  ),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(5),
                                    onTap: () => showUnitDialog(context, store, track.id, sub.id, existing: unit),
                                    child: Padding(
                                      padding: const EdgeInsets.all(3),
                                      child: Icon(Icons.edit_outlined, size: 14, color: tk.textMuted),
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(5),
                                    onTap: () => showTopicDialog(context, store, track.id, sub.id, unit.id),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                      child: Text('+ Topic',
                                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: tk.limeText)),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              ...unit.topics.map((topic) => Container(
                                    padding: const EdgeInsets.symmetric(vertical: 7),
                                    decoration: BoxDecoration(
                                      border: Border(top: BorderSide(color: tk.border)),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: InkWell(
                                            borderRadius: BorderRadius.circular(6),
                                            onTap: () => showTopicDialog(context, store, track.id, sub.id, unit.id, existing: topic),
                                            child: Padding(
                                              padding: const EdgeInsets.symmetric(vertical: 2),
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
            ),
          );
        }),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => showSubjectDialog(context, store, track.id),
                icon: const Icon(Icons.add, size: 17),
                label: const Text('Add Subject', maxLines: 1, softWrap: false),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => showEditTrackSheet(context, store, track),
                icon: const Icon(Icons.upload_file_outlined, size: 17),
                label: const Text('Import CSV / JSON', maxLines: 1, softWrap: false),
              ),
            ),
          ],
        ),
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
