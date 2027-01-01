import 'dart:convert';
import '../models/models.dart';

class ImportPreview {
  const ImportPreview({
    required this.todos,
    required this.tracks,
    required this.systemRules,
    required this.completedStages,
    required this.warnings,
    required this.sourceLabel,
  });

  final List<PaceTodo> todos;
  final List<PaceTrack> tracks;
  final List<PaceSystemRule> systemRules;
  final Set<String> completedStages;
  final List<String> warnings;
  final String sourceLabel;

  int get totalImportedTopics => tracks.fold<int>(
        0,
        (acc, tr) => acc + tr.subjects.fold<int>(0, (s, sub) => s + sub.units.fold<int>(0, (u, un) => u + un.topics.length)),
      );
}

class ImportValidationException implements Exception {
  ImportValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Safe import/export service supporting:
/// 1. Full Elvyntra Pace Backup JSON (`{ tracks, systemRules, todos, completedStages }`)
/// 2. Flat Syllabus JSON Array (`[{ Group, Unit, Topic, Minutes, Tags }]`)
/// 3. Nested University / Course Syllabus JSON (`{ university, program, semester, subjects: [{ paper_code, subject_name, exam_date, category, units: [{ unit_number, chapter_title, lecture_hours, topics: [{ topic, subtopics }] }] }] }`)
/// 4. Task CSV (`title,dueDate,dueTime,...`)
/// Strictly rejects `.pdf` import (PDF is export only).
class PaceImportExport {
  PaceImportExport._();

  static const csvTemplate =
      'title,dueDate,dueTime,reminderOffsetMins,ringAlarm,priority\n'
      '"Revise ECG Fundamentals",2026-12-31,18:30,15,true,high\n'
      '"Read 25 pages",2027-01-01,21:00,5,false,low\n';

  static const syllabusCsvTemplate =
      'subject,unit,topic,minutes,tags,examDate\n'
      '"Physiology","Unit 1: Basics","Introduction",30,"core,Unit-1",2027-01-20\n'
      '"Physiology","Unit 1: Basics","ECG Fundamentals",45,"high-yield,Unit-1",2027-01-20\n'
      '"Anatomy","Unit 1: Neuroanatomy","Cranial Nerves",50,"neuro,Unit-1",2027-01-24\n';

