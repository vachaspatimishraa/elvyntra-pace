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

    // If imported JSON had no explicit category tags (e.g. MBBS 19-subject JSON), auto-group recurring unit themes!
    if (rules.isEmpty) {
      final unitHits = <String, Set<String>>{};
      final allSubUnitNames = subjects
          .expand((s) => s.units.map((u) => (sub: s.name, unit: u.name.trim())))
          .toList();
      const skipGeneric = {'videos', 'general', 'miscellaneous', 'unit 1', 'introduction', 'overview', 'basics'};
      for (final entry in allSubUnitNames) {
        final norm = entry.unit
            .replaceAll(RegExp(r'\s*-\s*(videos|e\d+)$', caseSensitive: false), '')
            .replaceAll(RegExp(r'^unit\s*\d+\s*[:\-]\s*', caseSensitive: false), '')
            .replaceAll(RegExp(r'^the\s+', caseSensitive: false), '')
            .trim();
        if (norm.length < 4 || skipGeneric.contains(norm.toLowerCase())) continue;
        unitHits.putIfAbsent(norm, () => <String>{}).add(entry.sub);
      }
      final recurring = unitHits.entries.where((e) => e.value.length >= 2).toList()
        ..sort((a, b) => b.value.length.compareTo(a.value.length));
      var rIdx = 1;
      for (final entry in recurring.take(14)) {
        final coreWord = entry.key.split(RegExp(r'\s+')).firstWhere(
              (w) => w.length >= 4 && !{'the', 'and', 'with', 'system', 'general', 'basic', 'basics'}.contains(w.toLowerCase()),
              orElse: () => entry.key,
            );
        rules.add(
          PaceSystemRule(
            id: 'sys-$trackId-${_slug(entry.key)}',
            trackId: trackId,
            name: entry.key,
            phase: rIdx <= 5 ? 1 : (rIdx <= 10 ? 2 : 3),
            tags: const [],
            keywords: [coreWord.toLowerCase()],
          ),
        );
        rIdx++;
      }
    }
    return rules;
  }

  /// Parses flexible duration strings: `"1h 11m (71 min)"` -> 71, `"53m"` -> 53, `"7h"` -> 420, `45` -> 45.
  static int? _parseDurationMinutes(dynamic raw) {
    if (raw == null) return null;
    if (raw is num) return raw > 0 ? raw.round() : null;
    final s = raw.toString().trim();
    if (s.isEmpty) return null;
    final paren = RegExp(r'\((\d+(?:\.\d+)?)\s*min', caseSensitive: false).firstMatch(s);
    if (paren != null) return double.tryParse(paren.group(1)!)?.round();
    final hm = RegExp(r'(\d+)\s*h(?:ours?|rs?)?', caseSensitive: false).firstMatch(s);
    final mm = RegExp(r'(\d+)\s*m(?:in(?:utes?|s)?)?', caseSensitive: false).firstMatch(s);
    if (hm != null || mm != null) {
      final total = (hm != null ? int.parse(hm.group(1)!) * 60 : 0) + (mm != null ? int.parse(mm.group(1)!) : 0);
      return total > 0 ? total : null;
    }
    final numOnly = double.tryParse(s);
    return (numOnly != null && numOnly > 0) ? numOnly.round() : null;
  }

  /// Checks if a Map looks like a nested subject/module containing units or chapters or topics.
  static bool _hasNestedChildren(Map<String, dynamic> m) =>
      m['units'] is List || m['chapters'] is List || m['modules'] is List || m['lessons'] is List || m['topics'] is List || m['sections'] is List;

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
      throw ImportValidationException(
        'Invalid JSON syntax. Make sure you paste one complete JSON array [...] or object {...} at a time.',
      );
    }

    // LIST HANDLING: Auto-detect Nested Subject Array vs Flat Syllabus Array!
    if (decoded is List) {
      if (decoded.isEmpty) {
        throw ImportValidationException('JSON array is empty.');
      }
      final firstMap = decoded.whereType<Map<String, dynamic>>().firstOrNull;
      if (firstMap != null && _hasNestedChildren(firstMap) && firstMap['Topic'] == null && firstMap['topic'] == null) {
        return _parseNestedUniversitySyllabus(
          {'subjects': decoded},
          customTrackTitle: customTrackTitle,
          customTrackDescription: customTrackDescription,
          customStages: customStages,
        );
      }
      // List of plain strings -> single unit track
      if (decoded.every((e) => e is String)) {
        final rows = decoded
            .map((e) => <String, dynamic>{'Group': customTrackTitle?.isNotEmpty == true ? customTrackTitle : 'General', 'Unit': 'Unit 1', 'Topic': e.toString(), 'Minutes': 30})
            .toList();
        return _parseFlatSyllabusList(
          rows,
          customTrackTitle: customTrackTitle,
          customTrackDescription: customTrackDescription,
          customStages: customStages,
        );
      }
      return _parseFlatSyllabusList(
        decoded,
        customTrackTitle: customTrackTitle,
        customTrackDescription: customTrackDescription,
        customStages: customStages,
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw ImportValidationException(
        'JSON must be an object {...} or array [...] containing your syllabus or tasks.',
      );
    }

    // Standard Pace Backup JSON ({ tracks, systemRules, todos, completedStages })
    final isBackup = decoded['tracks'] is List || decoded['todos'] is List || decoded['completedStages'] is List;
    if (!isBackup) {
      // Nested wrapper under any common key: subjects, courses, modules, syllabus, data, items, chapters
      for (final key in ['subjects', 'courses', 'modules', 'syllabus', 'chapters', 'items', 'data']) {
        final v = decoded[key];
        if (v is List && v.isNotEmpty) {
          final first = v.whereType<Map<String, dynamic>>().firstOrNull;
          if (first != null && (_hasNestedChildren(first) || first['subject'] != null || first['subject_name'] != null || first['name'] != null || first['title'] != null)) {
            if (key == 'subjects' || _hasNestedChildren(first)) {
              return _parseNestedUniversitySyllabus(
                {...decoded, 'subjects': v},
                customTrackTitle: customTrackTitle,
                customTrackDescription: customTrackDescription,
                customStages: customStages,
              );
            }
            return _parseFlatSyllabusList(
              v,
              customTrackTitle: customTrackTitle,
              customTrackDescription: customTrackDescription,
              customStages: customStages,
            );
          }
          if (v.every((e) => e is String)) {
            return _parseNestedUniversitySyllabus(
              {
                'subjects': [
                  {
                    'subject': decoded['title'] ?? decoded['name'] ?? customTrackTitle ?? 'Imported Track',
                    'units': [
                      {'unit': key, 'topics': v}
                    ],
                  }
                ]
              },
              customTrackTitle: customTrackTitle,
              customTrackDescription: customTrackDescription,
              customStages: customStages,
            );
          }
        }
      }

      // Single subject object: { subject: "...", units: [...] }
      if (_hasNestedChildren(decoded)) {
        return _parseNestedUniversitySyllabus(
          {'subjects': [decoded]},
          customTrackTitle: customTrackTitle,
          customTrackDescription: customTrackDescription,
          customStages: customStages,
        );
      }

      // Generic map of { "Subject Name": ["Topic 1", "Topic 2"] } or { "Subject Name": { "Unit": [...] } }
      final genericSubjects = <Map<String, dynamic>>[];
      for (final entry in decoded.entries) {
        if (entry.value is List) {
          final list = entry.value as List<dynamic>;
          if (list.isNotEmpty && list.every((e) => e is String)) {
            genericSubjects.add({
              'subject': entry.key,
              'units': [
                {'unit': 'Unit 1', 'topics': list}
              ],
            });
          } else if (list.whereType<Map<String, dynamic>>().any(_hasNestedChildren)) {
            genericSubjects.add({'subject': entry.key, 'units': list});
          }
        } else if (entry.value is Map<String, dynamic>) {
          final subMap = entry.value as Map<String, dynamic>;
          final units = <Map<String, dynamic>>[];
          subMap.forEach((uName, uVal) {
            if (uVal is List) units.add({'unit': uName, 'topics': uVal});
          });
          if (units.isNotEmpty) genericSubjects.add({'subject': entry.key, 'units': units});
        }
      }
      if (genericSubjects.isNotEmpty) {
        return _parseNestedUniversitySyllabus(
          {'subjects': genericSubjects},
          customTrackTitle: customTrackTitle,
          customTrackDescription: customTrackDescription,
          customStages: customStages,
        );
      }
    }

    // FORMAT 3: Standard Pace Backup JSON ({ tracks, systemRules, todos, completedStages })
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
      final paperCode = (sObj['paper_code'] ?? sObj['paperCode'] ?? sObj['code'])?.toString().trim();
      final subjectName = (sObj['subject_name'] ?? sObj['subject'] ?? sObj['name'] ?? sObj['title'] ?? 'Subject ${sIdx + 1}').toString().trim();
      final fullName = (paperCode != null && paperCode.isNotEmpty) ? '$paperCode - $subjectName' : subjectName;
      final category = sObj['category']?.toString().trim();
      final shortCategory = _shortCategory(category);
      final examDate = (sObj['exam_date'] ?? sObj['examDate'])?.toString().trim();

      final rawUnits = (sObj['units'] ??
              sObj['chapters'] ??
              sObj['modules'] ??
              sObj['sections'] ??
              sObj['lessons'] ??
              (sObj['topics'] is List ? [sObj] : const [])) as List<dynamic>;
      final units = <PaceUnit>[];

      for (var uIdx = 0; uIdx < rawUnits.length; uIdx++) {
        final uObj = rawUnits[uIdx];
        if (uObj is! Map<String, dynamic>) continue;
        final unitNum = (uObj['unit_number'] as num?)?.toInt() ?? (uIdx + 1);
        final rawChapterTitle = (uObj['chapter_title'] ?? uObj['unit'] ?? uObj['name'] ?? uObj['title'] ?? 'Unit $unitNum').toString().trim();
        final unitName = RegExp(r'^unit\s*\d+', caseSensitive: false).hasMatch(rawChapterTitle) ||
                uObj['unit_number'] == null
            ? rawChapterTitle
            : 'Unit $unitNum: $rawChapterTitle';
        final unitTotalMins = _parseDurationMinutes(uObj['duration'] ?? uObj['minutes'] ?? uObj['totalMinutes']) ??
            (((uObj['lecture_hours'] as num?)?.toDouble() ?? 0) > 0
                ? (((uObj['lecture_hours'] as num).toDouble()) * 60).round()
                : null);
        final rawTopics = (uObj['topics'] ?? uObj['chapters'] ?? uObj['lessons'] ?? uObj['items'] ?? const []) as List<dynamic>;

        final expanded = <({String title, int? mins})>[];
        for (final tObj in rawTopics) {
          if (tObj is String && tObj.trim().isNotEmpty) {
            expanded.add((title: tObj.trim(), mins: null));
          } else if (tObj is Map<String, dynamic>) {
            final groupTitle = (tObj['topic'] ?? tObj['title'] ?? tObj['name'] ?? '').toString().trim();
            final explicitMins = _parseDurationMinutes(tObj['duration'] ?? tObj['minutes'] ?? tObj['estMinutes']);
            final subs = (tObj['subtopics'] as List<dynamic>?) ?? const [];
            if (subs.isEmpty && groupTitle.isNotEmpty) {
              expanded.add((title: groupTitle, mins: explicitMins));
            } else {
              for (final sub in subs) {
                final subStr = sub.toString().trim();
                if (subStr.isNotEmpty) {
                  expanded.add((
                    title: groupTitle.isNotEmpty ? '$groupTitle - $subStr' : subStr,
                    mins: explicitMins,
                  ));
                }
              }
            }
          }
        }

        final fallbackPerTopicMins = expanded.isEmpty
            ? 30
            : unitTotalMins != null
                ? (unitTotalMins / expanded.length).round().clamp(5, 240)
                : 35;
        final baseTags = <String>[
          if (shortCategory.isNotEmpty) shortCategory,
          if (paperCode != null && paperCode.isNotEmpty) paperCode,
          if (examDate != null && examDate.isNotEmpty) 'Exam-$examDate',
          if (uObj['unit_number'] != null) 'Unit-$unitNum',
        ];

        final topics = <PaceTopic>[];
        for (var tIdx = 0; tIdx < expanded.length; tIdx++) {
          topics.add(
            PaceTopic(
              id: 'top-$trackId-s$sIdx-u$uIdx-t$tIdx',
              title: expanded[tIdx].title,
              estMinutes: expanded[tIdx].mins ?? fallbackPerTopicMins,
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
