import 'dart:convert';

enum AppAuthMode { unset, offline, signedIn }

enum PacePriority { low, medium, high }

class PaceUser {
  PaceUser({
    required this.email,
    required this.name,
    this.phone,
    this.avatarUrl,
    this.role = 'USER',
  });

  final String email;
  final String name;
  final String? phone;
  final String? avatarUrl;
  final String role;

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return 'U';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Map<String, dynamic> toJson() => {
        'email': email,
        'name': name,
        'phone': phone,
        'avatarUrl': avatarUrl,
        'role': role,
      };

  factory PaceUser.fromJson(Map<String, dynamic> j) => PaceUser(
        email: (j['email'] ?? '') as String,
        name: (j['name'] ?? 'Learner') as String,
        phone: j['phone'] as String?,
        avatarUrl: j['avatarUrl'] as String?,
        role: (j['role'] ?? 'USER') as String,
      );
}

class PaceTodo {
  PaceTodo({
    required this.id,
    required this.title,
    this.topicId,
    this.stageKey,
    this.dueDate,
    this.dueTime,
    this.reminderOffsetMins,
    this.ringAlarm = false,
    this.priority = PacePriority.medium,
    this.completed = false,
    this.snoozeUntilMs,
  });

  final String id;
  String title;
  String? topicId;
  String? stageKey;
  String? dueDate;
  String? dueTime;
  int? reminderOffsetMins;
  bool ringAlarm;
  PacePriority priority;
  bool completed;
  int? snoozeUntilMs;

  DateTime? get dueDateTime {
    if (dueDate == null || dueDate!.isEmpty) return null;
    final date = DateTime.tryParse(dueDate!);
    if (date == null) return null;
    int hour = 9;
    int minute = 0;
    if (dueTime != null && dueTime!.contains(':')) {
      final parts = dueTime!.split(':');
      hour = int.tryParse(parts[0]) ?? 9;
      minute = int.tryParse(parts[1]) ?? 0;
    }
    return DateTime(date.year, date.month, date.day, hour.clamp(0, 23), minute.clamp(0, 59));
  }

  /// Exact timestamp when the reminder/notification should trigger.
  DateTime? get triggerDateTime {
    if (completed) return null;
    if (snoozeUntilMs != null) {
      return DateTime.fromMillisecondsSinceEpoch(snoozeUntilMs!);
    }
    if (reminderOffsetMins == null) return null;
    final due = dueDateTime;
    if (due == null) return null;
    return due.subtract(Duration(minutes: reminderOffsetMins!));
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'topicId': topicId,
        'stageKey': stageKey,
        'dueDate': dueDate,
        'dueTime': dueTime,
        'reminderOffsetMins': reminderOffsetMins,
        'ringAlarm': ringAlarm,
        'priority': priority.name,
        'completed': completed,
        if (snoozeUntilMs != null) 'snoozeUntilMs': snoozeUntilMs,
      };

  factory PaceTodo.fromJson(Map<String, dynamic> j) => PaceTodo(
        id: j['id'] as String,
        title: j['title'] as String,
        topicId: j['topicId'] as String?,
        stageKey: j['stageKey'] as String?,
        dueDate: j['dueDate'] as String?,
        dueTime: j['dueTime'] as String?,
        reminderOffsetMins: j['reminderOffsetMins'] as int?,
        ringAlarm: (j['ringAlarm'] ?? false) as bool,
        priority: PacePriority.values.firstWhere(
          (p) => p.name == (j['priority'] ?? 'medium').toString().toLowerCase(),
          orElse: () => PacePriority.medium,
        ),
        completed: (j['completed'] ?? false) as bool || j['completedAt'] != null,
        snoozeUntilMs: (j['snoozeUntilMs'] as num?)?.toInt(),
      );
}

class StageDef {
  const StageDef({required this.key, required this.label, required this.shortLabel});
  final String key;
  final String label;
  final String shortLabel;

  Map<String, dynamic> toJson() => {'key': key, 'label': label, 'shortLabel': shortLabel};

