import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../services/file_picker_bridge.dart';
import '../services/import_export.dart';
import '../state/pace_store.dart';
import '../theme/pace_theme.dart';

String _safeFileSlug(String raw) {
  final s = raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  return s.isEmpty ? 'pace-track' : s;
}

enum _TrackSourceMode { manual, csv, json }

String _detectPreset(List<StageDef> stages) {
  final keys = stages.map((s) => s.key).join('');
  if (keys == 'VRQ') return 'VRQ';
  if (keys == 'RNS') return 'RNS';
  if (keys == 'LPB') return 'LPB';
  if (keys == 'D') return 'DONE';
  return 'CUSTOM';
}

List<StageDef> _stagesForPreset(String preset, {List<_DraftStage>? customStages}) {
  if (preset == 'CUSTOM' && customStages != null) {
    final usedKeys = <String>{};
    final result = <StageDef>[];
    for (var i = 0; i < customStages.length; i++) {
      final label = customStages[i].labelCtrl.text.trim();
      if (label.isEmpty) continue;
      final rawShort = customStages[i].shortCtrl.text.trim();
      final shortLabel = rawShort.isNotEmpty
          ? rawShort.substring(0, rawShort.length > 3 ? 3 : rawShort.length).toUpperCase()
          : label.substring(0, 1).toUpperCase();
      var key = shortLabel.replaceAll(RegExp(r'[^A-Z0-9]'), '');
      if (key.isEmpty) key = 'S${i + 1}';
      var uniqueKey = key;
      var suffix = 2;
      while (usedKeys.contains(uniqueKey)) {
        uniqueKey = '$key$suffix';
        suffix++;
      }
      usedKeys.add(uniqueKey);
      result.add(StageDef(key: uniqueKey, label: label, shortLabel: shortLabel));
    }
    return result;
  }
  return switch (preset) {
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
}

class _DraftStage {
  _DraftStage({String label = '', String shortLabel = ''})
      : labelCtrl = TextEditingController(text: label),
        shortCtrl = TextEditingController(text: shortLabel);

  final TextEditingController labelCtrl;
  final TextEditingController shortCtrl;

  void dispose() {
    labelCtrl.dispose();
    shortCtrl.dispose();
  }
}

class _CustomStagesEditor extends StatelessWidget {
  const _CustomStagesEditor({
    required this.stages,
    required this.onChanged,
  });

  final List<_DraftStage> stages;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tk.surface2,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tk.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Custom stages (e.g. Watch / W, Mock / M)',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: tk.textSoft),
          ),
          const SizedBox(height: 8),
          ...stages.asMap().entries.map((entry) {
            final idx = entry.key;
            final st = entry.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: st.labelCtrl,
                      onChanged: (_) => onChanged(),
                      decoration: InputDecoration(
                        labelText: 'Stage ${idx + 1} label',
                        hintText: 'e.g. Revise',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 1,
                    child: TextField(
                      controller: st.shortCtrl,
                      maxLength: 3,
                      onChanged: (_) => onChanged(),
                      decoration: const InputDecoration(
                        labelText: 'Badge',
                        hintText: 'R',
                        counterText: '',
                        isDense: true,
                      ),
                    ),
                  ),
                  if (stages.length > 1)
                    IconButton(
                      tooltip: 'Remove stage',
                      onPressed: () {
                        final removed = stages.removeAt(idx);
                        removed.dispose();
                        onChanged();
                      },
                      icon: Icon(Icons.remove_circle_outline, size: 19, color: tk.danger),
                    ),
                ],
              ),
            );
          }),
          if (stages.length < 6)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () {
                  stages.add(_DraftStage());
                  onChanged();
                },
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add custom stage'),
              ),
            ),
        ],
      ),
    );
  }
}

class _DraftTopic {
  _DraftTopic({String title = '', String minutes = '30', String phase = '1', String tags = ''})
      : titleCtrl = TextEditingController(text: title),
        minutesCtrl = TextEditingController(text: minutes),
        phaseCtrl = TextEditingController(text: phase),
        tagsCtrl = TextEditingController(text: tags);

  final TextEditingController titleCtrl;
  final TextEditingController minutesCtrl;
  final TextEditingController phaseCtrl;
  final TextEditingController tagsCtrl;

  void dispose() {
    titleCtrl.dispose();
    minutesCtrl.dispose();
    phaseCtrl.dispose();
    tagsCtrl.dispose();
  }
}

class _DraftUnit {
  _DraftUnit({String name = 'Unit 1', List<_DraftTopic>? topics})
      : nameCtrl = TextEditingController(text: name),
        topics = topics ?? [_DraftTopic(title: 'Core Fundamentals')];

  final TextEditingController nameCtrl;
  final List<_DraftTopic> topics;

  void dispose() {
    nameCtrl.dispose();
    for (final t in topics) {
      t.dispose();
    }
  }
}

class _DraftSubject {
  _DraftSubject({String name = 'Subject 1', String examDate = '', List<_DraftUnit>? units})
      : nameCtrl = TextEditingController(text: name),
        examDateCtrl = TextEditingController(text: examDate),
        units = units ?? [_DraftUnit()];

