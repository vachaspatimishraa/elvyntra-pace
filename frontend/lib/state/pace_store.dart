import 'dart:convert';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/env.dart';
import '../models/models.dart';
import '../services/api_client.dart';

class PaceStore extends ChangeNotifier {
  PaceStore({PaceApiClient? api}) : api = api ?? PaceApiClient();

  final PaceApiClient api;
  SharedPreferences? _prefs;

  AppAuthMode authMode = AppAuthMode.unset;
  ThemeMode themeMode = ThemeMode.system;
  PaceUser? currentUser;
  String? accessToken;
  int activeTab = 0;
  String searchQuery = '';

  // App Lock
  bool appLockEnabled = false;
  bool biometricEnabled = false;
  bool isLocked = false;
  String? lockPin;

  // Notifications & Ring
  NotificationSettings notifications = NotificationSettings();

  // Tracks, UUID-keyed Stage Progress, Systems & To-Dos
  late List<PaceTrack> tracks = _seedTracks();
  String activeTrackId = 'trk-exam-prep';
  late List<PaceSystemRule> systemRules = _seedSystemRules();
  final Set<String> completedStages = {'top-ecg-1::V'};
  late List<PaceTodo> todos = _seedTodos();
  PaceTodo? _lastDeleted;

  PaceTrack get activeTrack =>
      tracks.firstWhere((t) => t.id == activeTrackId, orElse: () => tracks.first);

  bool get isAdmin {
    final role = currentUser?.role ?? 'USER';
    return role == 'EDITOR' || role == 'ADMIN' || role == 'SUPER_ADMIN';
  }

  String get ringToneLabel {
    switch (notifications.ringTone) {
      case 'chime':
        return 'GENTLE CHIME';
      case 'pulse':
        return 'PULSE TONE';
      case 'silent':
        return 'SILENT / VIBRATE';
      default:
        return 'CLASSIC RING';
    }
  }

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    final savedTheme = _prefs!.getString('pace_theme');
    if (savedTheme == 'light') themeMode = ThemeMode.light;
    if (savedTheme == 'dark') themeMode = ThemeMode.dark;

    final savedMode = _prefs!.getString('pace_auth_mode');
    if (savedMode == 'offline') authMode = AppAuthMode.offline;
    if (savedMode == 'signedIn') authMode = AppAuthMode.signedIn;

    final userRaw = _prefs!.getString('pace_user');
    if (userRaw != null) {
      currentUser = PaceUser.fromJson(jsonDecode(userRaw) as Map<String, dynamic>);
    }
    accessToken = _prefs!.getString('pace_token');
    api.accessToken = accessToken;

    final todosRaw = _prefs!.getString('pace_todos');
    if (todosRaw != null) {
      final list = jsonDecode(todosRaw) as List<dynamic>;
      todos = list.map((e) => PaceTodo.fromJson(e as Map<String, dynamic>)).toList();
    }

    final stagesRaw = _prefs!.getStringList('pace_stages');
    if (stagesRaw != null) {
      completedStages
        ..clear()
        ..addAll(stagesRaw);
    }

    final notifRaw = _prefs!.getString('pace_notifications');
    if (notifRaw != null) {
      notifications = NotificationSettings.fromJsonString(notifRaw);
    }

    appLockEnabled = _prefs!.getBool('pace_lock_enabled') ?? false;
    biometricEnabled = _prefs!.getBool('pace_bio_enabled') ?? false;
    lockPin = _prefs!.getString('pace_lock_pin');
    if (appLockEnabled && lockPin != null) isLocked = true;