  static String exportTrackCsv(PaceTrack track) {
    final buf = StringBuffer('subject,unit,topic,minutes,tags,examDate\n');
    for (final sub in track.subjects) {
      for (final u in sub.units) {
        for (final t in u.topics) {
          buf.writeln([
            sanitizeCsvCell(sub.name),
            sanitizeCsvCell(u.name),
            sanitizeCsvCell(t.title),
            t.estMinutes.toString(),
            sanitizeCsvCell(t.tags.join(',')),
            sub.examDate ?? '',
          ].join(','));
        }
      }
    }
    return buf.toString();
  }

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
    String? customTrackTitle,
    String? customTrackDescription,
    List<StageDef>? customStages,
  }) {
    final lower = filename.trim().toLowerCase();
    if (lower.endsWith('.pdf')) {
      throw ImportValidationException(
        'PDF import is not supported. Please import a .json or .csv file instead (PDF is for export only).',
      );
    }
    if (lower.endsWith('.json')) {
      return _parseJson(
        content,
        customTrackTitle: customTrackTitle,
        customTrackDescription: customTrackDescription,
        customStages: customStages,
      );
    }
    if (lower.endsWith('.csv')) {
      return _parseCsv(
        content,
        customTrackTitle: customTrackTitle,
        customTrackDescription: customTrackDescription,
        customStages: customStages,
      );
    }
    throw ImportValidationException(
      'Unsupported file type "$filename". Choose a .json or .csv file.',
    );
  }

  static String _slug(String raw) =>
      raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');

  static int _parseUnitPhase(String unitText, List<String> tags) {
    final m = RegExp(r'unit[\s\-_:]*(\d+)', caseSensitive: false).firstMatch('$unitText ${tags.join(' ')}');
    if (m != null) {
      final v = int.tryParse(m.group(1)!);
      if (v != null && v >= 1) return v;
    }
    return 1;
  }

  static List<PaceSystemRule> _buildAutoSystems({
    required String trackId,
    required List<PaceSubject> subjects,
  }) {
    final byCategory = <String, Set<String>>{};
    for (final sub in subjects) {
      for (final u in sub.units) {
        for (final t in u.topics) {
          for (final tag in t.tags) {
            final clean = tag.trim();
            if (clean.isEmpty) continue;
            // Skip per-unit noise tags when forming top-level Systems
            if (RegExp(r'^unit-\d+$', caseSensitive: false).hasMatch(clean)) continue;
            if (RegExp(r'^exam-', caseSensitive: false).hasMatch(clean)) continue;
            byCategory.putIfAbsent(clean, () => <String>{}).add(clean);
          }
        }
      }
    }

    // Prioritize high-signal category tags (e.g. IT, Marketing, Core, Back-to-Back) + paper codes
    final rules = <PaceSystemRule>[];
    final sortedKeys = byCategory.keys.toList()
      ..sort((a, b) {
        int score(String k) {
          if (['it', 'marketing', 'core', 'back-to-back', 'finance', 'hr'].contains(k.toLowerCase())) return 0;
          return 1;
        }
        final sc = score(a).compareTo(score(b));
        return sc != 0 ? sc : a.compareTo(b);
      });

    var phaseIdx = 1;
    for (final key in sortedKeys.take(12)) {
      final isCoreBucket = ['it', 'marketing', 'core', 'back-to-back', 'finance', 'hr'].contains(key.toLowerCase());
      rules.add(
        PaceSystemRule(
          id: 'sys-$trackId-${_slug(key)}',
          trackId: trackId,
          name: isCoreBucket ? '$key Track' : key,
          phase: isCoreBucket ? 1 : (phaseIdx > 3 ? 2 : phaseIdx),
          tags: [key],
          keywords: const [],
        ),
      );
      if (!isCoreBucket) phaseIdx++;
    }
    return rules;
  }

  static ImportPreview _parseJson(
    String raw, {
    String? customTrackTitle,
    String? customTrackDescription,
    List<StageDef>? customStages,
  }) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      throw ImportValidationException('Invalid JSON syntax. Check the file (ensure only one valid JSON object or array is pasted).');
    }

    // FORMAT 1: Flat Syllabus Array: [{ Group, Unit, Topic, Minutes, Tags }]
    if (decoded is List) {
      return _parseFlatSyllabusList(
        decoded,
        customTrackTitle: customTrackTitle,
        customTrackDescription: customTrackDescription,
        customStages: customStages,
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw ImportValidationException(
        'JSON must be a Backup object, Nested University Syllabus object ("subjects": [...]), or Flat Syllabus array ([{ Group, Unit, Topic, Minutes, Tags }]).',
      );
    }

    // FORMAT 2: Nested University / Course Syllabus JSON ({ subjects: [{ units: [{ topics: [...] }] }] })
    if (decoded['subjects'] is List) {
      return _parseNestedUniversitySyllabus(
        decoded,
        customTrackTitle: customTrackTitle,
        customTrackDescription: customTrackDescription,
        customStages: customStages,
      );
    }

    // FORMAT 3: Standard Elvyntra Pace Backup JSON ({ tracks, systemRules, todos, completedStages })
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

    final tracks = <PaceTrack>[];
    if (decoded['tracks'] is List) {
      for (final tr in decoded['tracks'] as List) {
        if (tr is Map<String, dynamic>) {
          tracks.add(PaceTrack.fromJson(tr));
        }
      }
    }

    final rules = <PaceSystemRule>[];
    if (decoded['systemRules'] is List) {
      for (final r in decoded['systemRules'] as List) {
        if (r is Map<String, dynamic>) {
          rules.add(PaceSystemRule.fromJson(r));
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

    if (todos.isEmpty && stages.isEmpty && tracks.isEmpty) {
      throw ImportValidationException('No valid tracks, tasks, or stage progress found in this JSON.');
    }
    return ImportPreview(
      todos: todos,
      tracks: tracks,
      systemRules: rules,
      completedStages: stages,
      warnings: warnings,
      sourceLabel: 'Elvyntra Pace backup JSON',
    );
  }

  /// Parses flat syllabus rows: `{ Group, Unit, Topic, Minutes, Tags }`
  static ImportPreview _parseFlatSyllabusList(
    List<dynamic> list, {
    String? customTrackTitle,
    String? customTrackDescription,
    List<StageDef>? customStages,
    String sourceTypeLabel = 'Flat Syllabus JSON',
  }) {
    final warnings = <String>[];
    final grouped = <String, Map<String, List<PaceTopic>>>{};
    final examDatesByGroup = <String, String>{};
    final seedTs = DateTime.now().microsecondsSinceEpoch;

    for (var i = 0; i < list.length; i++) {
      final row = list[i];
      if (row is! Map<String, dynamic>) {
        warnings.add('Row ${i + 1} skipped: not a JSON object.');
        continue;
      }
      final group = (row['Group'] ?? row['group'] ?? row['Subject'] ?? row['subject'] ?? 'General').toString().trim();
      final unit = (row['Unit'] ?? row['unit'] ?? 'Unit 1').toString().trim();
      final topicTitle = (row['Topic'] ?? row['topic'] ?? row['Title'] ?? row['title'] ?? '').toString().trim();
      if (topicTitle.isEmpty) {
        warnings.add('Row ${i + 1} skipped: missing Topic.');
        continue;
      }
      final mins = (row['Minutes'] ?? row['minutes'] ?? row['estMinutes'] ?? row['estminutes']);
      final estMinutes = mins is num ? mins.toInt().clamp(5, 600) : (int.tryParse(mins?.toString() ?? '') ?? 30);

      final rawTags = row['Tags'] ?? row['tags'] ?? '';
      final tags = rawTags is List
          ? rawTags.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList()
          : rawTags.toString().split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

      final examDate = (row['examDate'] ?? row['examdate'] ?? row['exam_date'] ?? row['ExamDate'])?.toString().trim();
      if (examDate != null && examDate.isNotEmpty) {
        examDatesByGroup[group] = examDate;
      }

      final phase = _parseUnitPhase(unit, tags);
      final id = 'top-flat-$seedTs-$i';
      grouped.putIfAbsent(group, () => {}).putIfAbsent(unit, () => []).add(
            PaceTopic(
              id: id,
              title: topicTitle,
              estMinutes: estMinutes,
              phase: phase,
              tags: tags,
            ),
          );
    }

    if (grouped.isEmpty) {
      throw ImportValidationException('No valid syllabus rows found. Expected keys: Group/Subject, Unit, Topic, Minutes, Tags.');
    }

    final trackId = 'trk-flat-$seedTs';
    final subjects = grouped.entries.map((subEntry) {
      final subSlug = _slug(subEntry.key);
      final paperCodeMatch = RegExp(r'^([A-Z]{2,}[A-Z0-9]+)\s*[-:]').firstMatch(subEntry.key);
      return PaceSubject(
        id: 'sub-$trackId-$subSlug',
        name: subEntry.key,
        paperCode: paperCodeMatch?.group(1),
        examDate: examDatesByGroup[subEntry.key],
        units: subEntry.value.entries.map((uEntry) {
          return PaceUnit(
            id: 'unit-$trackId-$subSlug-${_slug(uEntry.key)}',
            name: uEntry.key,
            topics: uEntry.value,
          );
        }).toList(),
      );
    }).toList();

    final title = (customTrackTitle != null && customTrackTitle.trim().isNotEmpty)
        ? customTrackTitle.trim()
        : (subjects.length == 1 ? subjects.first.name : 'Imported Syllabus (${subjects.length} subjects)');

    final totalTopics = subjects.fold<int>(0, (s, sub) => s + sub.units.fold<int>(0, (u, un) => u + un.topics.length));
    final stages = (customStages != null && customStages.isNotEmpty)
        ? customStages
        : const [
            StageDef(key: 'V', label: 'Video / Lecture', shortLabel: 'V'),
            StageDef(key: 'R', label: 'Revision', shortLabel: 'R'),
            StageDef(key: 'Q', label: 'Practice / PYQ', shortLabel: 'Q'),
          ];
    final description = (customTrackDescription != null && customTrackDescription.trim().isNotEmpty)
        ? customTrackDescription.trim()
        : 'Imported syllabus · ${subjects.length} subjects · $totalTopics topics (linked with Systems & To-Do)';

    final track = PaceTrack(
      id: trackId,
      title: title,
      description: description,
      stages: stages,
      subjects: subjects,
    );

    final systemRules = _buildAutoSystems(trackId: trackId, subjects: subjects);
    final autoTodos = <PaceTodo>[];
    for (final sub in subjects) {
      if (sub.examDate != null && sub.examDate!.isNotEmpty) {
        final firstTopic = sub.units.isNotEmpty && sub.units.first.topics.isNotEmpty
            ? sub.units.first.topics.first
            : null;
        autoTodos.add(
          PaceTodo(
            id: 'todo-exam-$trackId-${_slug(sub.paperCode ?? sub.name)}',
            title: 'Final revision: ${sub.name}',
            topicId: firstTopic?.id,
            stageKey: track.stages.first.key,
            dueDate: sub.examDate,
            dueTime: '09:00',
            reminderOffsetMins: 1440,
            ringAlarm: true,
            priority: PacePriority.high,
          ),
        );
      }
    }
    return ImportPreview(
      todos: autoTodos,
      tracks: [track],
      systemRules: systemRules,
      completedStages: const {},
      warnings: warnings,
      sourceLabel:
          '$sourceTypeLabel (${subjects.length} subjects, $totalTopics topics, ${systemRules.length} auto-systems${autoTodos.isNotEmpty ? ', ${autoTodos.length} exam reminders' : ''})',
    );
  }

  /// Parses nested University/Program syllabus JSON (`subjects[] -> units[] -> topics[] -> subtopics[]`).
  static ImportPreview _parseNestedUniversitySyllabus(
    Map<String, dynamic> root, {
    String? customTrackTitle,
    String? customTrackDescription,
    List<StageDef>? customStages,
  }) {
    final warnings = <String>[];
    final seedTs = DateTime.now().microsecondsSinceEpoch;
    final rawSubjects = root['subjects'] as List<dynamic>;
    final subjects = <PaceSubject>[];
    final trackId = 'trk-uni-$seedTs';

    final program = root['program']?.toString().trim() ?? '';
    final semester = root['semester'] != null ? 'Sem ${root['semester']}' : '';
    final university = root['university']?.toString().trim() ?? '';

    for (var sIdx = 0; sIdx < rawSubjects.length; sIdx++) {
      final sObj = rawSubjects[sIdx];
      if (sObj is! Map<String, dynamic>) {
        warnings.add('Subject #${sIdx + 1} skipped: invalid object.');
        continue;
      }
      final paperCode = sObj['paper_code']?.toString().trim();
      final subjectName = (sObj['subject_name'] ?? sObj['name'] ?? 'Subject ${sIdx + 1}').toString().trim();
      final fullName = (paperCode != null && paperCode.isNotEmpty) ? '$paperCode - $subjectName' : subjectName;
      final category = sObj['category']?.toString().trim();
      final shortCategory = _shortCategory(category);
      final examDate = sObj['exam_date']?.toString().trim();

      final rawUnits = (sObj['units'] as List<dynamic>?) ?? const [];
      final units = <PaceUnit>[];

      for (var uIdx = 0; uIdx < rawUnits.length; uIdx++) {
        final uObj = rawUnits[uIdx];
        if (uObj is! Map<String, dynamic>) continue;
        final unitNum = (uObj['unit_number'] as num?)?.toInt() ?? (uIdx + 1);
        final chapterTitle = (uObj['chapter_title'] ?? uObj['name'] ?? 'Unit $unitNum').toString().trim();
        final unitName = 'Unit $unitNum: $chapterTitle';
        final lectureHours = (uObj['lecture_hours'] as num?)?.toDouble() ?? 6;
        final rawTopics = (uObj['topics'] as List<dynamic>?) ?? const [];

        final expanded = <({String title, int mins})>[];
        for (final tObj in rawTopics) {
          if (tObj is String && tObj.trim().isNotEmpty) {
            expanded.add((title: tObj.trim(), mins: 45));
          } else if (tObj is Map<String, dynamic>) {
            final groupTitle = (tObj['topic'] ?? tObj['title'] ?? '').toString().trim();
            final subs = (tObj['subtopics'] as List<dynamic>?) ?? const [];
            if (subs.isEmpty && groupTitle.isNotEmpty) {
              expanded.add((title: groupTitle, mins: 45));
            } else {
              for (final sub in subs) {
                final subStr = sub.toString().trim();
                if (subStr.isNotEmpty) {
                  expanded.add((
                    title: groupTitle.isNotEmpty ? '$groupTitle - $subStr' : subStr,
                    mins: 45,
                  ));
                }
              }
            }
          }
        }

        final perTopicMins = expanded.isEmpty ? 45 : ((lectureHours * 60) / expanded.length).round().clamp(15, 90);
        final baseTags = <String>[
          if (shortCategory.isNotEmpty) shortCategory,
          if (paperCode != null && paperCode.isNotEmpty) paperCode,
          if (examDate != null && examDate.isNotEmpty) 'Exam-$examDate',
          'Unit-$unitNum',
        ];

        final topics = <PaceTopic>[];
        for (var tIdx = 0; tIdx < expanded.length; tIdx++) {
          topics.add(
            PaceTopic(
              id: 'top-$trackId-s$sIdx-u$uIdx-t$tIdx',
              title: expanded[tIdx].title,
              estMinutes: perTopicMins,
              phase: unitNum,
              tags: baseTags,
            ),
          );
        }

        units.add(PaceUnit(id: 'unit-$trackId-s$sIdx-u$uIdx', name: unitName, topics: topics));
      }

      subjects.add(
        PaceSubject(
          id: 'sub-$trackId-s$sIdx',
          name: fullName,
          units: units,
          examDate: examDate,
          paperCode: paperCode,
          category: category,
        ),
      );
    }

    if (subjects.isEmpty) {
      throw ImportValidationException('No valid subjects found inside "subjects".');
    }

    final defaultTitle = [if (program.isNotEmpty) program, if (semester.isNotEmpty) semester].join(' · ');
    final title = (customTrackTitle != null && customTrackTitle.trim().isNotEmpty)
        ? customTrackTitle.trim()
        : (defaultTitle.isNotEmpty ? defaultTitle : 'University Syllabus');
    final totalTopics = subjects.fold<int>(0, (s, sub) => s + sub.units.fold<int>(0, (u, un) => u + un.topics.length));

    final track = PaceTrack(
      id: trackId,
      title: title,
      description: (customTrackDescription != null && customTrackDescription.trim().isNotEmpty)
          ? customTrackDescription.trim()
          : [
              if (university.isNotEmpty) university,
              '${subjects.length} subjects · $totalTopics topics',
            ].join(' · '),
      stages: (customStages != null && customStages.isNotEmpty)
          ? customStages
          : const [
              StageDef(key: 'V', label: 'Read / Lecture', shortLabel: 'L'),
              StageDef(key: 'R', label: 'Notes / Revise', shortLabel: 'R'),
              StageDef(key: 'Q', label: 'PYQ / Practice', shortLabel: 'Q'),
            ],
      subjects: subjects,
    );

    final systemRules = _buildAutoSystems(trackId: trackId, subjects: subjects);
    // Also create one helpful exam prep reminder task per subject with an exam_date!
    final autoTodos = <PaceTodo>[];
    for (final sub in subjects) {
      if (sub.examDate != null && sub.examDate!.isNotEmpty) {
        final firstTopic = sub.units.isNotEmpty && sub.units.first.topics.isNotEmpty
            ? sub.units.first.topics.first
            : null;
        autoTodos.add(
          PaceTodo(
            id: 'todo-exam-$trackId-${_slug(sub.paperCode ?? sub.name)}',
            title: 'Final revision: ${sub.name}',
            topicId: firstTopic?.id,
            stageKey: track.stages.first.key,
            dueDate: sub.examDate,
            dueTime: '09:00',
            reminderOffsetMins: 1440,
            ringAlarm: true,
            priority: PacePriority.high,
          ),
        );
      }
    }

    return ImportPreview(
      todos: autoTodos,
      tracks: [track],
      systemRules: systemRules,
      completedStages: const {},
      warnings: warnings,
      sourceLabel:
          'University Syllabus JSON (${subjects.length} subjects, $totalTopics topics, ${systemRules.length} auto-systems, ${autoTodos.length} exam reminders)',
    );
  }

  static String _shortCategory(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    final m = RegExp(r'\(([^)]+)\)').firstMatch(raw);
    if (m != null) return m.group(1)!.trim();
    return raw.split(' ').first.trim();
  }

  static ImportPreview _parseCsv(
    String raw, {
    String? customTrackTitle,
    String? customTrackDescription,
    List<StageDef>? customStages,
  }) {
    final lines = const LineSplitter()
        .convert(raw)
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.length < 2) {
      throw ImportValidationException('CSV must contain a header row and at least one data row.');
    }
    final headers = _splitCsvLine(lines.first).map((h) => h.trim().toLowerCase()).toList();
    final isSyllabusCsv = headers.contains('topic') ||
        headers.contains('subject') ||
        headers.contains('group') ||
        headers.contains('unit');

    if (isSyllabusCsv && !headers.contains('title')) {
      final rows = <Map<String, dynamic>>[];
      for (var i = 1; i < lines.length; i++) {
        final cols = _splitCsvLine(lines[i]);
        final row = <String, dynamic>{};
        for (var c = 0; c < headers.length && c < cols.length; c++) {
          row[headers[c]] = cols[c].trim();
        }
        rows.add(row);
      }
      return _parseFlatSyllabusList(
        rows,
        customTrackTitle: customTrackTitle,
        customTrackDescription: customTrackDescription,
        customStages: customStages,
        sourceTypeLabel: 'Syllabus CSV',
      );
    }

    final titleIdx = headers.indexOf('title');
    if (titleIdx == -1) {
      throw ImportValidationException(
        'CSV header must contain either "topic" (for syllabus: subject,unit,topic,minutes,tags,examDate) or "title" (for tasks).',
      );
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
      tracks: const [],
      systemRules: const [],
      completedStages: const {},
      warnings: warnings,
      sourceLabel: 'CSV tasks import',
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
