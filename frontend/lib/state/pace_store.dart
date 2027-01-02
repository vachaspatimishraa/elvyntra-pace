import 'dart:async';
import 'dart:convert';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/env.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/reminder_bridge.dart';

class PaceStore extends ChangeNotifier {
  PaceStore({PaceApiClient? api}) : api = api ?? PaceApiClient();

  final PaceApiClient api;
  SharedPreferences? _prefs;
  Timer? _syncTimer;
  bool _suppressSync = false;
  DateTime? lastSyncedAt;

  AppAuthMode authMode = AppAuthMode.unset;
  ThemeMode themeMode = ThemeMode.system;
  PaceUser? currentUser;
  String? accessToken;
  int activeTab = 0;
  String searchQuery = '';

  // First-time onboarding guide flag
  bool onboardingDone = false;

  // App Lock
  bool appLockEnabled = false;
  bool biometricEnabled = false;
  bool isLocked = false;
  String? lockPin;

  // Notifications & Ring
  NotificationSettings notifications = NotificationSettings();

  // Tracks, UUID-keyed Stage Progress, Systems & To-Dos (clean empty state for real users)
  List<PaceTrack> tracks = [];
  String activeTrackId = '';
  List<PaceSystemRule> systemRules = [];
  final Set<String> completedStages = {};
  List<PaceTodo> todos = [];
  PaceTodo? _lastDeleted;

  PaceTrack? get activeTrackOrNull {
    if (tracks.isEmpty) return null;
    return tracks.firstWhere((t) => t.id == activeTrackId, orElse: () => tracks.first);
  }

  PaceTrack get activeTrack =>
      activeTrackOrNull ??
      PaceTrack(
        id: '',
        title: 'No Track',
        description: '',
        stages: const [StageDef(key: 'D', label: 'Done', shortLabel: '✓')],
        subjects: const [],
      );

  bool get isAdmin {
    final role = currentUser?.role ?? 'USER';
    return role == 'EDITOR' || role == 'ADMIN' || role == 'SUPER_ADMIN';
  }