  final TextEditingController nameCtrl;
  final TextEditingController examDateCtrl;
  final List<_DraftUnit> units;

  void dispose() {
    nameCtrl.dispose();
    examDateCtrl.dispose();
    for (final u in units) {
      u.dispose();
    }
  }
}

Future<void> showNewTrackSheet(BuildContext context, PaceStore store) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _NewTrackSheet(store: store),
  );
}

class _NewTrackSheet extends StatefulWidget {
  const _NewTrackSheet({required this.store});
  final PaceStore store;

  @override
  State<_NewTrackSheet> createState() => _NewTrackSheetState();
}

class _NewTrackSheetState extends State<_NewTrackSheet> {
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _importCtrl = TextEditingController();
  PickedTextFile? _uploadedFile;
  String _preset = 'VRQ';
  _TrackSourceMode _mode = _TrackSourceMode.manual;
  final List<_DraftSubject> _draftSubjects = [_DraftSubject()];
  final List<_DraftStage> _customStages = [
    _DraftStage(label: 'Learn', shortLabel: 'L'),
    _DraftStage(label: 'Practice', shortLabel: 'P'),
  ];
  ImportPreview? _preview;
  String? _error;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _importCtrl.dispose();
    for (final s in _draftSubjects) {
      s.dispose();
    }
    for (final st in _customStages) {
      st.dispose();
    }
    super.dispose();
  }

  void _clearPreview() {
    if (_preview != null || _error != null) {
      setState(() {
        _preview = null;
        _error = null;
      });
    }
  }

  Future<void> _pickFile() async {
    try {
      final accept = _mode == _TrackSourceMode.csv ? '.csv,.txt' : '.json,.txt';
      final picked = await pickTextFile(accept: accept);
      if (picked == null) return;
      setState(() {
        _uploadedFile = picked;
        _importCtrl.clear();
        _error = null;
      });
      _runImportPreview();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not open file manager: $e');
    }
  }

  bool _runImportPreview() {
    final stages = _stagesForPreset(_preset, customStages: _customStages);
    if (stages.isEmpty) {
      setState(() {
        _preview = null;
        _error = 'Add at least one custom stage with a label.';
      });
      return false;
    }
    final content = _uploadedFile?.content ?? _importCtrl.text;
    final ext = _uploadedFile?.name ?? (_mode == _TrackSourceMode.csv ? 'syllabus.csv' : 'syllabus.json');
    try {
      final preview = PaceImportExport.parseImport(
        filename: ext,
        content: content,
        customTrackTitle: _titleCtrl.text.trim(),
        customTrackDescription: _descCtrl.text.trim(),
        customStages: stages,
      );
      if (preview.tracks.isEmpty) {
        setState(() {
          _preview = null;
          _error = _mode == _TrackSourceMode.csv
              ? 'This CSV contains tasks, not syllabus rows. Use headers: subject,unit,topic,minutes,tags,examDate.'
              : 'This JSON does not contain a syllabus track. Paste a Flat Syllabus array, Nested University JSON, or Pace Backup JSON.';
        });
        return false;
      }
      setState(() {
        _preview = preview;
        _error = null;
      });
      return true;
    } catch (e) {
      setState(() {
        _preview = null;
        _error = e.toString();
      });
      return false;
    }
  }

  void _createTrack() {
    final resolvedStages = _stagesForPreset(_preset, customStages: _customStages);
    if (resolvedStages.isEmpty) {
      setState(() => _error = 'Add at least one custom stage with a label.');
      return;
    }
    if (_mode == _TrackSourceMode.manual) {
      final title = _titleCtrl.text.trim();
      if (title.isEmpty) {
        setState(() => _error = 'Please enter a track name.');
        return;
      }
      final ts = DateTime.now().microsecondsSinceEpoch;
      final trackId = 'trk-$ts';
      final subjects = <PaceSubject>[];
      var topicCount = 0;

      for (var si = 0; si < _draftSubjects.length; si++) {
        final ds = _draftSubjects[si];
        final subName = ds.nameCtrl.text.trim();
        if (subName.isEmpty) continue;
        final examDate = ds.examDateCtrl.text.trim();
        final units = <PaceUnit>[];
        for (var ui = 0; ui < ds.units.length; ui++) {
          final du = ds.units[ui];
          final unitName = du.nameCtrl.text.trim().isEmpty ? 'Unit ${ui + 1}' : du.nameCtrl.text.trim();
          final topics = <PaceTopic>[];
          for (var ti = 0; ti < du.topics.length; ti++) {
            final dt = du.topics[ti];
            final topicTitle = dt.titleCtrl.text.trim();
            if (topicTitle.isEmpty) continue;
            final mins = (int.tryParse(dt.minutesCtrl.text.trim()) ?? 30).clamp(5, 600);
            final phase = (int.tryParse(dt.phaseCtrl.text.trim()) ?? 1).clamp(1, 20);
            final tags = dt.tagsCtrl.text
                .split(',')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
            topics.add(
              PaceTopic(
                id: 'top-$ts-s$si-u$ui-t$ti',
                title: topicTitle,
                estMinutes: mins,
                phase: phase,
                tags: tags,
              ),
            );
            topicCount++;
          }
          if (topics.isNotEmpty || du.nameCtrl.text.trim().isNotEmpty) {
            units.add(PaceUnit(id: 'unit-$ts-s$si-u$ui', name: unitName, topics: topics));
          }
        }
        subjects.add(
          PaceSubject(
            id: 'sub-$ts-s$si',
            name: subName,
            examDate: examDate.isNotEmpty ? examDate : null,
            units: units,
          ),
        );
      }

      if (subjects.isEmpty) {
        setState(() => _error = 'Add at least one subject with a name.');
        return;
      }

      widget.store.addTrack(
        PaceTrack(
          id: trackId,
          title: title,
          description: _descCtrl.text.trim().isEmpty
              ? '${subjects.length} subject(s) · $topicCount topic(s)'
              : _descCtrl.text.trim(),
          stages: resolvedStages,
          subjects: subjects,
        ),
      );
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Created track "$title" ($topicCount topics).')),
      );
      return;
    }

    // CSV or JSON mode
    final ok = _runImportPreview();
    if (!ok || _preview == null) return;
    final p = _preview!;
    final tr = p.tracks.first;
    final finalTrack = PaceTrack(
      id: tr.id,
      title: _titleCtrl.text.trim().isNotEmpty ? _titleCtrl.text.trim() : tr.title,
      description: _descCtrl.text.trim().isNotEmpty ? _descCtrl.text.trim() : tr.description,
      stages: resolvedStages,
      subjects: tr.subjects,
      weightByTime: tr.weightByTime,
    );
    widget.store.addTrack(
      finalTrack,
      autoRules: p.systemRules,
      autoTodos: p.todos,
    );
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Created "${finalTrack.title}" with ${p.totalImportedTopics} topics${p.systemRules.isNotEmpty ? ', ${p.systemRules.length} auto-systems' : ''}${p.todos.isNotEmpty ? ', ${p.todos.length} reminders' : ''}.',
        ),
      ),
    );
  }

  Future<void> _copyCsvTemplate() async {
    await Clipboard.setData(const ClipboardData(text: PaceImportExport.syllabusCsvTemplate));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Syllabus CSV template copied to clipboard.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.90,
      maxChildSize: 0.96,
      builder: (ctx, scrollCtrl) => ListView(
        controller: scrollCtrl,
        padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
        children: [
          Row(
            children: [
              Expanded(child: Text('New Syllabus Track', style: Theme.of(ctx).textTheme.titleLarge)),
              IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _titleCtrl,
            decoration: InputDecoration(
              labelText: _mode == _TrackSourceMode.manual
                  ? 'Track name (e.g. GATE CS, MBA Sem 3)'
                  : 'Track name (optional override)',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _descCtrl,
            decoration: const InputDecoration(labelText: 'Short description (optional)'),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _preset,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Stage preset'),
            items: const [
              DropdownMenuItem(value: 'VRQ', child: Text('V / R / Q (Video · Revision · Practice)', overflow: TextOverflow.ellipsis)),
              DropdownMenuItem(value: 'RNS', child: Text('R / N / S (Read · Notes · Summary)', overflow: TextOverflow.ellipsis)),
              DropdownMenuItem(value: 'LPB', child: Text('L / P / B (Learn · Practice · Build)', overflow: TextOverflow.ellipsis)),
              DropdownMenuItem(value: 'DONE', child: Text('Single checkbox (Done)', overflow: TextOverflow.ellipsis)),
              DropdownMenuItem(value: 'CUSTOM', child: Text('Custom stages…', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) {
              setState(() => _preset = v ?? 'VRQ');
              _clearPreview();
            },
          ),
          if (_preset == 'CUSTOM')
            _CustomStagesEditor(
              stages: _customStages,
              onChanged: () {
                setState(() {
                  _preview = null;
                  _error = null;
                });
              },
            ),
          const SizedBox(height: 14),
          Text('Add syllabus from', style: Theme.of(ctx).textTheme.titleMedium),
          const SizedBox(height: 8),
          SegmentedButton<_TrackSourceMode>(
            segments: const [
              ButtonSegment(value: _TrackSourceMode.manual, label: Text('Manual'), icon: Icon(Icons.edit_note, size: 17)),
              ButtonSegment(value: _TrackSourceMode.csv, label: Text('CSV'), icon: Icon(Icons.table_chart_outlined, size: 17)),
              ButtonSegment(value: _TrackSourceMode.json, label: Text('JSON'), icon: Icon(Icons.data_object_outlined, size: 17)),
            ],
            selected: {_mode},
            onSelectionChanged: (s) => setState(() {
              _mode = s.first;
              _preview = null;
              _error = null;
            }),
          ),
          const SizedBox(height: 14),
          if (_mode == _TrackSourceMode.manual) ...[
            ..._draftSubjects.asMap().entries.map((entry) {
              final si = entry.key;
              final sub = entry.value;
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tk.surface2,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: tk.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: sub.nameCtrl,
                            decoration: InputDecoration(
                              labelText: 'Subject ${si + 1}',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: sub.examDateCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Exam (YYYY-MM-DD)',
                              isDense: true,
                            ),
                          ),
                        ),
                        if (_draftSubjects.length > 1)
                          IconButton(
                            tooltip: 'Remove subject',
                            onPressed: () {
                              setState(() {
                                final removed = _draftSubjects.removeAt(si);
                                removed.dispose();
                              });
                            },
                            icon: Icon(Icons.delete_outline, color: tk.danger, size: 20),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ...sub.units.asMap().entries.map((uEntry) {
                      final ui = uEntry.key;
                      final unit = uEntry.value;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: tk.surface,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: tk.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: unit.nameCtrl,
                                    decoration: InputDecoration(labelText: 'Unit ${ui + 1}', isDense: true),
                                  ),
                                ),
                                if (sub.units.length > 1)
                                  IconButton(
                                    tooltip: 'Remove unit',
                                    onPressed: () {
                                      setState(() {
                                        final removed = sub.units.removeAt(ui);
                                        removed.dispose();
                                      });
                                    },
                                    icon: Icon(Icons.close, size: 18, color: tk.textMuted),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            ...unit.topics.asMap().entries.map((tEntry) {
                              final ti = tEntry.key;
                              final topic = tEntry.value;
                              return Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Row(
                                  children: [
                                    Expanded(
                                      flex: 4,
                                      child: TextField(
                                        controller: topic.titleCtrl,
                                        decoration: const InputDecoration(hintText: 'Topic title', isDense: true),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      flex: 1,
                                      child: TextField(
                                        controller: topic.minutesCtrl,
                                        keyboardType: TextInputType.number,
                                        decoration: const InputDecoration(hintText: 'Min', isDense: true),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      flex: 2,
                                      child: TextField(
                                        controller: topic.tagsCtrl,
                                        decoration: const InputDecoration(hintText: 'Tags', isDense: true),
                                      ),
                                    ),
                                    if (unit.topics.length > 1)
                                      IconButton(
                                        tooltip: 'Remove topic',
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () {
                                          setState(() {
                                            final removed = unit.topics.removeAt(ti);
                                            removed.dispose();
                                          });
                                        },
                                        icon: Icon(Icons.remove_circle_outline, size: 18, color: tk.textMuted),
                                      ),
                                  ],
                                ),
                              );
                            }),
                            const SizedBox(height: 6),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: () => setState(() => unit.topics.add(_DraftTopic())),
                                icon: const Icon(Icons.add, size: 16),
                                label: const Text('Add topic'),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => setState(
                          () => sub.units.add(_DraftUnit(name: 'Unit ${sub.units.length + 1}')),
                        ),
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Add unit'),
                      ),
                    ),
                  ],
                ),
              );
            }),
            OutlinedButton.icon(
              onPressed: () => setState(
                () => _draftSubjects.add(_DraftSubject(name: 'Subject ${_draftSubjects.length + 1}')),
              ),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add subject'),
            ),
          ] else ...[
            if (_mode == _TrackSourceMode.csv) ...[
              Text(
                'Upload a .csv file (great for large syllabi) or paste rows. Columns: subject,unit,topic,minutes,tags,examDate.',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ElevatedButton.icon(
                    onPressed: _pickFile,
                    icon: const Icon(Icons.upload_file_outlined, size: 17),
                    label: const Text('Upload CSV File'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _copyCsvTemplate,
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('Copy CSV Template'),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _uploadedFile = null;
                        _importCtrl.text = PaceImportExport.syllabusCsvTemplate;
                      });
                      _clearPreview();
                    },
                    child: const Text('Load Example'),
                  ),
                ],
              ),
            ] else ...[
              Text(
                'Upload a .json file (recommended for large syllabi like 1,000+ topic MBBS JSON) or paste smaller JSON below. Accepts any syllabus shape.',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: ElevatedButton.icon(
                  onPressed: _pickFile,
                  icon: const Icon(Icons.upload_file_outlined, size: 17),
                  label: const Text('Upload JSON File'),
                ),
              ),
            ],
            if (_uploadedFile != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: tk.surface2,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: tk.doneBorder),
                ),
                child: Row(
                  children: [
                    Icon(Icons.insert_drive_file_outlined, size: 18, color: tk.limeText),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${_uploadedFile!.name} · ${(_uploadedFile!.sizeBytes / 1024).toStringAsFixed(1)} KB',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: tk.text),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Remove file',
                      onPressed: () => setState(() {
                        _uploadedFile = null;
                        _preview = null;
                        _error = null;
                      }),
                      icon: const Icon(Icons.close, size: 17),
                    ),
                  ],
                ),
              ),
            ] else ...[
              const SizedBox(height: 8),
              TextField(
                controller: _importCtrl,
                minLines: 4,
                maxLines: 8,
                onChanged: (_) => _clearPreview(),
                decoration: InputDecoration(
                  labelText: _mode == _TrackSourceMode.csv ? 'Or paste CSV syllabus' : 'Or paste JSON syllabus',
                  alignLabelWithHint: true,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: _runImportPreview,
                icon: const Icon(Icons.preview_outlined, size: 18),
                label: Text(_mode == _TrackSourceMode.csv ? 'Preview CSV' : 'Preview JSON'),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(color: tk.dangerBg, borderRadius: BorderRadius.circular(10)),
              child: Text(_error!, style: TextStyle(color: tk.danger, fontSize: 12.5)),
            ),
          ],
          if (_preview != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: tk.limeTint,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: tk.doneBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_preview!.sourceLabel, style: TextStyle(fontWeight: FontWeight.w700, color: tk.limeText)),
                  const SizedBox(height: 4),
                  Text(
                    'Topics: ${_preview!.totalImportedTopics} · Auto-Systems: ${_preview!.systemRules.length} · Exam Reminders: ${_preview!.todos.length}',
                    style: TextStyle(fontSize: 12.5, color: tk.textSoft),
                  ),
                  ..._preview!.warnings.map(
                    (w) => Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text('• $w', style: Theme.of(ctx).textTheme.bodySmall),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          ElevatedButton(
            onPressed: _createTrack,
            child: const Text('Create Track', maxLines: 1, softWrap: false),
          ),
        ],
      ),
    );
  }
}

