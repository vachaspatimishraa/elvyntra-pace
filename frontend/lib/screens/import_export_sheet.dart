import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../services/file_picker_bridge.dart';
import '../services/import_export.dart';
import '../state/pace_store.dart';
import '../theme/pace_theme.dart';

/// Import sheet (Export removed from Settings per user request):
/// - Import: JSON (Backup, Flat Syllabus Array, Nested University Syllabus) & CSV ONLY (rejects .pdf)
Future<void> showImportExportSheet(BuildContext context, PaceStore store) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _ImportExportSheetBody(store: store),
  );
}

class _ImportExportSheetBody extends StatefulWidget {
  const _ImportExportSheetBody({required this.store});
  final PaceStore store;

  @override
  State<_ImportExportSheetBody> createState() => _ImportExportSheetBodyState();
}

class _ImportExportSheetBodyState extends State<_ImportExportSheetBody> {
  final _filenameCtrl = TextEditingController(text: 'syllabus.json');
  final _trackNameCtrl = TextEditingController();
  final _contentCtrl = TextEditingController();
  PickedTextFile? _uploadedFile;
  bool _replaceMode = false;
  ImportPreview? _preview;
  String? _error;

  @override
  void dispose() {
    _filenameCtrl.dispose();
    _trackNameCtrl.dispose();
    _contentCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    try {
      final picked = await pickTextFile(accept: '.json,.csv,.txt');
      if (picked == null) return;
      setState(() {
        _uploadedFile = picked;
        _filenameCtrl.text = picked.name;
        _contentCtrl.clear();
        _error = null;
      });
      _validate();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not open file manager: $e');
    }
  }

  void _validate() {
    final content = _uploadedFile?.content ?? _contentCtrl.text;
    final filename = _uploadedFile?.name ?? _filenameCtrl.text;
    try {
      final preview = PaceImportExport.parseImport(
        filename: filename,
        content: content,
        customTrackTitle: _trackNameCtrl.text.trim(),
      );
      setState(() {
        _preview = preview;
        _error = null;
      });
    } catch (e) {
      setState(() {
        _preview = null;
        _error = e.toString();
      });
    }
  }

  void _apply() {
    final p = _preview;
    if (p == null) return;
    widget.store.applyImport(
      importedTodos: p.todos,
      importedTracks: p.tracks,
      importedSystemRules: p.systemRules,
      importedStages: p.completedStages,
      replace: _replaceMode,
    );
    final importedTrack = p.tracks.isNotEmpty;
    if (importedTrack) widget.store.setTab(1);
    Navigator.pop(context);
    final parts = <String>[
      if (p.tracks.isNotEmpty) '${p.tracks.length} track(s) · ${p.totalImportedTopics} topics',
      if (p.systemRules.isNotEmpty) '${p.systemRules.length} auto-systems',
      if (p.todos.isNotEmpty) '${p.todos.length} task(s)',
    ];
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Imported ${parts.join(', ')} (${_replaceMode ? 'Replaced' : 'Merged'}).',
        ),
      ),
    );
  }

  Future<void> _copyExport(String label, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copied to clipboard (${text.length} chars)')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      maxChildSize: 0.96,
      builder: (ctx, scrollCtrl) => ListView(
        controller: scrollCtrl,
        padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
        children: [
          Text('Import Data', style: Theme.of(ctx).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Supports Flat Syllabus JSON ([{Group, Unit, Topic, Minutes, Tags}]), Nested University JSON ({subjects: [...]}), Pace Backup JSON, Syllabus CSV (subject,unit,topic,minutes,tags,examDate), and Task CSV. No PDF import.',
            style: Theme.of(ctx).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton.icon(
                onPressed: () => _copyExport('Task CSV template', PaceImportExport.csvTemplate),
                icon: Icon(Icons.table_chart_outlined, size: 18, color: tk.limeText),
                label: Text('Task CSV Template', style: TextStyle(color: tk.limeText)),
              ),
              TextButton.icon(
                onPressed: () => _copyExport('Syllabus CSV template', PaceImportExport.syllabusCsvTemplate),
                icon: Icon(Icons.menu_book_outlined, size: 18, color: tk.limeText),
                label: Text('Syllabus CSV Template', style: TextStyle(color: tk.limeText)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Divider(),
          const SizedBox(height: 12),
          Text('Import (JSON or CSV file — no size/paste limit)', style: Theme.of(ctx).textTheme.titleMedium),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: ElevatedButton.icon(
              onPressed: _pickFile,
              icon: const Icon(Icons.upload_file_outlined, size: 18),
              label: const Text('Upload JSON / CSV File'),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _filenameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'File name (.json or .csv)',
                    hintText: 'syllabus.json',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _trackNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Track name (optional)',
                    hintText: 'e.g. MBBS Final Year',
                  ),
                ),
              ),
            ],
          ),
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
            const SizedBox(height: 10),
            TextField(
              controller: _contentCtrl,
              minLines: 4,
              maxLines: 8,
              decoration: const InputDecoration(
                labelText: 'Or paste small JSON / CSV contents',
                alignLabelWithHint: true,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Merge')),
                    ButtonSegment(value: true, label: Text('Replace')),
                  ],
                  selected: {_replaceMode},
                  onSelectionChanged: (s) => setState(() => _replaceMode = s.first),
                ),
              ),
              const SizedBox(width: 10),
              ElevatedButton(
                onPressed: _validate,
                child: const Text('Preview', maxLines: 1, softWrap: false),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: tk.dangerBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(_error!, style: TextStyle(color: tk.danger, fontSize: 13)),
            ),
          ],
          if (_preview != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: tk.limeTint,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: tk.doneBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _preview!.sourceLabel,
                    style: TextStyle(fontWeight: FontWeight.w700, color: tk.limeText),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Tracks: ${_preview!.tracks.length} · Topics: ${_preview!.totalImportedTopics} · Auto-Systems: ${_preview!.systemRules.length} · Tasks/Reminders: ${_preview!.todos.length}',
                    style: TextStyle(fontSize: 12.5, color: tk.textSoft),
                  ),
                  ..._preview!.warnings.map(
                    (w) => Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('• $w', style: Theme.of(ctx).textTheme.bodySmall),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: _apply,
                    child: Text(
                      _replaceMode ? 'Confirm Replace' : 'Confirm Merge',
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
