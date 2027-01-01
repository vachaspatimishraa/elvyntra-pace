import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../state/pace_store.dart';
import '../theme/pace_theme.dart';

/// Compact Elvyntra Pace summary card matching prototype `.summary-card` 1:1.
class PaceSummaryCard extends StatelessWidget {
  const PaceSummaryCard({
    super.key,
    required this.tabIndex,
    required this.label,
    required this.heading,
    required this.percent,
    required this.stats,
  });

  final int tabIndex;
  final String label;
  final String heading;
  final double percent;
  final List<({String label, String value})> stats;

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    final accent = PaceColors.tabAccent(tabIndex, Theme.of(context).brightness);
    final pctClamped = percent.clamp(0, 100);

    return Container(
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
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 6.5,
                          height: 6.5,
                          decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          label,
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: tk.textMuted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      heading,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.015,
                        color: tk.text,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                '${pctClamped.round()}%',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: tk.limeText,
                  fontFeatures: const [FontFeature.tabularFigures(), FontFeature.slashedZero()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: pctClamped / 100,
              minHeight: 6,
              backgroundColor: tk.barTrack,
              color: tk.barFill,
            ),
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              for (var i = 0; i < stats.length; i++) ...[
                if (i > 0) const SizedBox(width: 7),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: tk.surface2,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          stats[i].label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: tk.textMuted, fontWeight: FontWeight.w500),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          stats[i].value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: tk.text,
                            fontFeatures: const [FontFeature.tabularFigures(), FontFeature.slashedZero()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Crisp SVG-style circular ring gauge matching prototype `.ring-box`.
class PaceRingBox extends StatelessWidget {
  const PaceRingBox({
    super.key,
    required this.label,
    required this.percent,
    this.color,
  });

  final String label;
  final double percent;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    final pct = percent.clamp(0, 100);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      decoration: BoxDecoration(color: tk.surface2, borderRadius: BorderRadius.circular(10)),
      child: Column(
        children: [
          SizedBox(
            width: 56,
            height: 56,
            child: CustomPaint(
              painter: _RingPainter(
                value: pct / 100,
                trackColor: tk.barTrack,
                fillColor: color ?? tk.barFill,
              ),
              child: Center(
                child: Text(
                  '${pct.round()}%',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: tk.text,
                    fontFeatures: const [FontFeature.tabularFigures(), FontFeature.slashedZero()],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: tk.textMuted),
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.value, required this.trackColor, required this.fillColor});
  final double value;
  final Color trackColor;
  final Color fillColor;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 5.5;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - stroke) / 2;
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;

    canvas.drawCircle(center, radius, trackPaint);
    if (value > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * value,
        false,
        fillPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.value != value || old.trackColor != trackColor || old.fillColor != fillColor;
}

/// Prototype-style rounded icon badge for Settings rows (`.s-ico`).
class SettingsIconBox extends StatelessWidget {
  const SettingsIconBox({
    super.key,
    required this.icon,
    this.lime = false,
    this.danger = false,
  });

  final IconData icon;
  final bool lime;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    final bg = danger ? tk.dangerBg : (lime ? tk.limeTint : tk.surface2);
    final fg = danger ? tk.danger : (lime ? tk.limeText : tk.textSoft);
    return Container(
      width: 31,
      height: 31,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Icon(icon, size: 16, color: fg),
    );
  }
}

/// Global search modal searching across To-Do, Syllabus, and Systems simultaneously.
Future<void> showGlobalSearchModal(BuildContext context, PaceStore store) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _GlobalSearchDialog(store: store),
  );
}

class _GlobalSearchDialog extends StatefulWidget {
  const _GlobalSearchDialog({required this.store});
  final PaceStore store;

  @override
  State<_GlobalSearchDialog> createState() => _GlobalSearchDialogState();
}

class _GlobalSearchDialogState extends State<_GlobalSearchDialog> {
  final _ctrl = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    final q = _q.trim().toLowerCase();

    final todoHits = widget.store.todos
        .where((t) => q.isEmpty || t.title.toLowerCase().contains(q))
        .take(5)
        .toList();

    final activeTr = widget.store.activeTrackOrNull;
    final topicHits = activeTr == null
        ? const <({String s, String u, PaceTopic t})>[]
        : activeTr.subjects
            .expand((s) => s.units.expand((u) => u.topics.map((t) => (s: s.name, u: u.name, t: t))))
            .where((e) =>
                q.isEmpty ||
                e.t.title.toLowerCase().contains(q) ||
                e.u.toLowerCase().contains(q) ||
                e.s.toLowerCase().contains(q))
            .take(6)
            .toList();

    final sysHits = widget.store.systemRules
        .where((r) =>
            q.isEmpty ||
            r.name.toLowerCase().contains(q) ||
            r.tags.any((tg) => tg.contains(q)))
        .take(4)
        .toList();

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 490, maxHeight: 540),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      autofocus: true,
                      decoration: const InputDecoration(
                        hintText: 'Search tasks, topics, or systems...',
                        prefixIcon: Icon(Icons.search_rounded, size: 18),
                      ),
                      onChanged: (v) => setState(() => _q = v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    if (todoHits.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
                        child: Text('TO-DO', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: tk.textMuted)),
                      ),
                      ...todoHits.map((t) => ListTile(
                            dense: true,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            leading: const Icon(Icons.check_box_outlined, size: 17),
                            title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: t.dueDate != null ? Text(t.dueDate!) : null,
                            onTap: () {
                              widget.store.setTab(0);
                              Navigator.pop(context);
                            },
                          )),
                    ],
                    if (topicHits.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
                        child: Text('SYLLABUS (${widget.store.activeTrack.title})',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: tk.textMuted)),
                      ),
                      ...topicHits.map((e) => ListTile(
                            dense: true,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            leading: const Icon(Icons.menu_book_outlined, size: 17),
                            title: Text(e.t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text('${e.s} · ${e.u} · ${e.t.estMinutes} min'),
                            trailing: IconButton(
                              tooltip: 'Queue to To-Do',
                              icon: const Icon(Icons.add_circle_outline, size: 18),
                              onPressed: () {
                                widget.store.queueNextStage(e.t);
                                Navigator.pop(context);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Queued: ${e.t.title}')),
                                );
                              },
                            ),
                            onTap: () {
                              widget.store.setTab(1);
                              Navigator.pop(context);
                            },
                          )),
                    ],
                    if (sysHits.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
                        child: Text('SYSTEMS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: tk.textMuted)),
                      ),
                      ...sysHits.map((r) => ListTile(
                            dense: true,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            leading: const Icon(Icons.hub_outlined, size: 17),
                            title: Text(r.name),
                            subtitle: Text('Phase ${r.phase} · ${r.tags.join(', ')}'),
                            onTap: () {
                              widget.store.setTab(2);
                              Navigator.pop(context);
                            },
                          )),
                    ],
                    if (todoHits.isEmpty && topicHits.isEmpty && sysHits.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text('No matches for "$_q"', textAlign: TextAlign.center, style: TextStyle(color: tk.textMuted)),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