Future<void> showEditTrackSheet(BuildContext context, PaceStore store, PaceTrack track) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _EditTrackSheet(store: store, track: track),
  );
}

class _EditTrackSheet extends StatefulWidget {
  const _EditTrackSheet({required this.store, required this.track});
  final PaceStore store;
  final PaceTrack track;

  @override
  State<_EditTrackSheet> createState() => _EditTrackSheetState();
}

class _EditTrackSheetState extends State<_EditTrackSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _descCtrl;
  final _importCtrl = TextEditingController();
  PickedTextFile? _uploadedFile;
  late String _preset;
  late final List<_DraftStage> _customStages;
  bool _showImport = false;
  bool _isCsv = true;
  bool _replaceSubjects = false;
  ImportPreview? _preview;
  String? _error;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.track.title);
    _descCtrl = TextEditingController(text: widget.track.description);
    _preset = _detectPreset(widget.track.stages);
    _customStages = widget.track.stages.isNotEmpty
        ? widget.track.stages
            .map((s) => _DraftStage(label: s.label, shortLabel: s.shortLabel))
            .toList()
        : [_DraftStage(label: 'Learn', shortLabel: 'L')];
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _importCtrl.dispose();
    for (final st in _customStages) {
      st.dispose();
    }
    super.dispose();
  }

  Future<void> _copy(String label, String content) async {
    await Clipboard.setData(ClipboardData(text: content));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copied to clipboard (${content.length} chars).')),
    );
  }

  void _saveDetails() {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Track name cannot be empty.');
      return;
    }
    final resolvedStages = _stagesForPreset(_preset, customStages: _customStages);
    if (resolvedStages.isEmpty) {
      setState(() => _error = 'Add at least one custom stage with a label.');
      return;
    }
    widget.store.updateTrackMeta(
      widget.track.id,
      title: title,
      description: _descCtrl.text.trim(),
      stages: resolvedStages,
    );
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Updated track "$title".')));
  }

  Future<void> _downloadTrack(String filename, String content, String mimeType) async {
    final ok = await downloadTextFile(filename: filename, content: content, mimeType: mimeType);
    if (!ok) {
      await Clipboard.setData(ClipboardData(text: content));
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok ? 'Saved $filename' : '$filename copied to clipboard (${content.length} chars).',
        ),
      ),
    );
  }

  Future<void> _pickUpdateFile() async {
    try {
      final picked = await pickTextFile(accept: _isCsv ? '.csv,.txt' : '.json,.txt');
      if (picked == null) return;
      setState(() {
        _uploadedFile = picked;
        _importCtrl.clear();
        _error = null;
      });
      _runPreview();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not open file manager: $e');
    }
  }

  bool _runPreview() {
    final content = _uploadedFile?.content ?? _importCtrl.text;
    final filename = _uploadedFile?.name ?? (_isCsv ? 'update.csv' : 'update.json');
    try {
      final preview = PaceImportExport.parseImport(
        filename: filename,
        content: content,
        customTrackTitle: widget.track.title,
      );
      if (preview.tracks.isEmpty) {
        setState(() {
          _preview = null;
          _error = 'No syllabus subjects/topics found in that ${_isCsv ? 'CSV' : 'JSON'}.';
        });
        return false;
      }
      setState(() {
        _preview = preview;
        _error = null;
      });
      return true;
    } catch (e) {
      setState(() {
        _preview = null;
        _error = e.toString();
      });
      return false;
    }
  }

  void _applySyllabusUpdate() {
    if (!_runPreview() || _preview == null) return;
    final p = _preview!;
    final incomingSubjects = p.tracks.expand((t) => t.subjects).toList();
    widget.store.mergeSyllabusIntoTrack(
      widget.track.id,
      subjects: incomingSubjects,
      autoRules: p.systemRules,
      autoTodos: p.todos,
      replaceSubjects: _replaceSubjects,
    );
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${_replaceSubjects ? 'Replaced' : 'Merged'} ${p.totalImportedTopics} topics into "${widget.track.title}".',
        ),
      ),
    );
  }

  Future<void> _confirmDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Delete Track?'),
        content: Text('Delete "${widget.track.title}" and its stage progress? Linked tasks will remain unlinked.'),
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
    if (ok == true && mounted) {
      final deleted = widget.store.deleteTrack(widget.track.id);
      if (deleted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Deleted "${widget.track.title}".')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    final canDelete = widget.store.tracks.length > 1;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.86,
      maxChildSize: 0.96,
      builder: (ctx, scrollCtrl) => ListView(
        controller: scrollCtrl,
        padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
        children: [
          Row(
            children: [
              Expanded(child: Text('Edit Track', style: Theme.of(ctx).textTheme.titleLarge)),
              IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
            ],
          ),
          const SizedBox(height: 10),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Details & Export')),
              ButtonSegment(value: true, label: Text('Update via CSV / JSON')),
            ],
            selected: {_showImport},
            onSelectionChanged: (s) => setState(() {
              _showImport = s.first;
              _error = null;
              _preview = null;
            }),
          ),
          const SizedBox(height: 14),
          if (!_showImport) ...[
            TextField(
              controller: _titleCtrl,
              decoration: const InputDecoration(labelText: 'Track name'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _descCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Description'),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _preset,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Stage preset'),
              items: const [
                DropdownMenuItem(value: 'VRQ', child: Text('V / R / Q (Video · Revision · Practice)', overflow: TextOverflow.ellipsis)),
                DropdownMenuItem(value: 'RNS', child: Text('R / N / S (Read · Notes · Summary)', overflow: TextOverflow.ellipsis)),
                DropdownMenuItem(value: 'LPB', child: Text('L / P / B (Learn · Practice · Build)', overflow: TextOverflow.ellipsis)),
                DropdownMenuItem(value: 'DONE', child: Text('Single checkbox (Done)', overflow: TextOverflow.ellipsis)),
                DropdownMenuItem(value: 'CUSTOM', child: Text('Custom stages…', overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _preset = v ?? 'VRQ'),
            ),
            if (_preset == 'CUSTOM')
              _CustomStagesEditor(
                stages: _customStages,
                onChanged: () => setState(() => _error = null),
              ),
            const SizedBox(height: 16),
            Text('Export this track (subjects, progress & systems)', style: Theme.of(ctx).textTheme.bodySmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ElevatedButton.icon(
                  onPressed: () => _downloadTrack(
                    '${_safeFileSlug(widget.track.title)}.json',
                    widget.store.exportSingleTrackJson(widget.track),
                    'application/json',
                  ),
                  icon: const Icon(Icons.download_outlined, size: 17),
                  label: const Text('Download JSON'),
                ),
                ElevatedButton.icon(
                  onPressed: () => _downloadTrack(
                    '${_safeFileSlug(widget.track.title)}.csv',
                    PaceImportExport.exportTrackCsv(widget.track),
                    'text/csv',
                  ),
                  icon: const Icon(Icons.download_outlined, size: 17),
                  label: const Text('Download CSV'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _copy(
                    'Track JSON',
                    widget.store.exportSingleTrackJson(widget.track),
                  ),
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('Copy JSON'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _copy('Track CSV', PaceImportExport.exportTrackCsv(widget.track)),
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('Copy CSV'),
                ),
              ],
            ),
            const SizedBox(height: 18),
            ElevatedButton(onPressed: _saveDetails, child: const Text('Save Changes')),
            if (canDelete) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: _confirmDelete,
                icon: Icon(Icons.delete_outline, color: tk.danger),
                label: Text('Delete Track', style: TextStyle(color: tk.danger)),
              ),
            ],
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, label: Text('CSV')),
                      ButtonSegment(value: false, label: Text('JSON')),
                    ],
                    selected: {_isCsv},
                    onSelectionChanged: (s) => setState(() {
                      _isCsv = s.first;
                      _preview = null;
                      _error = null;
                    }),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Merge')),
                      ButtonSegment(value: true, label: Text('Replace')),
                    ],
                    selected: {_replaceSubjects},
                    onSelectionChanged: (s) => setState(() => _replaceSubjects = s.first),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _replaceSubjects
                  ? 'Replace clears current subjects/progress in "${widget.track.title}" and loads the new syllabus.'
                  : 'Merge appends new subjects, units, and topics into "${widget.track.title}" without erasing progress.',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            if (_isCsv) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => _copy('Syllabus CSV template', PaceImportExport.syllabusCsvTemplate),
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('Copy CSV Template'),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: ElevatedButton.icon(
                onPressed: _pickUpdateFile,
                icon: const Icon(Icons.upload_file_outlined, size: 17),
                label: Text(_isCsv ? 'Upload CSV File' : 'Upload JSON File'),
              ),
            ),
            if (_uploadedFile != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: tk.surface2,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: tk.doneBorder),
                ),
                child: Row(
                  children: [
                    Icon(Icons.insert_drive_file_outlined, size: 18, color: tk.limeText),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${_uploadedFile!.name} · ${(_uploadedFile!.sizeBytes / 1024).toStringAsFixed(1)} KB',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: tk.text),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() {
                        _uploadedFile = null;
                        _preview = null;
                        _error = null;
                      }),
                      icon: const Icon(Icons.close, size: 17),
                    ),
                  ],
                ),
              ),
            ] else ...[
              const SizedBox(height: 6),
              TextField(
                controller: _importCtrl,
                minLines: 4,
                maxLines: 8,
                onChanged: (_) => setState(() {
                  _preview = null;
                  _error = null;
                }),
                decoration: InputDecoration(
                  labelText: _isCsv ? 'Or paste CSV syllabus rows' : 'Or paste JSON syllabus',
                  alignLabelWithHint: true,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton(onPressed: _runPreview, child: const Text('Preview')),
            ),
            if (_preview != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tk.limeTint,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: tk.doneBorder),
                ),
                child: Text(
                  '${_preview!.sourceLabel}\nTopics: ${_preview!.totalImportedTopics} · Auto-Systems: ${_preview!.systemRules.length}',
                  style: TextStyle(fontSize: 12.5, color: tk.limeText, fontWeight: FontWeight.w600),
                ),
              ),
            ],
            const SizedBox(height: 14),
            ElevatedButton(
              onPressed: _applySyllabusUpdate,
              child: Text(_replaceSubjects ? 'Replace Syllabus' : 'Merge into Track'),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(color: tk.dangerBg, borderRadius: BorderRadius.circular(10)),
              child: Text(_error!, style: TextStyle(color: tk.danger, fontSize: 12.5)),
            ),
          ],
        ],
      ),
    );
  }
}

