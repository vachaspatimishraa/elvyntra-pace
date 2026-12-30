import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../services/import_export.dart';
import '../state/pace_store.dart';
import '../theme/pace_theme.dart';

/// Strict contract: Export = JSON & PDF report; Import = JSON & CSV ONLY (no PDF import).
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
  final _filenameCtrl = TextEditingController(text: 'tasks.csv');
  final _contentCtrl = TextEditingController();
  bool _replaceMode = false;
  ImportPreview? _preview;
  String? _error;

  @override
  void dispose() {
    _filenameCtrl.dispose();
    _contentCtrl.dispose();
    super.dispose();
  }

  void _validate() {
    try {
      final preview = PaceImportExport.parseImport(
        filename: _filenameCtrl.text,
        content: _contentCtrl.text,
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
    if (_preview == null) return;
    widget.store.applyImport(
      importedTodos: _preview!.todos,
      importedStages: _preview!.completedStages,
      replace: _replaceMode,
    );
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Imported ${_preview!.todos.length} tasks (${_replaceMode ? 'Replaced' : 'Merged'}).',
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
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final limeInk = isDark ? PaceColors.lime : PaceColors.limeInkLight;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (ctx, scrollCtrl) => ListView(
        controller: scrollCtrl,
        padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
        children: [
          Text('Import & Export Data', style: Theme.of(ctx).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Export: JSON & PDF report · Import: JSON & CSV only (no PDF import).',
            style: Theme.of(ctx).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          Text('Export', style: Theme.of(ctx).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _copyExport('JSON backup', widget.store.exportBackupJson()),
                icon: const Icon(Icons.data_object_outlined, size: 18),
                label: const Text('Export JSON', maxLines: 1, softWrap: false),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  final report = PaceImportExport.buildPdfReportSummary(
                    user: widget.store.currentUser,
                    tracks: widget.store.tracks,
                    todos: widget.store.todos,
                    progressOf: widget.store.trackProgressPercent,
                  );
                  _copyExport('PDF report summary', report);
                },
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: const Text('Export PDF Report', maxLines: 1, softWrap: false),
              ),
              TextButton.icon(
                onPressed: () => _copyExport('CSV template', PaceImportExport.csvTemplate),
                icon: Icon(Icons.table_chart_outlined, size: 18, color: limeInk),
                label: Text('Copy CSV Template', style: TextStyle(color: limeInk)),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const Divider(),
          const SizedBox(height: 12),
          Text('Import (JSON or CSV only)', style: Theme.of(ctx).textTheme.titleMedium),
          const SizedBox(height: 10),
          TextField(
            controller: _filenameCtrl,
            decoration: const InputDecoration(
              labelText: 'File name (must end with .json or .csv)',
              hintText: 'backup.json or tasks.csv',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _contentCtrl,
            minLines: 4,
            maxLines: 8,
            decoration: const InputDecoration(
              labelText: 'Paste JSON or CSV contents',
              alignLabelWithHint: true,
            ),
          ),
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
                color: cs.error.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(_error!, style: TextStyle(color: cs.error, fontSize: 13)),
            ),
          ],
          if (_preview != null) ...[
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Ready from ${_preview!.sourceLabel}: ${_preview!.todos.length} tasks, ${_preview!.completedStages.length} stage checks',
                      style: const TextStyle(fontWeight: FontWeight.w600),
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
            ),
          ],
        ],
      ),
    );
  }
}
