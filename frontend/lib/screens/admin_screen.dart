import 'package:material_ui/material_ui.dart';
import '../state/pace_store.dart';
import '../theme/pace_theme.dart';

/// Full RBAC Admin & Ops Portal connected live to `/v1/admin/*`.
/// Accessible only to EDITOR, ADMIN, or SUPER_ADMIN roles.
class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key, required this.store});
  final PaceStore store;

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  final _userSearchCtrl = TextEditingController();
  bool _loading = true;
  String? _error;
  String _bugFilter = 'ALL';

  Map<String, dynamic> _overview = {};
  List<dynamic> _users = [];
  int _usersTotal = 0;
  List<dynamic> _releases = [];
  List<dynamic> _bugs = [];
  List<dynamic> _announcements = [];
  List<dynamic> _templates = [];
  List<dynamic> _audit = [];

  bool get _isSuperAdmin => widget.store.currentUser?.role == 'SUPER_ADMIN';
  bool get _canReadOps {
    final role = widget.store.currentUser?.role;
    return role == 'ADMIN' || role == 'SUPER_ADMIN';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _userSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tp = await widget.store.api.get('/v1/admin/templates');
      if (!_canReadOps) {
        if (!mounted) return;
        setState(() {
          _templates = (tp['items'] as List<dynamic>? ?? []);
        });
        return;
      }
      final q = Uri.encodeQueryComponent(_userSearchCtrl.text.trim());
      final results = await Future.wait([
        widget.store.api.get('/v1/admin/overview'),
        widget.store.api.get('/v1/admin/users?limit=50${q.isEmpty ? '' : '&q=$q'}'),
        widget.store.api.get('/v1/admin/releases'),
        widget.store.api.get('/v1/admin/bugs?limit=50'),
        widget.store.api.get('/v1/admin/announcements'),
        widget.store.api.get('/v1/admin/audit?limit=50'),
      ]);
      if (!mounted) return;
      setState(() {
        _overview = results[0];
        _users = (results[1]['items'] as List<dynamic>? ?? []);
        _usersTotal = (results[1]['total'] as num?)?.toInt() ?? _users.length;
        _releases = (results[2]['items'] as List<dynamic>? ?? []);
        _bugs = (results[3]['items'] as List<dynamic>? ?? []);
        _announcements = (results[4]['items'] as List<dynamic>? ?? []);
        _templates = (tp['items'] as List<dynamic>? ?? []);
        _audit = (results[5]['items'] as List<dynamic>? ?? []);
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _updateUserRole(String id, String role) async {
    try {
      await widget.store.api.patch('/v1/admin/users/$id/role', {'role': role});
      _snack('Updated role to $role.');
      await _load();
    } catch (e) {
      _snack(e.toString());
    }
  }

  Future<void> _deleteUser(Map<String, dynamic> user) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete User Account?'),
        content: Text('Permanently delete ${user['email']} and all their tracks and tasks?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: context.tk.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.store.api.delete('/v1/admin/users/${user['id']}');
      _snack('Deleted ${user['email']}.');
      await _load();
    } catch (e) {
      _snack(e.toString());
    }
  }

  Future<void> _updateBugStatus(String id, String status) async {
    try {
      await widget.store.api.patch('/v1/admin/bugs/$id', {'status': status});
      await _load();
    } catch (e) {
      _snack(e.toString());
    }
  }

  Future<void> _openReleaseDialog() async {
    final latestCtrl = TextEditingController(text: '1.0.2');
    final minCtrl = TextEditingController(text: '1.0.0');
    final urlCtrl = TextEditingController(
      text: 'https://github.com/vachaspatimishraa/elvyntra-pace/releases/latest/download/app-release.apk',
    );
    final notesCtrl = TextEditingController();
    String mode = 'OPTIONAL';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Publish Android Release'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: latestCtrl, decoration: const InputDecoration(labelText: 'Latest version (e.g. 1.0.2)')),
                const SizedBox(height: 8),
                TextField(controller: minCtrl, decoration: const InputDecoration(labelText: 'Minimum version')),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'OPTIONAL', label: Text('Optional')),
                    ButtonSegment(value: 'FORCE', label: Text('Force')),
                  ],
                  selected: {mode},
                  onSelectionChanged: (s) => setModalState(() => mode = s.first),
                ),
                const SizedBox(height: 8),
                TextField(controller: urlCtrl, decoration: const InputDecoration(labelText: 'Direct APK URL (https://...)')),
                const SizedBox(height: 8),
                TextField(controller: notesCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'Release notes')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Publish')),
          ],
        ),
      ),
    );
    if (ok == true && latestCtrl.text.trim().length >= 3 && notesCtrl.text.trim().length >= 3) {
      try {
        await widget.store.api.post('/v1/admin/releases', {
          'platform': 'android',
          'latestVer': latestCtrl.text.trim(),
          'minVer': minCtrl.text.trim().isEmpty ? '1.0.0' : minCtrl.text.trim(),
          'updateMode': mode,
          'releaseNotes': notesCtrl.text.trim(),
          if (urlCtrl.text.trim().startsWith('https://')) 'apkDirectUrl': urlCtrl.text.trim(),
        });
        _snack('Release v${latestCtrl.text.trim()} published! Live immediately.');
        await _load();
      } catch (e) {
        _snack(e.toString());
      }
    }
    latestCtrl.dispose();
    minCtrl.dispose();
    urlCtrl.dispose();
    notesCtrl.dispose();
  }

  Future<void> _openBroadcastDialog() async {
    final titleCtrl = TextEditingController(text: 'Update for {{name}}');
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
        _snack('Announcement published.');
        await _load();
      } catch (e) {
        _snack(e.toString());
      }
    }
    titleCtrl.dispose();
    bodyCtrl.dispose();
  }

  Future<void> _deactivateAnnouncement(String id) async {
    try {
      await widget.store.api.delete('/v1/admin/announcements/$id');
      _snack('Announcement deactivated.');
      await _load();
    } catch (e) {
      _snack(e.toString());
    }
  }

  Future<void> _openTemplateDialog() async {
    final titleCtrl = TextEditingController();
    final catCtrl = TextEditingController(text: 'Exams');
    final countCtrl = TextEditingController(text: '12');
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
            const SizedBox(height: 10),
            TextField(controller: countCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Topic count')),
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
          'topicCount': int.tryParse(countCtrl.text.trim()) ?? 10,
        });
        await _load();
      } catch (e) {
        _snack(e.toString());
      }
    }
    titleCtrl.dispose();
    catCtrl.dispose();
    countCtrl.dispose();
  }

  Future<void> _toggleTemplateStatus(Map<String, dynamic> tpl) async {
    final next = tpl['status'] == 'PUBLISHED' ? 'DRAFT' : 'PUBLISHED';
    try {
      await widget.store.api.patch('/v1/admin/templates/${tpl['id']}', {'status': next});
      await _load();
    } catch (e) {
      _snack(e.toString());
    }
  }

  Future<void> _deleteTemplate(String id) async {
    try {
      await widget.store.api.delete('/v1/admin/templates/$id');
      await _load();
    } catch (e) {
      _snack(e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _canReadOps
        ? const [
            Tab(text: 'Overview'),
            Tab(text: 'Users'),
            Tab(text: 'Releases'),
            Tab(text: 'Bugs'),
            Tab(text: 'Content'),
            Tab(text: 'Audit'),
          ]
        : const [Tab(text: 'Templates')];

    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Admin & Ops Portal'),
          actions: [
            IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh_rounded)),
          ],
          bottom: TabBar(isScrollable: true, tabs: tabs),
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
                : TabBarView(
                    children: _canReadOps
                        ? [
                            _buildOverview(context),
                            _buildUsers(context),
                            _buildReleases(context),
                            _buildBugs(context),
                            _buildContent(context),
                            _buildAudit(context),
                          ]
                        : [_buildTemplatesOnly(context)],
                  ),
      ),
    );
  }

  Widget _buildOverview(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final limeInk = isDark ? PaceColors.lime : PaceColors.limeInkLight;
    return ListView(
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
                _KpiCard(width: itemW, label: 'Users', value: '${_overview['usersCount'] ?? 0}', color: limeInk),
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
            if (_isSuperAdmin)
              ElevatedButton.icon(
                onPressed: _openReleaseDialog,
                icon: const Icon(Icons.system_update_rounded, size: 18),
                label: const Text('Publish Release'),
              ),
            if (_isSuperAdmin)
              OutlinedButton.icon(
                onPressed: _openBroadcastDialog,
                icon: const Icon(Icons.campaign_outlined, size: 18),
                label: const Text('Broadcast'),
              ),
            OutlinedButton.icon(
              onPressed: _openTemplateDialog,
              icon: const Icon(Icons.add_box_outlined, size: 18),
              label: const Text('New Template'),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text('Recent Admin Activity', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (_audit.isEmpty)
          const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('No admin actions logged yet.')))
        else
          ..._audit.take(8).map((a) {
            final m = a as Map<String, dynamic>;
            return Card(
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.history_rounded, size: 18),
                title: Text('${m['action']} · ${m['targetType']}'),
                subtitle: Text('${m['targetId']} · ${m['createdAt']}'),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildUsers(BuildContext context) {
    final tk = context.tk;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _userSearchCtrl,
                decoration: const InputDecoration(
                  hintText: 'Search users by name or email',
                  prefixIcon: Icon(Icons.search),
                ),
                onSubmitted: (_) => _load(),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(onPressed: _load, child: const Text('Search')),
          ],
        ),
        const SizedBox(height: 10),
        Text('Total users: $_usersTotal', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 8),
        ..._users.map((u) {
          final m = u as Map<String, dynamic>;
          final isSelf = m['email'] == widget.store.currentUser?.email;
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text('${m['name'] ?? 'User'}${isSelf ? ' (You)' : ''}'),
              subtitle: Text('${m['email']} · Verified: ${m['emailVerified'] == true ? 'Yes' : 'No'}'),
              trailing: _isSuperAdmin
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DropdownButton<String>(
                          value: (m['role'] ?? 'USER') as String,
                          underline: const SizedBox.shrink(),
                          items: const [
                            DropdownMenuItem(value: 'USER', child: Text('USER')),
                            DropdownMenuItem(value: 'EDITOR', child: Text('EDITOR')),
                            DropdownMenuItem(value: 'ADMIN', child: Text('ADMIN')),
                            DropdownMenuItem(value: 'SUPER_ADMIN', child: Text('SUPER ADMIN')),
                          ],
                          onChanged: (v) {
                            if (v != null && v != m['role']) _updateUserRole(m['id'] as String, v);
                          },
                        ),
                        if (!isSelf)
                          IconButton(
                            tooltip: 'Delete user',
                            icon: Icon(Icons.delete_outline, color: tk.danger),
                            onPressed: () => _deleteUser(m),
                          ),
                      ],
                    )
                  : Chip(label: Text('${m['role'] ?? 'USER'}')),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildReleases(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_isSuperAdmin)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ElevatedButton.icon(
              onPressed: _openReleaseDialog,
              icon: const Icon(Icons.system_update_rounded, size: 18),
              label: const Text('Publish New Android Release'),
            ),
          ),
        if (_releases.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('No DB releases published yet — /v1/app/version currently uses Render env vars.'),
            ),
          )
        else
          ..._releases.map((r) {
            final m = r as Map<String, dynamic>;
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text('v${m['latestVer']} (${m['platform']}) · ${m['updateMode']}'),
                subtitle: Text('${m['releaseNotes']}\nMin: v${m['minVer']} · ${m['createdAt']}'),
                isThreeLine: true,
              ),
            );
          }),
      ],
    );
  }

  Widget _buildBugs(BuildContext context) {
    final filtered = _bugFilter == 'ALL'
        ? _bugs
        : _bugs.where((b) => (b as Map<String, dynamic>)['status'] == _bugFilter).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 8,
          children: ['ALL', 'OPEN', 'IN_PROGRESS', 'RESOLVED']
              .map(
                (s) => ChoiceChip(
                  label: Text(s.replaceAll('_', ' ')),
                  selected: _bugFilter == s,
                  onSelected: (_) => setState(() => _bugFilter = s),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          const Card(child: Padding(padding: EdgeInsets.all(20), child: Text('No bug reports match this filter.')))
        else
          ...filtered.map((b) {
            final m = b as Map<String, dynamic>;
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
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
            );
          }),
      ],
    );
  }

  Widget _buildContent(BuildContext context) {
    final tk = context.tk;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Announcements (${_announcements.length})', style: Theme.of(context).textTheme.titleMedium),
            if (_isSuperAdmin)
              OutlinedButton.icon(
                onPressed: _openBroadcastDialog,
                icon: const Icon(Icons.campaign_outlined, size: 17),
                label: const Text('New'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (_announcements.isEmpty)
          const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('No announcements yet.')))
        else
          ..._announcements.map((a) {
            final m = a as Map<String, dynamic>;
            final active = m['active'] == true;
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text('${m['title'] ?? ''}'),
                subtitle: Text('${m['body'] ?? ''}\n${active ? 'ACTIVE' : 'INACTIVE'} · ${m['createdAt']}'),
                isThreeLine: true,
                trailing: active && _isSuperAdmin
                    ? TextButton(
                        onPressed: () => _deactivateAnnouncement(m['id'] as String),
                        child: Text('Disable', style: TextStyle(color: tk.danger)),
                      )
                    : null,
              ),
            );
          }),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Template Packs (${_templates.length})', style: Theme.of(context).textTheme.titleMedium),
            OutlinedButton.icon(
              onPressed: _openTemplateDialog,
              icon: const Icon(Icons.add, size: 17),
              label: const Text('New'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ..._templates.map((t) {
          final m = t as Map<String, dynamic>;
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text((m['title'] ?? '') as String),
              subtitle: Text('${m['category']} · ${m['topicCount']} topics · ${m['status']}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: () => _toggleTemplateStatus(m),
                    child: Text(m['status'] == 'PUBLISHED' ? 'Unpublish' : 'Publish'),
                  ),
                  IconButton(
                    icon: Icon(Icons.delete_outline, color: tk.danger),
                    onPressed: () => _deleteTemplate(m['id'] as String),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildTemplatesOnly(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ElevatedButton.icon(
          onPressed: _openTemplateDialog,
          icon: const Icon(Icons.add_box_outlined, size: 18),
          label: const Text('New Template'),
        ),
        const SizedBox(height: 12),
        ..._templates.map((t) {
          final m = t as Map<String, dynamic>;
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text((m['title'] ?? '') as String),
              subtitle: Text('${m['category']} · ${m['topicCount']} topics · ${m['status']}'),
              trailing: TextButton(
                onPressed: () => _toggleTemplateStatus(m),
                child: Text(m['status'] == 'PUBLISHED' ? 'Unpublish' : 'Publish'),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildAudit(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_audit.isEmpty)
          const Card(child: Padding(padding: EdgeInsets.all(20), child: Text('No audit events recorded yet.')))
        else
          ..._audit.map((a) {
            final m = a as Map<String, dynamic>;
            return Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.verified_user_outlined, size: 18),
                title: Text('${m['action']}'),
                subtitle: Text('Target: ${m['targetType']} (${m['targetId']})\nActor: ${m['actorId']} · ${m['createdAt']}'),
                isThreeLine: true,
              ),
            );
          }),
      ],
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