Future<void> showSubjectDialog(
  BuildContext context,
  PaceStore store,
  String trackId, {
  PaceSubject? existing,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _SubjectDialog(store: store, trackId: trackId, existing: existing),
  );
}

class _SubjectDialog extends StatefulWidget {
  const _SubjectDialog({required this.store, required this.trackId, this.existing});
  final PaceStore store;
  final String trackId;
  final PaceSubject? existing;

  @override
  State<_SubjectDialog> createState() => _SubjectDialogState();
}

class _SubjectDialogState extends State<_SubjectDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _codeCtrl;
  late final TextEditingController _examCtrl;
  late final TextEditingController _catCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _codeCtrl = TextEditingController(text: widget.existing?.paperCode ?? '');
    _examCtrl = TextEditingController(text: widget.existing?.examDate ?? '');
    _catCtrl = TextEditingController(text: widget.existing?.category ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _codeCtrl.dispose();
    _examCtrl.dispose();
    _catCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    return AlertDialog(
      title: Text(isEdit ? 'Edit Subject' : 'Add Subject'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Subject name')),
            const SizedBox(height: 10),
            TextField(controller: _codeCtrl, decoration: const InputDecoration(labelText: 'Paper code (optional)')),
            const SizedBox(height: 10),
            TextField(controller: _examCtrl, decoration: const InputDecoration(labelText: 'Exam date (YYYY-MM-DD, optional)')),
            const SizedBox(height: 10),
            TextField(controller: _catCtrl, decoration: const InputDecoration(labelText: 'Category (optional)')),
          ],
        ),
      ),
      actions: [
        if (isEdit)
          TextButton(
            onPressed: () {
              widget.store.deleteSubject(widget.trackId, widget.existing!.id);
              Navigator.pop(context);
            },
            child: Text('Delete', style: TextStyle(color: context.tk.danger)),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () {
            final name = _nameCtrl.text.trim();
            if (name.isEmpty) return;
            if (isEdit) {
              widget.store.updateSubject(
                widget.trackId,
                widget.existing!.id,
                name: name,
                paperCode: _codeCtrl.text,
                examDate: _examCtrl.text,
                category: _catCtrl.text,
              );
            } else {
              final ts = DateTime.now().microsecondsSinceEpoch;
              widget.store.addSubject(
                widget.trackId,
                PaceSubject(
                  id: 'sub-$ts',
                  name: name,
                  paperCode: _codeCtrl.text.trim().isNotEmpty ? _codeCtrl.text.trim() : null,
                  examDate: _examCtrl.text.trim().isNotEmpty ? _examCtrl.text.trim() : null,
                  category: _catCtrl.text.trim().isNotEmpty ? _catCtrl.text.trim() : null,
                  units: [PaceUnit(id: 'unit-$ts', name: 'Unit 1', topics: [])],
                ),
              );
            }
            Navigator.pop(context);
          },
          child: Text(isEdit ? 'Save' : 'Add'),
        ),
      ],
    );
  }
}