  factory StageDef.fromJson(Map<String, dynamic> j) => StageDef(
        key: (j['key'] ?? 'D') as String,
        label: (j['label'] ?? 'Done') as String,
        shortLabel: (j['shortLabel'] ?? j['key'] ?? 'D') as String,
      );
}

class PaceTopic {
  PaceTopic({
    required this.id,
    required this.title,
    required this.estMinutes,
    required this.phase,
    required this.tags,
  });

  final String id;
  final String title;
  final int estMinutes;
  final int phase;
  final List<String> tags;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'estMinutes': estMinutes,
        'phase': phase,
        'tags': tags,
      };

  factory PaceTopic.fromJson(Map<String, dynamic> j) => PaceTopic(
        id: (j['id'] ?? '') as String,
        title: (j['title'] ?? '') as String,
        estMinutes: (j['estMinutes'] as num?)?.toInt() ?? 30,
        phase: (j['phase'] as num?)?.toInt() ?? 1,
        tags: ((j['tags'] as List<dynamic>?) ?? const []).map((e) => e.toString()).toList(),
      );
}

class PaceUnit {
  PaceUnit({required this.id, required this.name, required this.topics});
  final String id;
  final String name;
  final List<PaceTopic> topics;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'topics': topics.map((t) => t.toJson()).toList(),
      };

  factory PaceUnit.fromJson(Map<String, dynamic> j) => PaceUnit(
        id: (j['id'] ?? '') as String,
        name: (j['name'] ?? '') as String,
        topics: ((j['topics'] as List<dynamic>?) ?? const [])
            .map((e) => PaceTopic.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class PaceSubject {
  PaceSubject({
    required this.id,
    required this.name,
    required this.units,
    this.examDate,
    this.paperCode,
    this.category,
  });

  final String id;
  final String name;
  final List<PaceUnit> units;
  final String? examDate;
  final String? paperCode;
  final String? category;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (examDate != null) 'examDate': examDate,
        if (paperCode != null) 'paperCode': paperCode,
        if (category != null) 'category': category,
        'units': units.map((u) => u.toJson()).toList(),
      };

  factory PaceSubject.fromJson(Map<String, dynamic> j) => PaceSubject(
        id: (j['id'] ?? '') as String,
        name: (j['name'] ?? '') as String,
        examDate: j['examDate'] as String?,
        paperCode: j['paperCode'] as String?,
        category: j['category'] as String?,
        units: ((j['units'] as List<dynamic>?) ?? const [])
            .map((e) => PaceUnit.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class PaceTrack {
  PaceTrack({
    required this.id,
    required this.title,
    required this.description,
    required this.stages,
    required this.subjects,
    this.weightByTime = true,
  });

  final String id;
  final String title;
  final String description;
  final List<StageDef> stages;
  final List<PaceSubject> subjects;
  bool weightByTime;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'weightByTime': weightByTime,
        'stages': stages.map((s) => s.toJson()).toList(),
        'subjects': subjects.map((s) => s.toJson()).toList(),
      };

  factory PaceTrack.fromJson(Map<String, dynamic> j) => PaceTrack(
        id: (j['id'] ?? '') as String,
        title: (j['title'] ?? 'Track') as String,
        description: (j['description'] ?? '') as String,
        weightByTime: (j['weightByTime'] ?? true) as bool,
        stages: ((j['stages'] as List<dynamic>?) ?? const [])
            .map((e) => StageDef.fromJson(e as Map<String, dynamic>))
            .toList(),
        subjects: ((j['subjects'] as List<dynamic>?) ?? const [])
            .map((e) => PaceSubject.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class PaceSystemRule {
  const PaceSystemRule({
    required this.id,
    required this.trackId,
    required this.name,
    required this.phase,
    required this.tags,
    required this.keywords,
  });

  final String id;
  final String trackId;
  final String name;
  final int phase;
  final List<String> tags;
  final List<String> keywords;

  bool matchesTopic(PaceTopic topic, String unitName) {
    final lowerTopicTags = topic.tags.map((t) => t.toLowerCase()).toSet();
    if (tags.any((t) => lowerTopicTags.contains(t.toLowerCase()))) return true;
    final haystack = '${topic.title} $unitName';
    for (final kw in keywords) {
      final escaped = RegExp.escape(kw.trim());
      if (escaped.isNotEmpty && RegExp('\\b$escaped\\b', caseSensitive: false).hasMatch(haystack)) {
        return true;
      }
    }
    return false;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'trackId': trackId,
        'name': name,
        'phase': phase,
        'tags': tags,
        'keywords': keywords,
      };

  factory PaceSystemRule.fromJson(Map<String, dynamic> j) => PaceSystemRule(
        id: (j['id'] ?? '') as String,
        trackId: (j['trackId'] ?? '') as String,
        name: (j['name'] ?? '') as String,
        phase: (j['phase'] as num?)?.toInt() ?? 1,
        tags: ((j['tags'] as List<dynamic>?) ?? const []).map((e) => e.toString()).toList(),
        keywords: ((j['keywords'] as List<dynamic>?) ?? const []).map((e) => e.toString()).toList(),
      );
}

class NotificationSettings {
  NotificationSettings({
    this.masterEnabled = true,
    this.ringTone = 'classic',
    this.repeatUntilDismissed = true,
    this.vibrate = true,
    this.taskReminders = true,
    this.morningPlan = true,
    this.overdueAlerts = true,
    this.syllabusNudge = true,
    this.focusTimerDone = true,
    this.eveningCheckIn = true,
  });

  bool masterEnabled;
  String ringTone;
  bool repeatUntilDismissed;
  bool vibrate;
  bool taskReminders;
  bool morningPlan;
  bool overdueAlerts;
  bool syllabusNudge;
  bool focusTimerDone;
  bool eveningCheckIn;

  String toJsonString() => jsonEncode({
        'masterEnabled': masterEnabled,
        'ringTone': ringTone,
        'repeatUntilDismissed': repeatUntilDismissed,
        'vibrate': vibrate,
        'taskReminders': taskReminders,
        'morningPlan': morningPlan,
        'overdueAlerts': overdueAlerts,
        'syllabusNudge': syllabusNudge,
        'focusTimerDone': focusTimerDone,
        'eveningCheckIn': eveningCheckIn,
      });

  factory NotificationSettings.fromJsonString(String raw) {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    return NotificationSettings(
      masterEnabled: (j['masterEnabled'] ?? true) as bool,
      ringTone: (j['ringTone'] ?? 'classic') as String,
      repeatUntilDismissed: (j['repeatUntilDismissed'] ?? true) as bool,
      vibrate: (j['vibrate'] ?? true) as bool,
      taskReminders: (j['taskReminders'] ?? true) as bool,
      morningPlan: (j['morningPlan'] ?? true) as bool,
      overdueAlerts: (j['overdueAlerts'] ?? true) as bool,
      syllabusNudge: (j['syllabusNudge'] ?? true) as bool,
      focusTimerDone: (j['focusTimerDone'] ?? true) as bool,
      eveningCheckIn: (j['eveningCheckIn'] ?? true) as bool,
    );
  }
}

const reminderOffsetLabels = <int?, String>{
  null: 'No reminder',
  0: 'At exact due time',
  2: '2 min before',
  5: '5 min before',
  10: '10 min before',
  15: '15 min before',
  30: '30 min before',
  60: '1 hour before',
  120: '2 hours before',
  1440: '1 day before',
};

String formatReminderOffset(int? mins) {
  if (mins == null) return 'No reminder';
  final preset = reminderOffsetLabels[mins];
  if (preset != null) return preset;
  if (mins % 1440 == 0) {
    final d = mins ~/ 1440;
    return '$d day${d == 1 ? '' : 's'} before';
  }
  if (mins % 60 == 0) {
    final h = mins ~/ 60;
    return '$h hour${h == 1 ? '' : 's'} before';
  }
  if (mins > 60) {
    final h = mins ~/ 60;
    final m = mins % 60;
    return '${h}h ${m}m before';
  }
  return '$mins min before';
}
