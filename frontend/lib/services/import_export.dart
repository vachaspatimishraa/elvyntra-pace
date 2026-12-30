import 'dart:convert';
import '../models/models.dart';

class ImportPreview {
  const ImportPreview({
    required this.todos,
    required this.completedStages,
    required this.warnings,
    required this.sourceLabel,
  });

  final List<PaceTodo> todos;
  final Set<String> completedStages;
  final List<String> warnings;
  final String sourceLabel;
}

class ImportValidationException implements Exception {
  ImportValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Safe import/export service enforcing the strict product contract:
/// - Export: JSON & PDF report summary
/// - Import: JSON & CSV ONLY (PDF import explicitly rejected!)
class PaceImportExport {
  PaceImportExport._();

  static const csvTemplate =
      'title,dueDate,dueTime,reminderOffsetMins,ringAlarm,priority\n'
      '"Revise ECG Fundamentals",2026-12-31,18:30,15,true,high\n'
      '"Read 25 pages",2027-01-01,21:00,5,false,low\n';

  static String sanitizeCsvCell(String value) {
    final safe = RegExp(r'^[=+\-@\t\r]').hasMatch(value) ? "'$value" : value;
    return '"${safe.replaceAll('"', '""')}"';
  }

  static String exportTodosCsv(List<PaceTodo> todos) {
    final buf = StringBuffer('title,dueDate,dueTime,reminderOffsetMins,ringAlarm,priority\n');
    for (final t in todos) {
      buf.writeln([
        sanitizeCsvCell(t.title),
        t.dueDate ?? '',
        t.dueTime ?? '',
        t.reminderOffsetMins?.toString() ?? '',
        t.ringAlarm.toString(),
        t.priority.name,
      ].join(','));
    }
    return buf.toString();
  }

  /// Generates a clean printable PDF-ready text report summary (used by native PDF/print export).
  static String buildPdfReportSummary({
    required PaceUser? user,
    required List<PaceTrack> tracks,
    required List<PaceTodo> todos,
    required double Function(PaceTrack) progressOf,
  }) {
    final buf = StringBuffer();
    buf.writeln('ELVYNTRA PACE — PROGRESS REPORT');
    buf.writeln('Generated: ${DateTime.now().toIso8601String().substring(0, 16).replaceAll('T', ' ')}');
    buf.writeln('Learner: ${user?.name ?? 'Offline Learner'}');
    buf.writeln('');
    buf.writeln('TRACKS');
    for (final tr in tracks) {
      buf.writeln('- ${tr.title}: ${progressOf(tr).toStringAsFixed(1)}% complete');
    }
    buf.writeln('');
    buf.writeln('TASKS (${todos.length} total, ${todos.where((t) => t.completed).length} completed)');
    for (final t in todos) {
      final box = t.completed ? '[x]' : '[ ]';
      final when = [
        if (t.dueDate != null) t.dueDate!,
        if (t.dueTime != null) t.dueTime!,
      ].join(' ');
      buf.writeln('$box ${t.title}${when.isEmpty ? '' : ' ($when)'}');
    }
    return buf.toString();
  }

  static ImportPreview parseImport({
    required String filename,
    required String content,
  }) {
    final lower = filename.trim().toLowerCase();
    if (lower.endsWith('.pdf')) {
      throw ImportValidationException(
        'PDF import is not supported. Please import a .json or .csv file instead (PDF is for export only).',
      );
    }
    if (lower.endsWith('.json')) {
      return _parseJson(content);
    }
    if (lower.endsWith('.csv')) {
      return _parseCsv(content);
    }
    throw ImportValidationException(
      'Unsupported file type "$filename". Choose a .json or .csv file.',
    );
  }

  static ImportPreview _parseJson(String raw) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      throw ImportValidationException('Invalid JSON syntax. Check the backup file and try again.');
    }
    if (decoded is! Map<String, dynamic>) {
      throw ImportValidationException('JSON backup must be an object containing "todos" or "completedStages".');
    }
    final warnings = <String>[];
    final todos = <PaceTodo>[];
    final rawTodos = decoded['todos'];
    if (rawTodos is List) {
      for (var i = 0; i < rawTodos.length; i++) {
        final item = rawTodos[i];
        if (item is Map<String, dynamic> && (item['title']?.toString().trim().isNotEmpty ?? false)) {
          todos.add(PaceTodo.fromJson({
            'id': item['id'] ?? 'imp-${DateTime.now().microsecondsSinceEpoch}-$i',
            ...item,
          }));
        } else {
          warnings.add('Skipped todo row ${i + 1}: missing title.');
        }
      }
    }
    final stages = <String>{};
    final rawStages = decoded['completedStages'];
    if (rawStages is List) {
      for (final s in rawStages) {
        if (s is String && s.contains('::')) stages.add(s);
      }
    }
    if (todos.isEmpty && stages.isEmpty) {
      throw ImportValidationException('No valid tasks or stage progress found in this JSON file.');
    }
    return ImportPreview(
      todos: todos,
      completedStages: stages,
      warnings: warnings,
      sourceLabel: 'JSON backup',
    );
  }

  static ImportPreview _parseCsv(String raw) {
    final lines = const LineSplitter()
        .convert(raw)
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.length < 2) {
      throw ImportValidationException('CSV must contain a header row and at least one task row.');
    }
    final headers = _splitCsvLine(lines.first).map((h) => h.trim().toLowerCase()).toList();
    final titleIdx = headers.indexOf('title');
    if (titleIdx == -1) {
      throw ImportValidationException('CSV header is missing the required "title" column.');
    }
    final dateIdx = headers.indexOf('duedate');
    final timeIdx = headers.indexOf('duetime');
    final remIdx = headers.indexOf('reminderoffsetmins');
    final ringIdx = headers.indexOf('ringalarm');
    final prioIdx = headers.indexOf('priority');

    final todos = <PaceTodo>[];
    final warnings = <String>[];
    for (var i = 1; i < lines.length; i++) {
      final cols = _splitCsvLine(lines[i]);
      final title = titleIdx < cols.length ? cols[titleIdx].trim() : '';
      if (title.isEmpty) {
        warnings.add('CSV row ${i + 1} missing title — skipped.');
        continue;
      }
      String? cell(int idx) => (idx >= 0 && idx < cols.length && cols[idx].trim().isNotEmpty) ? cols[idx].trim() : null;
      final remStr = cell(remIdx);
      final prioStr = (cell(prioIdx) ?? 'medium').toLowerCase();
      todos.add(
        PaceTodo(
          id: 'csv-${DateTime.now().microsecondsSinceEpoch}-$i',
          title: title,
          dueDate: cell(dateIdx),
          dueTime: cell(timeIdx),
          reminderOffsetMins: remStr != null ? int.tryParse(remStr) : null,
          ringAlarm: (cell(ringIdx) ?? 'false').toLowerCase() == 'true',
          priority: PacePriority.values.firstWhere(
            (p) => p.name == prioStr,
            orElse: () => PacePriority.medium,
          ),
        ),
      );
    }
    if (todos.isEmpty) {
      throw ImportValidationException('No valid CSV rows found. Download the CSV template to check format.');
    }
    return ImportPreview(
      todos: todos,
      completedStages: const {},
      warnings: warnings,
      sourceLabel: 'CSV import',
    );
  }

  static List<String> _splitCsvLine(String line) {
    final result = <String>[];
    final buf = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          buf.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == ',' && !inQuotes) {
        result.add(buf.toString());
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    result.add(buf.toString());
    return result;
  }
}