Future<void> showUnitDialog(
  BuildContext context,
  PaceStore store,
  String trackId,
  String subjectId, {
  PaceUnit? existing,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _UnitDialog(store: store, trackId: trackId, subjectId: subjectId, existing: existing),
  );
}

class _UnitDialog extends StatefulWidget {
  const _UnitDialog({required this.store, required this.trackId, required this.subjectId, this.existing});
  final PaceStore store;
  final String trackId;
  final String subjectId;
  final PaceUnit? existing;

  @override
  State<_UnitDialog> createState() => _UnitDialogState();
}

class _UnitDialogState extends State<_UnitDialog> {
  late final TextEditingController _nameCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    return AlertDialog(
      title: Text(isEdit ? 'Edit Unit' : 'Add Unit'),
      content: TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Unit name (e.g. Unit 2: Thermodynamics)')),
      actions: [
        if (isEdit)
          TextButton(
            onPressed: () {
              widget.store.deleteUnit(widget.trackId, widget.subjectId, widget.existing!.id);
              Navigator.pop(context);
            },
            child: Text('Delete', style: TextStyle(color: context.tk.danger)),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () {
            final name = _nameCtrl.text.trim();
            if (name.isEmpty) return;
            if (isEdit) {
              widget.store.updateUnit(widget.trackId, widget.subjectId, widget.existing!.id, name: name);
            } else {
              widget.store.addUnit(
                widget.trackId,
                widget.subjectId,
                PaceUnit(id: 'unit-${DateTime.now().microsecondsSinceEpoch}', name: name, topics: []),
              );
            }
            Navigator.pop(context);
          },
          child: Text(isEdit ? 'Save' : 'Add'),
        ),
      ],
    );
  }
}

