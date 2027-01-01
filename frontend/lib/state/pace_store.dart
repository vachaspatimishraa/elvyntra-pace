import 'dart:async';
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
  Timer? _syncTimer;
  bool _suppressSync = false;
  DateTime? lastSyncedAt;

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

    final tracksRaw = _prefs!.getString('pace_tracks');
    if (tracksRaw != null) {
      final list = jsonDecode(tracksRaw) as List<dynamic>;
      final loaded = list.map((e) => PaceTrack.fromJson(e as Map<String, dynamic>)).toList();
      if (loaded.isNotEmpty) tracks = loaded;
    }

    final savedActiveTrack = _prefs!.getString('pace_active_track');
    if (savedActiveTrack != null && tracks.any((t) => t.id == savedActiveTrack)) {
      activeTrackId = savedActiveTrack;
    }

    final rulesRaw = _prefs!.getString('pace_system_rules');
    if (rulesRaw != null) {
      final list = jsonDecode(rulesRaw) as List<dynamic>;
      systemRules = list.map((e) => PaceSystemRule.fromJson(e as Map<String, dynamic>)).toList();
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
    if (authMode == AppAuthMode.signedIn && accessToken != null && accessToken!.isNotEmpty) {
      unawaited(pullCloudSnapshot());
    }
  }

  Future<void> pullCloudSnapshot() async {
    if (authMode != AppAuthMode.signedIn || accessToken == null || accessToken!.isEmpty) return;
    try {
      final res = await api.get('/v1/sync/snapshot');
      final rawTracks = res['tracks'] as List<dynamic>? ?? const [];
      if (rawTracks.isEmpty) {
        await pushCloudSnapshot();
        return;
      }
      final loadedTracks = rawTracks
          .whereType<Map<String, dynamic>>()
          .map(PaceTrack.fromJson)
          .toList();
      if (loadedTracks.isEmpty) {
        await pushCloudSnapshot();
        return;
      }
      final loadedRules = (res['systemRules'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(PaceSystemRule.fromJson)
          .toList();
      final loadedStages = (res['completedStages'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toSet();
      final loadedTodos = (res['todos'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(PaceTodo.fromJson)
          .toList();

      tracks = loadedTracks;
      if (!tracks.any((t) => t.id == activeTrackId)) activeTrackId = tracks.first.id;
      systemRules = loadedRules;
      completedStages
        ..clear()
        ..addAll(loadedStages);
      todos = loadedTodos;
      lastSyncedAt = DateTime.now();

      _suppressSync = true;
      await _persist();
      _suppressSync = false;
      notifyListeners();
    } catch (_) {
      // Keep local offline cache silently if cloud is unreachable or sleeping.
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
      await p.setBool('pace_lock_enabled', appLockEnabled);
      await p.setBool('pace_bio_enabled', biometricEnabled);
      if (lockPin != null) await p.setString('pace_lock_pin', lockPin!);
    }
    if (syncCloud) _scheduleCloudSync();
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
    await _persist(syncCloud: false);
    notifyListeners();
    unawaited(pullCloudSnapshot());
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
    await _persist(syncCloud: false);
    notifyListeners();
    unawaited(pullCloudSnapshot());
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
    await _persist(syncCloud: false);
    notifyListeners();
    unawaited(pullCloudSnapshot());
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
    await _persist(syncCloud: false);
    notifyListeners();
    unawaited(pullCloudSnapshot());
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
    _syncTimer?.cancel();
    authMode = AppAuthMode.unset;
    currentUser = null;
    accessToken = null;
    api.accessToken = null;
    activeTab = 0;
    _persist(syncCloud: false);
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
    if (tracks.length <= 1) return false;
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
    if (activeTrackId == trackId) activeTrackId = tracks.first.id;
    _persist();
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
    _persist();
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
    _persist();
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
    _persist();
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

  String exportBackupJson() => jsonEncode({
        'schemaVersion': 2,
        'app': 'Elvyntra Pace',
        'exportedAt': DateTime.now().toIso8601String(),
        'tracks': tracks.map((t) => t.toJson()).toList(),
        'systemRules': systemRules.map((r) => r.toJson()).toList(),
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

  static List<PaceSystemRule> _seedSystemRules() => [
        const PaceSystemRule(
          id: 'sys-cardio',
          trackId: 'trk-exam-prep',
          name: 'Cardiovascular System',
          phase: 1,
          tags: ['cardio'],
          keywords: ['ecg', 'heart'],
        ),
        const PaceSystemRule(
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
