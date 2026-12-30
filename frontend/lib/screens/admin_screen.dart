import 'package:material_ui/material_ui.dart';
import '../state/pace_store.dart';
import '../theme/pace_theme.dart';

/// RBAC Admin / Ops Portal connected live to `/v1/admin/*`.
/// Accessible only to EDITOR, ADMIN, or SUPER_ADMIN roles.
class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key, required this.store});
  final PaceStore store;

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _overview = {};
  List<dynamic> _bugs = [];
  List<dynamic> _templates = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final ov = await widget.store.api.get('/v1/admin/overview');
      final bg = await widget.store.api.get('/v1/admin/bugs');
      final tp = await widget.store.api.get('/v1/admin/templates');
      setState(() {
        _overview = ov;
        _bugs = (bg['items'] as List<dynamic>? ?? []);
        _templates = (tp['items'] as List<dynamic>? ?? []);
      });
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _updateBugStatus(String id, String status) async {
    try {
      await widget.store.api.patch('/v1/admin/bugs/$id', {'status': status});
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _openBroadcastDialog() async {
    final titleCtrl = TextEditingController(text: 'New Update for {{name}}');
    final bodyCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Send Broadcast Announcement'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title (supports {{name}})')),
            const SizedBox(height: 10),
            TextField(controller: bodyCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'Message body')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Broadcast')),
        ],
      ),
    );
    if (ok == true && bodyCtrl.text.trim().length >= 5) {
      try {
        await widget.store.api.post('/v1/admin/announcements', {
          'title': titleCtrl.text.trim(),
          'body': bodyCtrl.text.trim(),
        });
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Announcement published.')));
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
    titleCtrl.dispose();
    bodyCtrl.dispose();
  }

  Future<void> _openTemplateDialog() async {
    final titleCtrl = TextEditingController();
    final catCtrl = TextEditingController(text: 'Exams');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Publish Template Pack'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Pack Title')),
            const SizedBox(height: 10),
            TextField(controller: catCtrl, decoration: const InputDecoration(labelText: 'Category')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Publish')),
        ],
      ),
    );
    if (ok == true && titleCtrl.text.trim().length >= 3) {
      final slug = titleCtrl.text.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
      try {
        await widget.store.api.post('/v1/admin/templates', {
          'slug': slug,
          'title': titleCtrl.text.trim(),
          'category': catCtrl.text.trim().isEmpty ? 'General' : catCtrl.text.trim(),
          'status': 'PUBLISHED',
          'topicCount': 12,
        });
        await _load();
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
    titleCtrl.dispose();
    catCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final limeInk = isDark ? PaceColors.lime : PaceColors.limeInkLight;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin & Ops Portal'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconButton(
              tooltip: 'Refresh',
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        ElevatedButton(onPressed: _load, child: const Text('Retry')),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    LayoutBuilder(
                      builder: (ctx, constraints) {
                        final cols = constraints.maxWidth >= 720 ? 4 : 2;
                        const gap = 12.0;
                        final itemW = (constraints.maxWidth - (gap * (cols - 1))) / cols;
                        return Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: [
                            _KpiCard(
                              width: itemW,
                              label: 'Users',
                              value: '${_overview['usersCount'] ?? 0}',
                              color: limeInk,
                            ),
                            _KpiCard(
                              width: itemW,
                              label: 'Tracks',
                              value: '${_overview['tracksCount'] ?? 0}',
                              color: isDark ? PaceColors.syllabusDark : PaceColors.syllabusLight,
                            ),
                            _KpiCard(
                              width: itemW,
                              label: 'Templates',
                              value: '${_overview['templatesCount'] ?? 0}',
                              color: isDark ? PaceColors.todoDark : PaceColors.todoLight,
                            ),
                            _KpiCard(
                              width: itemW,
                              label: 'Open Bugs',
                              value: '${_overview['openBugsCount'] ?? 0}',
                              color: isDark ? PaceColors.systemsDark : PaceColors.systemsLight,
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton.icon(
                          onPressed: _openTemplateDialog,
                          icon: const Icon(Icons.add_box_outlined, size: 18),
                          label: const Text('New Template', maxLines: 1, softWrap: false),
                        ),
                        OutlinedButton.icon(
                          onPressed: _openBroadcastDialog,
                          icon: const Icon(Icons.campaign_outlined, size: 18),
                          label: const Text('Broadcast', maxLines: 1, softWrap: false),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Text('Template Packs (${_templates.length})', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    ..._templates.map((t) {
                      final m = t as Map<String, dynamic>;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Card(
                          child: ListTile(
                            title: Text((m['title'] ?? '') as String),
                            subtitle: Text('${m['category']} · ${m['topicCount']} topics · ${m['status']}'),
                          ),
                        ),
                      );
                    }),
                    const SizedBox(height: 16),
                    Text('Bug Reports & Feedback (${_bugs.length})', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    if (_bugs.isEmpty)
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(20),
                          child: Text('Inbox zero — no open bug reports.'),
                        ),
                      )
                    else
                      ..._bugs.map((b) {
                        final m = b as Map<String, dynamic>;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Card(
                            child: ListTile(
                              title: Text((m['summary'] ?? '') as String),
                              subtitle: Text('${m['type']} · ${m['details']}'),
                              trailing: DropdownButton<String>(
                                value: (m['status'] ?? 'OPEN') as String,
                                underline: const SizedBox.shrink(),
                                items: const [
                                  DropdownMenuItem(value: 'OPEN', child: Text('OPEN')),
                                  DropdownMenuItem(value: 'IN_PROGRESS', child: Text('IN PROGRESS')),
                                  DropdownMenuItem(value: 'RESOLVED', child: Text('RESOLVED')),
                                ],
                                onChanged: (v) {
                                  if (v != null) _updateBugStatus(m['id'] as String, v);
                                },
                              ),
                            ),
                          ),
                        );
                      }),
                  ],
                ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.width,
    required this.label,
    required this.value,
    required this.color,
  });
  final double width;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 4),
              Text(
                value,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: color,
                  fontFeatures: const [FontFeature.tabularFigures(), FontFeature.slashedZero()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