Future<void> showTopicDialog(
  BuildContext context,
  PaceStore store,
  String trackId,
  String subjectId,
  String unitId, {
  PaceTopic? existing,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _TopicDialog(
      store: store,
      trackId: trackId,
      subjectId: subjectId,
      unitId: unitId,
      existing: existing,
    ),
  );
}

class _TopicDialog extends StatefulWidget {
  const _TopicDialog({
    required this.store,
    required this.trackId,
    required this.subjectId,
    required this.unitId,
    this.existing,
  });
  final PaceStore store;
  final String trackId;
  final String subjectId;
  final String unitId;
  final PaceTopic? existing;

  @override
  State<_TopicDialog> createState() => _TopicDialogState();
}

class _TopicDialogState extends State<_TopicDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _minsCtrl;
  late final TextEditingController _phaseCtrl;
  late final TextEditingController _tagsCtrl;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.existing?.title ?? '');
    _minsCtrl = TextEditingController(text: (widget.existing?.estMinutes ?? 30).toString());
    _phaseCtrl = TextEditingController(text: (widget.existing?.phase ?? 1).toString());
    _tagsCtrl = TextEditingController(text: widget.existing?.tags.join(', ') ?? '');
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _minsCtrl.dispose();
    _phaseCtrl.dispose();
    _tagsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    return AlertDialog(
      title: Text(isEdit ? 'Edit Topic' : 'Add Topic'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _titleCtrl, decoration: const InputDecoration(labelText: 'Topic title')),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _minsCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Minutes'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _phaseCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Phase'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _tagsCtrl,
              decoration: const InputDecoration(labelText: 'Tags (comma separated, links Systems)'),
            ),
          ],
        ),
      ),
      actions: [
        if (isEdit)
          TextButton(
            onPressed: () {
              widget.store.deleteTopic(widget.trackId, widget.subjectId, widget.unitId, widget.existing!.id);
              Navigator.pop(context);
            },
            child: Text('Delete', style: TextStyle(color: context.tk.danger)),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () {
            final title = _titleCtrl.text.trim();
            if (title.isEmpty) return;
            final mins = (int.tryParse(_minsCtrl.text.trim()) ?? 30).clamp(5, 600);
            final phase = (int.tryParse(_phaseCtrl.text.trim()) ?? 1).clamp(1, 20);
            final tags = _tagsCtrl.text
                .split(',')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
            if (isEdit) {
              widget.store.updateTopic(
                widget.trackId,
                widget.subjectId,
                widget.unitId,
                widget.existing!.id,
                title: title,
                estMinutes: mins,
                phase: phase,
                tags: tags,
              );
            } else {
              widget.store.addTopic(
                widget.trackId,
                widget.subjectId,
                widget.unitId,
                PaceTopic(
                  id: 'top-${DateTime.now().microsecondsSinceEpoch}',
                  title: title,
                  estMinutes: mins,
                  phase: phase,
                  tags: tags,
                ),
              );
            }
            Navigator.pop(context);
          },
          child: Text(isEdit ? 'Save' : 'Add'),
        ),
      ],
    );
  }
}