    notifyListeners();
  }

  Future<void> _persist() async {
    final p = _prefs;
    if (p == null) return;
    await p.setString('pace_theme', themeMode.name);
    await p.setString('pace_auth_mode', authMode.name);
    if (currentUser != null) {
      await p.setString('pace_user', jsonEncode(currentUser!.toJson()));
    } else {
      await p.remove('pace_user');
    }
    if (accessToken != null) {
      await p.setString('pace_token', accessToken!);
    } else {
      await p.remove('pace_token');
    }
    await p.setString('pace_todos', jsonEncode(todos.map((t) => t.toJson()).toList()));
    await p.setStringList('pace_stages', completedStages.toList());
    await p.setString('pace_notifications', notifications.toJsonString());
    await p.setBool('pace_lock_enabled', appLockEnabled);
    await p.setBool('pace_bio_enabled', biometricEnabled);
    if (lockPin != null) await p.setString('pace_lock_pin', lockPin!);
  }

  void setTab(int index) {
    activeTab = index;
    notifyListeners();
  }

  void setSearch(String q) {
    searchQuery = q;
    notifyListeners();
  }

  void setThemeMode(ThemeMode mode) {
    themeMode = mode;
    _persist();
    notifyListeners();
  }

  void continueOffline() {
    authMode = AppAuthMode.offline;
    currentUser = PaceUser(email: '', name: 'Offline Learner');
    accessToken = null;
    api.accessToken = null;
    _persist();
    notifyListeners();
  }

  /// Email-only login (tries live API, gracefully explains server errors).
  Future<void> signInWithEmail(String email, String password) async {
    final res = await api.post('/v1/auth/login', {
      'email': email.trim(),
      'password': password,
    });
    accessToken = res['accessToken'] as String;
    api.accessToken = accessToken;
    currentUser = PaceUser.fromJson(res['user'] as Map<String, dynamic>);
    authMode = AppAuthMode.signedIn;
    await _persist();
    notifyListeners();
  }

  bool _googleInitialized = false;

  bool get isGoogleNativeConfigured =>
      PaceEnv.googleWebClientId.isNotEmpty || PaceEnv.googleIosClientId.isNotEmpty;

  /// Launches the phone's real native Google account picker (matching fintrack's google_sign_in ^7.2.0 flow),
  /// fetches verified Google ID token + name/email/avatar, and exchanges it with `POST /v1/auth/google`.
  Future<void> signInWithNativeGoogle() async {
    if (!isGoogleNativeConfigured) {
      throw PaceApiException(
        'Native Google picker needs GOOGLE_WEB_CLIENT_ID for com.elvyntra.elvyntra_pace. Pass --dart-define=GOOGLE_WEB_CLIENT_ID=<your-web-client-id> at build time.',
      );
    }
    if (!_googleInitialized) {
      await GoogleSignIn.instance.initialize(
        clientId: PaceEnv.googleIosClientId.isEmpty ? null : PaceEnv.googleIosClientId,
        serverClientId: PaceEnv.googleWebClientId.isEmpty ? null : PaceEnv.googleWebClientId,
      );
      _googleInitialized = true;
    }
    final googleUser = await GoogleSignIn.instance.authenticate();
    final idToken = googleUser.authentication.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw PaceApiException('Google did not return an ID token. Check GOOGLE_WEB_CLIENT_ID and SHA-1 fingerprint.');
    }
    final res = await api.post('/v1/auth/google', {
      'idToken': idToken,
      'email': googleUser.email,
      if (googleUser.displayName != null) 'name': googleUser.displayName!,
      if (googleUser.photoUrl != null) 'avatarUrl': googleUser.photoUrl!,
    });
    accessToken = res['accessToken'] as String;
    api.accessToken = accessToken;
    currentUser = PaceUser.fromJson(res['user'] as Map<String, dynamic>);
    authMode = AppAuthMode.signedIn;
    await _persist();
    notifyListeners();
  }

  Future<void> signInWithGoogle({
    required String email,
    required String name,
    String? avatarUrl,
  }) async {
    final res = await api.post('/v1/auth/google', {
      'email': email.trim(),
      'name': name.trim(),
      if (avatarUrl != null && avatarUrl.isNotEmpty) 'avatarUrl': avatarUrl,
    });
    accessToken = res['accessToken'] as String;
    api.accessToken = accessToken;
    currentUser = PaceUser.fromJson(res['user'] as Map<String, dynamic>);
    authMode = AppAuthMode.signedIn;
    await _persist();
    notifyListeners();
  }

  Future<void> registerWithEmail({
    required String name,
    required String email,
    String? phone,
    required String password,
  }) async {
    final res = await api.post('/v1/auth/register', {
      'name': name.trim(),
      'email': email.trim(),
      if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
      'password': password,
    });
    accessToken = res['accessToken'] as String;
    api.accessToken = accessToken;
    currentUser = PaceUser.fromJson(res['user'] as Map<String, dynamic>);
    authMode = AppAuthMode.signedIn;
    await _persist();
    notifyListeners();
  }

  void signInDemoLocal() {
    authMode = AppAuthMode.signedIn;
    currentUser = PaceUser(
      email: 'mrityunjay@elvyntra.com',
      name: 'Mrityunjay',
      role: 'SUPER_ADMIN',
    );
    _persist();
    notifyListeners();
  }

  void logout() {
    authMode = AppAuthMode.unset;
    currentUser = null;
    accessToken = null;
    api.accessToken = null;
    activeTab = 0;
    _persist();
    notifyListeners();
  }

  // App Lock
  void configureAppLock({required bool enabled, String? pin, bool? biometric}) {
    appLockEnabled = enabled;
    if (pin != null && pin.length == 4) lockPin = pin;
    if (biometric != null) biometricEnabled = biometric;
    if (!enabled) isLocked = false;
    _persist();
    notifyListeners();
  }

  void lockNow() {
    if (appLockEnabled && lockPin != null) {
      isLocked = true;
      notifyListeners();
    }
  }

  bool unlockWithPin(String pin) {
    if (pin == lockPin) {
      isLocked = false;
      notifyListeners();
      return true;
    }
    return false;
  }

  // Notifications
  void updateNotifications(void Function(NotificationSettings n) mutate) {
    mutate(notifications);
    _persist();
    notifyListeners();
  }

  // To-Do CRUD + Undo
  void addTodo(PaceTodo todo) {
    todos.insert(0, todo);
    _persist();
    notifyListeners();
  }

  void updateTodo(PaceTodo updated) {
    final idx = todos.indexWhere((t) => t.id == updated.id);
    if (idx == -1) return;
    todos[idx] = updated;
    _persist();
    notifyListeners();
  }

  void applyImport({
    required List<PaceTodo> importedTodos,
    required Set<String> importedStages,
    required bool replace,
  }) {
    if (replace) {
      todos = List<PaceTodo>.from(importedTodos);
      completedStages
        ..clear()
        ..addAll(importedStages);
    } else {
      final existingIds = todos.map((t) => t.id).toSet();
      for (final t in importedTodos) {
        if (!existingIds.contains(t.id)) todos.insert(0, t);
      }
      completedStages.addAll(importedStages);
    }
    _persist();
    notifyListeners();
  }

  void addTrack(PaceTrack track) {
    tracks.add(track);
    activeTrackId = track.id;
    notifyListeners();
  }

  void addSystemRule(PaceSystemRule rule) {
    systemRules.add(rule);
    notifyListeners();
  }

  Future<String?> requestOtp({required String target, required String purpose}) async {
    final res = await api.post('/v1/auth/otp/request', {
      'target': target.trim(),
      'purpose': purpose,
    });
    return res['devOtp'] as String?;
  }

  Future<void> resetPasswordWithOtp({
    required String email,
    required String otp,
    required String newPassword,
  }) async {
    await api.post('/v1/auth/otp/verify-reset', {
      'email': email.trim(),
      'otp': otp.trim(),
      'newPassword': newPassword,
    });
  }

  Future<void> updateProfile({
    String? name,
    String? email,
    String? phone,
    String? otp,
  }) async {
    if (authMode != AppAuthMode.signedIn) {
      currentUser = PaceUser(
        email: email ?? currentUser?.email ?? '',
        name: name ?? currentUser?.name ?? 'Offline Learner',
        phone: phone ?? currentUser?.phone,
        avatarUrl: currentUser?.avatarUrl,
        role: currentUser?.role ?? 'USER',
      );
      await _persist();
      notifyListeners();
      return;
    }
    final res = await api.patch('/v1/me', {
      if (name != null) 'name': name.trim(),
      if (email != null) 'email': email.trim(),
      if (phone != null) 'phone': phone.trim(),
      if (otp != null) 'otp': otp.trim(),
    });
    currentUser = PaceUser.fromJson(res['user'] as Map<String, dynamic>);
    await _persist();
    notifyListeners();
  }

  Future<void> submitBugReport({
    required String type,
    required String summary,
    required String details,
  }) async {
    await api.post('/v1/support/bugs', {
      'type': type,
      'summary': summary.trim(),
      'details': details.trim(),
      'deviceInfo': 'Flutter Web/App v1.0.0',
    });
  }

  void toggleTodo(String id) {
    final idx = todos.indexWhere((t) => t.id == id);
    if (idx == -1) return;
    todos[idx].completed = !todos[idx].completed;
    _persist();
    notifyListeners();
  }

  void deleteTodo(String id) {
    final idx = todos.indexWhere((t) => t.id == id);
    if (idx == -1) return;
    _lastDeleted = todos.removeAt(idx);
    _persist();
    notifyListeners();
  }

  void undoDeleteTodo() {
    if (_lastDeleted == null) return;
    todos.insert(0, _lastDeleted!);
    _lastDeleted = null;
    _persist();
    notifyListeners();
  }

  // Syllabus & Stage Progress (UUID-keyed!)
  void setActiveTrack(String trackId) {
    activeTrackId = trackId;
    notifyListeners();
  }

  void toggleWeightMode() {
    activeTrack.weightByTime = !activeTrack.weightByTime;
    notifyListeners();
  }

  bool isStageDone(String topicId, String stageKey) =>
      completedStages.contains('$topicId::$stageKey');

  void toggleStage(String topicId, String stageKey) {
    final key = '$topicId::$stageKey';
    if (completedStages.contains(key)) {
      completedStages.remove(key);
    } else {
      completedStages.add(key);
    }
    _persist();
    notifyListeners();
  }

  PaceTodo queueNextStage(PaceTopic topic) {
    final track = activeTrack;
    final nextStage = track.stages.firstWhere(
      (s) => !isStageDone(topic.id, s.key),
      orElse: () => track.stages.first,
    );
    final todo = PaceTodo(
      id: 'todo-${DateTime.now().microsecondsSinceEpoch}',
      title: '${topic.title} — ${nextStage.label}',
      topicId: topic.id,
      stageKey: nextStage.key,
      dueDate: DateTime.now().toIso8601String().substring(0, 10),
      dueTime: '18:00',
      reminderOffsetMins: 15,
      ringAlarm: true,
      priority: PacePriority.medium,
    );
    addTodo(todo);
    return todo;
  }

  double trackProgressPercent(PaceTrack track) {
    num done = 0;
    num total = 0;
    for (final s in track.subjects) {
      for (final u in s.units) {
        for (final t in u.topics) {
          final w = track.weightByTime ? t.estMinutes : 1;
          for (final st in track.stages) {
            total += w;
            if (isStageDone(t.id, st.key)) done += w;
          }
        }
      }
    }
    return total == 0 ? 0 : (done / total) * 100;
  }

  String exportBackupJson() => jsonEncode({
        'schemaVersion': 1,
        'app': 'Elvyntra Pace',
        'exportedAt': DateTime.now().toIso8601String(),
        'completedStages': completedStages.toList(),
        'todos': todos.map((t) => t.toJson()).toList(),
      });

  static List<PaceTrack> _seedTracks() => [
        PaceTrack(
          id: 'trk-exam-prep',
          title: 'Exam Prep',
          description: 'Core university & competitive syllabus with Video / Revision / Practice.',
          stages: const [
            StageDef(key: 'V', label: 'Video', shortLabel: 'V'),
            StageDef(key: 'R', label: 'Revision', shortLabel: 'R'),
            StageDef(key: 'Q', label: 'Practice', shortLabel: 'Q'),
          ],
          subjects: [
            PaceSubject(
              id: 'sub-phys',
              name: 'Physiology',
              units: [
                PaceUnit(
                  id: 'u-cardio',
                  name: 'Cardiovascular',
                  topics: [
                    PaceTopic(id: 'top-ecg-1', title: 'Introduction', estMinutes: 25, phase: 1, tags: ['cardio', 'core']),
                    PaceTopic(id: 'top-ecg-2', title: 'ECG Fundamentals', estMinutes: 45, phase: 1, tags: ['cardio', 'high-yield']),
                  ],
                ),
              ],
            ),
            PaceSubject(
              id: 'sub-anat',
              name: 'Anatomy',
              units: [
                PaceUnit(
                  id: 'u-neuro',
                  name: 'Neuroanatomy',
                  topics: [
                    PaceTopic(id: 'top-neuro-1', title: 'Introduction', estMinutes: 30, phase: 2, tags: ['neuro', 'core']),
                    PaceTopic(id: 'top-neuro-2', title: 'Cranial Nerves', estMinutes: 50, phase: 2, tags: ['neuro', 'high-yield']),
                  ],
                ),
              ],
            ),
          ],
        ),
        PaceTrack(
          id: 'trk-reading',
          title: 'Reading List',
          description: 'Non-fiction books & deep notes.',
          weightByTime: false,
          stages: const [
            StageDef(key: 'R', label: 'Read', shortLabel: 'R'),
            StageDef(key: 'N', label: 'Notes', shortLabel: 'N'),
            StageDef(key: 'S', label: 'Summary', shortLabel: 'S'),
          ],
          subjects: [
            PaceSubject(
              id: 'sub-books',
              name: 'Focus & Craft',
              units: [
                PaceUnit(
                  id: 'u-atomic',
                  name: 'Atomic Habits',
                  topics: [
                    PaceTopic(id: 'top-book-1', title: 'Four Laws of Behavior Change', estMinutes: 40, phase: 1, tags: ['habits']),
                  ],
                ),
              ],
            ),
          ],
        ),
      ];

  static List<PaceSystemRule> _seedSystemRules() => const [
        PaceSystemRule(
          id: 'sys-cardio',
          trackId: 'trk-exam-prep',
          name: 'Cardiovascular System',
          phase: 1,
          tags: ['cardio'],
          keywords: ['ecg', 'heart'],
        ),
        PaceSystemRule(
          id: 'sys-neuro',
          trackId: 'trk-exam-prep',
          name: 'Nervous System',
          phase: 2,
          tags: ['neuro'],
          keywords: ['cranial', 'nerve'],
        ),
      ];

  static List<PaceTodo> _seedTodos() => [
        PaceTodo(
          id: 'todo-seed-1',
          title: 'Watch ECG Fundamentals lecture',
          topicId: 'top-ecg-2',
          stageKey: 'V',
          dueDate: DateTime.now().toIso8601String().substring(0, 10),
          dueTime: '18:30',
          reminderOffsetMins: 15,
          ringAlarm: true,
          priority: PacePriority.high,
        ),
        PaceTodo(
          id: 'todo-seed-2',
          title: 'Read 20 pages of Atomic Habits',
          topicId: 'top-book-1',
          stageKey: 'R',
          dueDate: DateTime.now().toIso8601String().substring(0, 10),
          dueTime: '21:00',
          reminderOffsetMins: 5,
          ringAlarm: false,
          priority: PacePriority.low,
        ),
      ];
}