  String get ringToneLabel => 'SYSTEM TONE';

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
      todos = list
          .map((e) => PaceTodo.fromJson(e as Map<String, dynamic>))
          .where((t) => !_legacyDemoTodoIds.contains(t.id))
          .toList();
    }

    final stagesRaw = _prefs!.getStringList('pace_stages');
    if (stagesRaw != null) {
      completedStages
        ..clear()
        ..addAll(stagesRaw.where((k) => !_legacyDemoTopicIds.contains(k.split('::').first)));
    }

    final tracksRaw = _prefs!.getString('pace_tracks');
    if (tracksRaw != null) {
      final list = jsonDecode(tracksRaw) as List<dynamic>;
      tracks = list
          .map((e) => PaceTrack.fromJson(e as Map<String, dynamic>))
          .where((tr) => !_legacyDemoTrackIds.contains(tr.id))
          .toList();
    }

    final savedActiveTrack = _prefs!.getString('pace_active_track');
    if (savedActiveTrack != null && tracks.any((t) => t.id == savedActiveTrack)) {
      activeTrackId = savedActiveTrack;
    } else {
      activeTrackId = tracks.isEmpty ? '' : tracks.first.id;
    }

    final rulesRaw = _prefs!.getString('pace_system_rules');
    if (rulesRaw != null) {
      final list = jsonDecode(rulesRaw) as List<dynamic>;
      systemRules = list
          .map((e) => PaceSystemRule.fromJson(e as Map<String, dynamic>))
          .where((r) => !_legacyDemoRuleIds.contains(r.id) && !_legacyDemoTrackIds.contains(r.trackId))
          .toList();
    }

    final notifRaw = _prefs!.getString('pace_notifications');
    if (notifRaw != null) {
      notifications = NotificationSettings.fromJsonString(notifRaw);
    }

    onboardingDone = _prefs!.getBool('pace_onboarding_done') ?? false;
    appLockEnabled = _prefs!.getBool('pace_lock_enabled') ?? false;
    biometricEnabled = _prefs!.getBool('pace_bio_enabled') ?? false;
    lockPin = _prefs!.getString('pace_lock_pin');
    if (appLockEnabled && lockPin != null) isLocked = true;

    notifyListeners();
    _resyncAllReminders();
    if (authMode == AppAuthMode.signedIn && accessToken != null && accessToken!.isNotEmpty) {
      unawaited(pullCloudSnapshot());
    }
  }

  static const _legacyDemoTrackIds = {'trk-exam-prep', 'trk-reading'};
  static const _legacyDemoTopicIds = {'top-ecg-1', 'top-ecg-2', 'top-neuro-1', 'top-neuro-2', 'top-book-1'};
  static const _legacyDemoRuleIds = {'sys-cardio', 'sys-neuro'};
  static const _legacyDemoTodoIds = {'todo-seed-1', 'todo-seed-2'};

  final Set<String> _firedReminders = {};

  void _clearWorkspaceData() {
    tracks = [];
    activeTrackId = '';
    systemRules = [];
    completedStages.clear();
    todos = [];
    lastSyncedAt = null;
    _lastDeleted = null;
    _firedReminders.clear();
    unawaited(cancelAllScheduledNotifications());
  }

  void _syncTodoReminder(PaceTodo t) {
    final tag = 'pace-todo-${t.id}';
    if (!notifications.masterEnabled || !notifications.taskReminders || t.completed) {
      unawaited(cancelOsNotification(tag));
      return;
    }
    final trig = t.triggerDateTime;
    if (trig == null || !trig.isAfter(DateTime.now())) {
      unawaited(cancelOsNotification(tag));
      return;
    }
    final subtitle = [
      if (t.dueTime != null) 'Due at ${t.dueTime}',
      if (t.reminderOffsetMins != null) formatReminderOffset(t.reminderOffsetMins),
    ].join(' · ');
    unawaited(scheduleOsNotification(
      tag: tag,
      title: 'Pace Reminder: ${t.title}',
      body: subtitle.isEmpty ? 'Time to work on this task!' : subtitle,
      when: trig,
      silent: !t.ringAlarm,
    ));
  }

  void _resyncAllReminders() {
    unawaited(cancelAllScheduledNotifications().then((_) {
      for (final t in todos) {
        _syncTodoReminder(t);
      }
    }));
  }

  Future<void> flushCloudSync() async {
    _syncTimer?.cancel();
    _syncTimer = null;
    if (authMode == AppAuthMode.signedIn && accessToken != null && accessToken!.isNotEmpty) {
      await pushCloudSnapshot();
    }
  }

  /// Returns due uncompleted reminders that haven't fired yet (checked periodically by AppShell).
  List<PaceTodo> takeDueReminders([DateTime? nowOverride]) {
    if (!notifications.masterEnabled || !notifications.taskReminders) return const [];
    final now = nowOverride ?? DateTime.now();
    final due = <PaceTodo>[];
    for (final t in todos) {
      if (t.completed) continue;
      final trig = t.triggerDateTime;
      if (trig == null) continue;
      final key = '${t.id}@${trig.millisecondsSinceEpoch}';
      if (_firedReminders.contains(key)) continue;
      // Fire if due now or within the last 15 minutes (so brief tab switches don't miss reminders!)
      final diffMs = now.difference(trig).inMilliseconds;
      if (diffMs >= 0 && diffMs <= 15 * 60 * 1000) {
        _firedReminders.add(key);
        due.add(t);
      }
    }
    return due;
  }

  void snoozeTodo(String id, int minutes) {
    final idx = todos.indexWhere((t) => t.id == id);
    if (idx == -1) return;
    final target = DateTime.now().add(Duration(minutes: minutes));
    todos[idx].snoozeUntilMs = target.millisecondsSinceEpoch;
    _firedReminders.removeWhere((k) => k.startsWith('$id@'));
    _syncTodoReminder(todos[idx]);
    _persist();
    notifyListeners();
  }

  void clearTodoSnooze(String id) {
    final idx = todos.indexWhere((t) => t.id == id);
    if (idx == -1) return;
    todos[idx].snoozeUntilMs = null;
    _syncTodoReminder(todos[idx]);
    _persist();
    notifyListeners();
  }

  Future<void> pullCloudSnapshot() async {
    if (authMode != AppAuthMode.signedIn || accessToken == null || accessToken!.isEmpty) return;
    try {
      final res = await api.get('/v1/sync/snapshot');
      final rawTracks = res['tracks'] as List<dynamic>? ?? const [];
      final rawRules = res['systemRules'] as List<dynamic>? ?? const [];
      final rawStages = res['completedStages'] as List<dynamic>? ?? const [];
      final rawTodos = res['todos'] as List<dynamic>? ?? const [];

      final allTracks = rawTracks
          .whereType<Map<String, dynamic>>()
          .map(PaceTrack.fromJson)
          .toList();
      final loadedTracks = allTracks.where((tr) => !_legacyDemoTrackIds.contains(tr.id)).toList();

      final allRules = rawRules
          .whereType<Map<String, dynamic>>()
          .map(PaceSystemRule.fromJson)
          .toList();
      final loadedRules = allRules
          .where((r) => !_legacyDemoRuleIds.contains(r.id) && !_legacyDemoTrackIds.contains(r.trackId))
          .toList();

      final allStages = rawStages.whereType<String>().toSet();
      final loadedStages = allStages
          .where((k) => !_legacyDemoTopicIds.contains(k.split('::').first))
          .toSet();

      final allTodos = rawTodos
          .whereType<Map<String, dynamic>>()
          .map(PaceTodo.fromJson)
          .toList();
      final loadedTodos = allTodos.where((t) => !_legacyDemoTodoIds.contains(t.id)).toList();

      final hadLegacyDemoInCloud = loadedTracks.length != allTracks.length ||
          loadedRules.length != allRules.length ||
          loadedStages.length != allStages.length ||
          loadedTodos.length != allTodos.length;

      // Always mirror the signed-in user's cloud state cleanly (never upload stale local/demo data).
      tracks = loadedTracks;
      activeTrackId = tracks.isEmpty
          ? ''
          : (tracks.any((t) => t.id == activeTrackId) ? activeTrackId : tracks.first.id);
      systemRules = loadedRules;
      completedStages
        ..clear()
        ..addAll(loadedStages);
      todos = loadedTodos;
      lastSyncedAt = DateTime.now();

      _suppressSync = true;
      await _persist(syncCloud: false);
      _suppressSync = false;
      notifyListeners();

      // Permanently scrub any old demo records that were accidentally uploaded earlier (e.g. vachaspatimishraaa@gmail.com).
      if (hadLegacyDemoInCloud) {
        unawaited(pushCloudSnapshot());
      }
    } catch (_) {
      // Keep local state silently if cloud is unreachable or sleeping.
    }
  }

  Future<void> pushCloudSnapshot() async {
    if (authMode != AppAuthMode.signedIn || accessToken == null || accessToken!.isEmpty) return;
    try {
      await api.put('/v1/sync/snapshot', {
        'tracks': tracks.map((t) => t.toJson()).toList(),
        'systemRules': systemRules.map((r) => r.toJson()).toList(),
        'completedStages': completedStages.toList(),
        'todos': todos.map((t) => t.toJson()).toList(),
      });
      lastSyncedAt = DateTime.now();
    } catch (_) {
      // Keep local state saved; next edit or reload retries automatically.
    }
  }

  void _scheduleCloudSync() {
    if (_suppressSync || authMode != AppAuthMode.signedIn || accessToken == null || accessToken!.isEmpty) return;
    _syncTimer?.cancel();
    _syncTimer = Timer(const Duration(milliseconds: 900), () {
      unawaited(pushCloudSnapshot());
    });
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    super.dispose();
  }

  Future<void> _persist({bool syncCloud = true}) async {
    final p = _prefs;
    if (p != null) {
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
      await p.setString('pace_tracks', jsonEncode(tracks.map((t) => t.toJson()).toList()));
      await p.setString('pace_active_track', activeTrackId);
      await p.setString('pace_system_rules', jsonEncode(systemRules.map((r) => r.toJson()).toList()));
      await p.setString('pace_notifications', notifications.toJsonString());
      await p.setBool('pace_onboarding_done', onboardingDone);
      await p.setBool('pace_lock_enabled', appLockEnabled);
      await p.setBool('pace_bio_enabled', biometricEnabled);
      if (lockPin != null) await p.setString('pace_lock_pin', lockPin!);
    }
    if (syncCloud) _scheduleCloudSync();
  }

  void completeOnboarding() {
    onboardingDone = true;
    _persist(syncCloud: false);
    notifyListeners();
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
    _clearWorkspaceData();
    accessToken = res['accessToken'] as String;
    api.accessToken = accessToken;
    currentUser = PaceUser.fromJson(res['user'] as Map<String, dynamic>);
    authMode = AppAuthMode.signedIn;
    await _persist(syncCloud: false);
    notifyListeners();
    await pullCloudSnapshot();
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
    _clearWorkspaceData();
    accessToken = res['accessToken'] as String;
    api.accessToken = accessToken;
    currentUser = PaceUser.fromJson(res['user'] as Map<String, dynamic>);
    authMode = AppAuthMode.signedIn;
    await _persist(syncCloud: false);
    notifyListeners();
    await pullCloudSnapshot();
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
    _clearWorkspaceData();
    accessToken = res['accessToken'] as String;
    api.accessToken = accessToken;
    currentUser = PaceUser.fromJson(res['user'] as Map<String, dynamic>);
    authMode = AppAuthMode.signedIn;
    await _persist(syncCloud: false);
    notifyListeners();
    await pullCloudSnapshot();
  }

  Future<void> registerWithEmail({
    required String name,
    required String email,
    String? phone,
    required String password,
    required String otp,
  }) async {
    final res = await api.post('/v1/auth/register', {
      'name': name.trim(),
      'email': email.trim(),
      if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
      'password': password,
      'otp': otp.trim(),
    });
    _clearWorkspaceData();
    accessToken = res['accessToken'] as String;
    api.accessToken = accessToken;
    currentUser = PaceUser.fromJson(res['user'] as Map<String, dynamic>);
    authMode = AppAuthMode.signedIn;
    await _persist(syncCloud: false);
    notifyListeners();
  }

  Future<void> logout() async {
    // Flush any pending edits/deletes BEFORE clearing auth tokens so deleted data never returns!
    if (_syncTimer != null) {
      await flushCloudSync();
    }
    _syncTimer?.cancel();
    _syncTimer = null;
    _clearWorkspaceData();
    authMode = AppAuthMode.unset;
    currentUser = null;
    accessToken = null;
    api.accessToken = null;
    activeTab = 0;
    await _persist(syncCloud: false);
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
    _resyncAllReminders();
    _persist();
    notifyListeners();
  }

  // To-Do CRUD + Undo
  void addTodo(PaceTodo todo) {
    todos.insert(0, todo);
    _syncTodoReminder(todo);
    _persist();
    notifyListeners();
  }

  void updateTodo(PaceTodo updated) {
    final idx = todos.indexWhere((t) => t.id == updated.id);
    if (idx == -1) return;
    todos[idx] = updated;
    _syncTodoReminder(updated);
    _persist();
    notifyListeners();
  }

  void applyImport({
    required List<PaceTodo> importedTodos,
    required List<PaceTrack> importedTracks,
    required List<PaceSystemRule> importedSystemRules,
    required Set<String> importedStages,
    required bool replace,
  }) {
    if (replace) {
      if (importedTodos.isNotEmpty) todos = List<PaceTodo>.from(importedTodos);
      if (importedTracks.isNotEmpty) {
        tracks = List<PaceTrack>.from(importedTracks);
        activeTrackId = tracks.first.id;
      }
      if (importedSystemRules.isNotEmpty || importedTracks.isNotEmpty) {
        systemRules = List<PaceSystemRule>.from(importedSystemRules);
      }
      if (importedStages.isNotEmpty || importedTracks.isNotEmpty) {
        completedStages
          ..clear()
          ..addAll(importedStages);
      }
    } else {
      final existingTodoIds = todos.map((t) => t.id).toSet();
      for (final t in importedTodos) {
        if (!existingTodoIds.contains(t.id)) todos.insert(0, t);
      }
      final existingTrackIds = tracks.map((t) => t.id).toSet();
      for (final tr in importedTracks) {
        if (!existingTrackIds.contains(tr.id)) {
          tracks.add(tr);
        }
      }
      if (importedTracks.isNotEmpty) {
        activeTrackId = importedTracks.first.id;
      }
      final existingRuleIds = systemRules.map((r) => r.id).toSet();
      for (final r in importedSystemRules) {
        if (!existingRuleIds.contains(r.id)) systemRules.add(r);
      }
      completedStages.addAll(importedStages);
    }
    _persist();
    notifyListeners();
  }

  void addTrack(PaceTrack track, {List<PaceSystemRule> autoRules = const [], List<PaceTodo> autoTodos = const []}) {
    tracks.add(track);
    activeTrackId = track.id;
    final existingRuleIds = systemRules.map((r) => r.id).toSet();
    for (final r in autoRules) {
      if (!existingRuleIds.contains(r.id)) systemRules.add(r);
    }
    final existingTodoIds = todos.map((t) => t.id).toSet();
    for (final t in autoTodos) {
      if (!existingTodoIds.contains(t.id)) todos.insert(0, t);
    }
    _persist();
    notifyListeners();
  }

  void updateTrackMeta(
    String trackId, {
    required String title,
    required String description,
    required List<StageDef> stages,
  }) {
    final idx = tracks.indexWhere((t) => t.id == trackId);
    if (idx == -1) return;
    final old = tracks[idx];
    tracks[idx] = PaceTrack(
      id: old.id,
      title: title,
      description: description,
      stages: stages,
      subjects: old.subjects,
      weightByTime: old.weightByTime,
    );
    _persist();
    notifyListeners();
  }

  bool deleteTrack(String trackId) {
    final idx = tracks.indexWhere((t) => t.id == trackId);
    if (idx == -1) return false;
    final removed = tracks.removeAt(idx);
    final removedTopicIds = removed.subjects
        .expand((s) => s.units.expand((u) => u.topics.map((t) => t.id)))
        .toSet();
    completedStages.removeWhere((k) => removedTopicIds.contains(k.split('::').first));
    systemRules.removeWhere((r) => r.trackId == trackId);
    for (final t in todos) {
      if (t.topicId != null && removedTopicIds.contains(t.topicId)) {
        t.topicId = null;
        t.stageKey = null;
      }
    }
    if (activeTrackId == trackId) activeTrackId = tracks.isEmpty ? '' : tracks.first.id;
    _persist(syncCloud: false);
    unawaited(flushCloudSync());
    notifyListeners();
    return true;
  }

  /// Appends/merges or replaces an existing track's syllabus from parsed CSV/JSON while keeping track ID intact.
  void mergeSyllabusIntoTrack(
    String trackId, {
    required List<PaceSubject> subjects,
    required List<PaceSystemRule> autoRules,
    required List<PaceTodo> autoTodos,
    required bool replaceSubjects,
  }) {
    final idx = tracks.indexWhere((t) => t.id == trackId);
    if (idx == -1) return;
    final tr = tracks[idx];

    if (replaceSubjects) {
      final oldTopicIds = tr.subjects
          .expand((s) => s.units.expand((u) => u.topics.map((t) => t.id)))
          .toSet();
      completedStages.removeWhere((k) => oldTopicIds.contains(k.split('::').first));
      tr.subjects
        ..clear()
        ..addAll(subjects);
      systemRules.removeWhere((r) => r.trackId == trackId);
    } else {
      for (final incoming in subjects) {
        final existingSubIdx = tr.subjects.indexWhere(
          (s) => s.name.trim().toLowerCase() == incoming.name.trim().toLowerCase(),
        );
        if (existingSubIdx == -1) {
          tr.subjects.add(incoming);
        } else {
          final existingSub = tr.subjects[existingSubIdx];
          for (final inUnit in incoming.units) {
            final existingUnitIdx = existingSub.units.indexWhere(
              (u) => u.name.trim().toLowerCase() == inUnit.name.trim().toLowerCase(),
            );
            if (existingUnitIdx == -1) {
              existingSub.units.add(inUnit);
            } else {
              existingSub.units[existingUnitIdx].topics.addAll(inUnit.topics);
            }
          }
        }
      }
    }

    for (final r in autoRules) {
      systemRules.add(
        PaceSystemRule(
          id: 'sys-$trackId-${DateTime.now().microsecondsSinceEpoch}-${r.name.hashCode}',
          trackId: trackId,
          name: r.name,
          phase: r.phase,
          tags: r.tags,
          keywords: r.keywords,
        ),
      );
    }
    final existingTodoIds = todos.map((t) => t.id).toSet();
    for (final t in autoTodos) {
      if (!existingTodoIds.contains(t.id)) todos.insert(0, t);
    }
    activeTrackId = trackId;
    _persist();
    notifyListeners();
  }

  void addSubject(String trackId, PaceSubject subject) {
    final idx = tracks.indexWhere((t) => t.id == trackId);
    if (idx == -1) return;
    tracks[idx].subjects.add(subject);
    _persist();
    notifyListeners();
  }

  void updateSubject(
    String trackId,
    String subjectId, {
    required String name,
    String? paperCode,
    String? examDate,
    String? category,
  }) {
    final tIdx = tracks.indexWhere((t) => t.id == trackId);
    if (tIdx == -1) return;
    final sIdx = tracks[tIdx].subjects.indexWhere((s) => s.id == subjectId);
    if (sIdx == -1) return;
    final old = tracks[tIdx].subjects[sIdx];
    tracks[tIdx].subjects[sIdx] = PaceSubject(
      id: old.id,
      name: name,
      units: old.units,
      paperCode: (paperCode != null && paperCode.trim().isNotEmpty) ? paperCode.trim() : null,
      examDate: (examDate != null && examDate.trim().isNotEmpty) ? examDate.trim() : null,
      category: (category != null && category.trim().isNotEmpty) ? category.trim() : null,
    );
    _persist();
    notifyListeners();
  }

  void deleteSubject(String trackId, String subjectId) {
    final tIdx = tracks.indexWhere((t) => t.id == trackId);
    if (tIdx == -1) return;
    final sIdx = tracks[tIdx].subjects.indexWhere((s) => s.id == subjectId);
    if (sIdx == -1) return;
    final removed = tracks[tIdx].subjects.removeAt(sIdx);
    final topicIds = removed.units.expand((u) => u.topics.map((t) => t.id)).toSet();
    completedStages.removeWhere((k) => topicIds.contains(k.split('::').first));
    for (final t in todos) {
      if (t.topicId != null && topicIds.contains(t.topicId)) {
        t.topicId = null;
        t.stageKey = null;
      }
    }
    _persist(syncCloud: false);
    unawaited(flushCloudSync());
    notifyListeners();
  }

  void addUnit(String trackId, String subjectId, PaceUnit unit) {
    final tIdx = tracks.indexWhere((t) => t.id == trackId);
    if (tIdx == -1) return;
    final sIdx = tracks[tIdx].subjects.indexWhere((s) => s.id == subjectId);
    if (sIdx == -1) return;
    tracks[tIdx].subjects[sIdx].units.add(unit);
    _persist();
    notifyListeners();
  }

  void updateUnit(String trackId, String subjectId, String unitId, {required String name}) {
    final tIdx = tracks.indexWhere((t) => t.id == trackId);
    if (tIdx == -1) return;
    final sIdx = tracks[tIdx].subjects.indexWhere((s) => s.id == subjectId);
    if (sIdx == -1) return;
    final uIdx = tracks[tIdx].subjects[sIdx].units.indexWhere((u) => u.id == unitId);
    if (uIdx == -1) return;
    final old = tracks[tIdx].subjects[sIdx].units[uIdx];
    tracks[tIdx].subjects[sIdx].units[uIdx] = PaceUnit(id: old.id, name: name, topics: old.topics);
    _persist();
    notifyListeners();
  }

  void deleteUnit(String trackId, String subjectId, String unitId) {
    final tIdx = tracks.indexWhere((t) => t.id == trackId);
    if (tIdx == -1) return;
    final sIdx = tracks[tIdx].subjects.indexWhere((s) => s.id == subjectId);
    if (sIdx == -1) return;
    final uIdx = tracks[tIdx].subjects[sIdx].units.indexWhere((u) => u.id == unitId);
    if (uIdx == -1) return;
    final removed = tracks[tIdx].subjects[sIdx].units.removeAt(uIdx);
    final topicIds = removed.topics.map((t) => t.id).toSet();
    completedStages.removeWhere((k) => topicIds.contains(k.split('::').first));
    for (final t in todos) {
      if (t.topicId != null && topicIds.contains(t.topicId)) {
        t.topicId = null;
        t.stageKey = null;
      }
    }
    _persist(syncCloud: false);
    unawaited(flushCloudSync());
    notifyListeners();
  }

  void addTopic(String trackId, String subjectId, String unitId, PaceTopic topic) {
    final tIdx = tracks.indexWhere((t) => t.id == trackId);
    if (tIdx == -1) return;
    final sIdx = tracks[tIdx].subjects.indexWhere((s) => s.id == subjectId);
    if (sIdx == -1) return;
    final uIdx = tracks[tIdx].subjects[sIdx].units.indexWhere((u) => u.id == unitId);
    if (uIdx == -1) return;
    tracks[tIdx].subjects[sIdx].units[uIdx].topics.add(topic);
    _persist();
    notifyListeners();
  }

  void updateTopic(
    String trackId,
    String subjectId,
    String unitId,
    String topicId, {
    required String title,
    required int estMinutes,
    required int phase,
    required List<String> tags,
  }) {
    final tIdx = tracks.indexWhere((t) => t.id == trackId);
    if (tIdx == -1) return;
    final sIdx = tracks[tIdx].subjects.indexWhere((s) => s.id == subjectId);
    if (sIdx == -1) return;
    final uIdx = tracks[tIdx].subjects[sIdx].units.indexWhere((u) => u.id == unitId);
    if (uIdx == -1) return;
    final tpIdx = tracks[tIdx].subjects[sIdx].units[uIdx].topics.indexWhere((tp) => tp.id == topicId);
    if (tpIdx == -1) return;
    tracks[tIdx].subjects[sIdx].units[uIdx].topics[tpIdx] = PaceTopic(
      id: topicId,
      title: title,
      estMinutes: estMinutes,
      phase: phase,
      tags: tags,
    );
    _persist();
    notifyListeners();
  }

  void deleteTopic(String trackId, String subjectId, String unitId, String topicId) {
    final tIdx = tracks.indexWhere((t) => t.id == trackId);
    if (tIdx == -1) return;
    final sIdx = tracks[tIdx].subjects.indexWhere((s) => s.id == subjectId);
    if (sIdx == -1) return;
    final uIdx = tracks[tIdx].subjects[sIdx].units.indexWhere((u) => u.id == unitId);
    if (uIdx == -1) return;
    tracks[tIdx].subjects[sIdx].units[uIdx].topics.removeWhere((tp) => tp.id == topicId);
    completedStages.removeWhere((k) => k.startsWith('$topicId::'));
    for (final t in todos) {
      if (t.topicId == topicId) {
        t.topicId = null;
        t.stageKey = null;
      }
    }
    _persist(syncCloud: false);
    unawaited(flushCloudSync());
    notifyListeners();
  }

  void addSystemRule(PaceSystemRule rule) {
    systemRules.add(rule);
    _persist();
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

  /// Bidirectional interlink: toggling a linked To-Do updates Syllabus & Systems stage progress!
  void toggleTodo(String id) {
    final idx = todos.indexWhere((t) => t.id == id);
    if (idx == -1) return;
    final todo = todos[idx];
    todo.completed = !todo.completed;
    if (todo.topicId != null && todo.stageKey != null) {
      final stageId = '${todo.topicId}::${todo.stageKey}';
      if (todo.completed) {
        completedStages.add(stageId);
      } else {
        completedStages.remove(stageId);
      }
    }
    _syncTodoReminder(todo);
    _persist();
    notifyListeners();
  }

  void deleteTodo(String id) {
    final idx = todos.indexWhere((t) => t.id == id);
    if (idx == -1) return;
    _lastDeleted = todos.removeAt(idx);
    _firedReminders.removeWhere((k) => k.startsWith('$id@'));
    unawaited(cancelOsNotification('pace-todo-$id'));
    _persist(syncCloud: false);
    unawaited(flushCloudSync());
    notifyListeners();
  }

  void undoDeleteTodo() {
    if (_lastDeleted == null) return;
    final restored = _lastDeleted!;
    todos.insert(0, restored);
    _lastDeleted = null;
    _syncTodoReminder(restored);
    _persist();
    notifyListeners();
  }

  // Syllabus & Stage Progress (UUID-keyed!)
  void setActiveTrack(String trackId) {
    activeTrackId = trackId;
    notifyListeners();
  }

  void toggleWeightMode() {
    final tr = activeTrackOrNull;
    if (tr == null) return;
    tr.weightByTime = !tr.weightByTime;
    _persist();
    notifyListeners();
  }

  bool isStageDone(String topicId, String stageKey) =>
      completedStages.contains('$topicId::$stageKey');

  /// Bidirectional interlink: toggling a Syllabus/System stage updates linked To-Dos!
  void toggleStage(String topicId, String stageKey) {
    final key = '$topicId::$stageKey';
    final markDone = !completedStages.contains(key);
    if (markDone) {
      completedStages.add(key);
    } else {
      completedStages.remove(key);
    }
    for (final t in todos) {
      if (t.topicId == topicId && t.stageKey == stageKey) {
        t.completed = markDone;
      }
    }
    _persist();
    notifyListeners();
  }

  /// Jumps directly to the track owning a linked topicId (used by To-Do -> Syllabus badge).
  void jumpToTopic(String topicId) {
    for (final tr in tracks) {
      for (final s in tr.subjects) {
        for (final u in s.units) {
          if (u.topics.any((tp) => tp.id == topicId)) {
            activeTrackId = tr.id;
            activeTab = 1;
            notifyListeners();
            return;
          }
        }
      }
    }
    activeTab = 1;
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

  /// Exports a single track (subjects, units, topics, custom stages, matching systems, and progress).
  String exportSingleTrackJson(PaceTrack track) {
    final topicIds = track.subjects
        .expand((s) => s.units.expand((u) => u.topics.map((t) => t.id)))
        .toSet();
    final trackRules = systemRules.where((r) => r.trackId == track.id).toList();
    final trackStages = completedStages
        .where((k) => topicIds.contains(k.split('::').first))
        .toList();
    return jsonEncode({
      'schemaVersion': 2,
      'app': 'Pace',
      'exportedAt': DateTime.now().toIso8601String(),
      'tracks': [track.toJson()],
      'systemRules': trackRules.map((r) => r.toJson()).toList(),
      'completedStages': trackStages,
    });
  }

  String exportBackupJson() => jsonEncode({
        'schemaVersion': 2,
        'app': 'Pace',
        'exportedAt': DateTime.now().toIso8601String(),
        'tracks': tracks.map((t) => t.toJson()).toList(),
        'systemRules': systemRules.map((r) => r.toJson()).toList(),
        'completedStages': completedStages.toList(),
        'todos': todos.map((t) => t.toJson()).toList(),
      });
}
