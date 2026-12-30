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
      );
}

class StageDef {
  const StageDef({required this.key, required this.label, required this.shortLabel});
  final String key;
  final String label;
  final String shortLabel;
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
}

class PaceUnit {
  PaceUnit({required this.id, required this.name, required this.topics});
  final String id;
  final String name;
  final List<PaceTopic> topics;
}

class PaceSubject {
  PaceSubject({required this.id, required this.name, required this.units});
  final String id;
  final String name;
  final List<PaceUnit> units;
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
    if (topic.tags.any((t) => tags.contains(t))) return true;
    final haystack = '${topic.title} $unitName';
    for (final kw in keywords) {
      final escaped = RegExp.escape(kw.trim());
      if (escaped.isNotEmpty && RegExp('\\b$escaped\\b', caseSensitive: false).hasMatch(haystack)) {
        return true;
      }
    }
    return false;
  }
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
  0: 'At due time',
  5: '5 min before',
  15: '15 min before',
  30: '30 min before',
  60: '1 hour before',
  1440: '1 day before',
};
