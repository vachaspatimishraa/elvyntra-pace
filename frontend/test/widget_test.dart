import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:elvyntra_pace/main.dart';
import 'package:elvyntra_pace/models/models.dart';
import 'package:elvyntra_pace/services/app_updater.dart';
import 'package:elvyntra_pace/services/import_export.dart';
import 'package:elvyntra_pace/state/pace_store.dart';

void main() {
  testWidgets('First-time launch shows 3-page Pace guide then Login with zero Elvyntra ID', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = PaceStore();
    await store.init();

    await tester.pumpWidget(ElvyntraPaceApp(store: store));
    await tester.pumpAndSettle();

    // Page 1
    expect(find.textContaining('What is a Track', findRichText: true), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    // Page 2
    expect(find.text('Full Exam Syllabus'), findsOneWidget);
    expect(find.textContaining('MBBS Final Year', findRichText: true), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    // Page 3
    expect(find.text('Daily To-Do & Reminders'), findsOneWidget);
    await tester.tap(find.text("Let's Go"));
    await tester.pumpAndSettle();

    expect(find.text('Welcome to Pace'), findsOneWidget);
    expect(find.text('powered by elvyntra'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue offline without signing up'), findsOneWidget);
    expect(find.text('Forgot password?'), findsOneWidget);
    expect(find.text('Terms & Conditions'), findsOneWidget);
    expect(find.text('Privacy Policy'), findsOneWidget);
    expect(find.textContaining('Demo:'), findsNothing);
    expect(find.textContaining('Pace@123'), findsNothing);
    expect(find.textContaining('Elvyntra ID'), findsNothing);

    await tester.tap(find.text('Continue offline without signing up'));
    await tester.pumpAndSettle();

    expect(find.text('25:00'), findsOneWidget);
    expect(find.text('Custom'), findsOneWidget);
    expect(find.text('Watch ECG Fundamentals lecture'), findsNothing);
  });

  test('Import rejects .pdf and parses valid CSV & JSON safely', () {
    expect(
      () => PaceImportExport.parseImport(filename: 'syllabus.pdf', content: '%PDF-1.4'),
      throwsA(isA<ImportValidationException>()),
    );

    final csv = PaceImportExport.parseImport(
      filename: 'tasks.csv',
      content: PaceImportExport.csvTemplate,
    );
    expect(csv.todos.length, 2);
    expect(csv.todos.first.reminderOffsetMins, 15);
    expect(csv.todos.first.ringAlarm, true);

    expect(PaceImportExport.sanitizeCsvCell('=1+1'), '"\'=1+1"');
  });

  test('Imports flat syllabus JSON array with auto-systems', () {
    final flatJson = jsonEncode([
      {
        'Group': 'BMBIT02 - Emerging Technologies for Business',
        'Unit': 'Unit 1: Foundations of Digital & Emerging Technologies',
        'Topic': 'Evolution of Technology and Industry 4.0 - Evolution of technology',
        'Minutes': 50,
        'Tags': 'IT, BMBIT02, Exam-13Jan, Unit-1',
      },
      {
        'Group': 'BMBMK02 - Marketing & Web Analytics',
        'Unit': 'Unit 1: Introduction to Marketing Analytics',
        'Topic': 'Fundamentals of Marketing Analytics - Meaning of marketing analytics',
        'Minutes': 30,
        'Tags': 'Marketing, BMBMK02, Exam-16Jan, Unit-1',
      },
    ]);

    final preview = PaceImportExport.parseImport(filename: 'aktu-flat.json', content: flatJson);
    expect(preview.tracks.length, 1);
    expect(preview.tracks.first.subjects.length, 2);
    expect(preview.totalImportedTopics, 2);
    expect(preview.systemRules.any((r) => r.name == 'IT Track'), true);
    expect(preview.systemRules.any((r) => r.name == 'Marketing Track'), true);
  });

  test('Imports nested university syllabus JSON with exam reminders & full module interlinking', () async {
    SharedPreferences.setMockInitialValues({});
    final store = PaceStore();
    await store.init();

    final nestedJson = jsonEncode({
      'university': 'AKTU, Lucknow',
      'program': 'MBA (General)',
      'semester': 3,
      'subjects': [
        {
          'paper_code': 'BMBIT02',
          'subject_name': 'Emerging Technologies for Business',
          'category': 'Information Technology (IT)',
          'exam_date': '2027-01-13',
          'units': [
            {
              'unit_number': 1,
              'chapter_title': 'Foundations',
              'lecture_hours': 4,
              'topics': [
                {
                  'topic': 'Industry 4.0',
                  'subtopics': ['Evolution of technology', 'Fourth Industrial Revolution'],
                },
              ],
            },
          ],
        },
      ],
    });

    final preview = PaceImportExport.parseImport(filename: 'aktu-nested.json', content: nestedJson);
    expect(preview.tracks.length, 1);
    expect(preview.tracks.first.title, 'MBA (General) · Sem 3');
    expect(preview.totalImportedTopics, 2);
    expect(preview.todos.length, 1); // auto exam revision reminder
    expect(preview.todos.first.dueDate, '2027-01-13');

    store.applyImport(
      importedTodos: preview.todos,
      importedTracks: preview.tracks,
      importedSystemRules: preview.systemRules,
      importedStages: preview.completedStages,
      replace: false,
    );

    final topic = store.activeTrack.subjects.first.units.first.topics.first;
    final stageKey = store.activeTrack.stages.first.key;
    final examTodo = store.todos.firstWhere((t) => t.topicId == topic.id);

    // Checking To-Do -> updates Syllabus & Systems live!
    expect(store.isStageDone(topic.id, stageKey), false);
    store.toggleTodo(examTodo.id);
    expect(store.isStageDone(topic.id, stageKey), true);

    // Unchecking Syllabus/Systems stage -> updates To-Do live!
    store.toggleStage(topic.id, stageKey);
    expect(examTodo.completed, false);
  });

  test('Syllabus CSV import & existing track CRUD/merge work cleanly', () async {
    SharedPreferences.setMockInitialValues({});
    final store = PaceStore();
    await store.init();

    final csvPreview = PaceImportExport.parseImport(
      filename: 'my-syllabus.csv',
      content: PaceImportExport.syllabusCsvTemplate,
      customTrackTitle: 'Medical Sem 1',
    );
    expect(csvPreview.tracks.length, 1);
    expect(csvPreview.tracks.first.title, 'Medical Sem 1');
    expect(csvPreview.tracks.first.subjects.length, 2);
    expect(csvPreview.totalImportedTopics, 3);
    expect(csvPreview.todos.length, 2); // exam reminders for both subjects

    final tr = csvPreview.tracks.first;
    store.addTrack(tr, autoRules: csvPreview.systemRules, autoTodos: csvPreview.todos);
    expect(store.activeTrack.title, 'Medical Sem 1');

    // Edit track metadata
    store.updateTrackMeta(
      tr.id,
      title: 'Medical Year 1',
      description: 'Updated description',
      stages: tr.stages,
    );
    expect(store.activeTrack.title, 'Medical Year 1');

    // Merge another CSV topic into existing Physiology subject
    final mergeCsv = PaceImportExport.parseImport(
      filename: 'extra.csv',
      content: 'subject,unit,topic,minutes,tags\n"Physiology","Unit 1: Basics","Cardiac Cycle",35,"cardio"',
    );
    store.mergeSyllabusIntoTrack(
      tr.id,
      subjects: mergeCsv.tracks.first.subjects,
      autoRules: mergeCsv.systemRules,
      autoTodos: mergeCsv.todos,
      replaceSubjects: false,
    );
    final phys = store.activeTrack.subjects.firstWhere((s) => s.name == 'Physiology');
    expect(phys.units.first.topics.length, 3);

    // Edit & delete topic
    final firstTopic = phys.units.first.topics.first;
    store.updateTopic(tr.id, phys.id, phys.units.first.id, firstTopic.id,
        title: 'Intro Revised', estMinutes: 25, phase: 2, tags: ['core']);
    expect(phys.units.first.topics.first.title, 'Intro Revised');

    store.deleteTopic(tr.id, phys.id, phys.units.first.id, firstTopic.id);
    expect(phys.units.first.topics.length, 2);

    // Delete track
    expect(store.deleteTrack(tr.id), true);
    expect(store.tracks.any((t) => t.id == tr.id), false);
  });

  testWidgets('Syllabus empty state shows Create First Track and opens Manual/CSV/JSON/Custom', (tester) async {
    SharedPreferences.setMockInitialValues({'pace_onboarding_done': true});
    final store = PaceStore();
    await store.init();
    store.continueOffline();
    store.setTab(1);

    await tester.pumpWidget(ElvyntraPaceApp(store: store));
    await tester.pumpAndSettle();

    expect(find.text('No syllabus tracks yet'), findsOneWidget);
    await tester.tap(find.text('Create First Track'));
    await tester.pumpAndSettle();

    expect(find.text('Manual'), findsOneWidget);
    expect(find.text('CSV'), findsOneWidget);
    expect(find.text('JSON'), findsOneWidget);

    // Select Custom stage preset and verify custom stage builder renders
    await tester.tap(find.text('V / R / Q (Video · Revision · Practice)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom stages…').last);
    await tester.pumpAndSettle();
    expect(find.text('Add custom stage'), findsOneWidget);
    expect(find.text('Stage 1 label'), findsOneWidget);
  });

  testWidgets('Settings removes export option and includes Legal pages', (tester) async {
    SharedPreferences.setMockInitialValues({'pace_onboarding_done': true});
    final store = PaceStore();
    await store.init();
    store.continueOffline();
    store.setTab(3);

    await tester.pumpWidget(ElvyntraPaceApp(store: store));
    await tester.pumpAndSettle();

    expect(find.text('Import Data'), findsNothing);
    expect(find.text('Ring tone'), findsNothing);
    expect(find.text('Import & Export Data'), findsNothing);
    expect(find.text('Export JSON'), findsNothing);
    expect(find.text('Export PDF Report'), findsNothing);
    expect(find.text('Terms & Conditions'), findsOneWidget);
    expect(find.text('Privacy Policy'), findsOneWidget);
  });

  testWidgets('Legacy demo data is purged on init and signup enforces email OTP with show-password toggle', (tester) async {
    SharedPreferences.setMockInitialValues({
      'pace_onboarding_done': true,
      'pace_tracks': jsonEncode([
        {
          'id': 'trk-exam-prep',
          'title': 'Exam Prep',
          'description': 'Legacy demo',
          'weightByTime': true,
          'stages': [{'key': 'V', 'label': 'Video', 'shortLabel': 'V'}],
          'subjects': [],
        },
      ]),
      'pace_todos': jsonEncode([
        {'id': 'todo-seed-1', 'title': 'Watch ECG Fundamentals lecture'},
      ]),
      'pace_stages': ['top-ecg-1::V'],
    });
    final store = PaceStore();
    await store.init();
    expect(store.tracks, isEmpty);
    expect(store.todos, isEmpty);
    expect(store.completedStages, isEmpty);

    await tester.pumpWidget(ElvyntraPaceApp(store: store));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Show password'), findsOneWidget);
    await tester.tap(find.textContaining('Create account', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.text('Send Verification OTP'), findsOneWidget);
    expect(find.byTooltip('Show password'), findsOneWidget);
  });

  test('Universal JSON parser handles MBBS subject-array nested format with durations & auto-systems', () {
    final mbbsJson = jsonEncode([
      {
        'subject': 'Anatomy',
        'totalInfo': 'Total: 2 Units',
        'units': [
          {
            'unit': 'General Anatomy',
            'duration': '1h 11m (71 min)',
            'topics': ['How to Approach Anatomy', 'General Anatomy'],
          },
          {
            'unit': 'Cardiovascular System',
            'duration': '53m',
            'topics': ['Pericardium and Heart'],
          },
        ],
      },
      {
        'subject': 'Physiology',
        'totalInfo': 'Total: 1 Unit',
        'units': [
          {
            'unit': 'The Cardiovascular System',
            'duration': '2h',
            'topics': ['Cardiac Cycle', 'ECG and JVP'],
          },
        ],
      },
    ]);

    final preview = PaceImportExport.parseImport(filename: 'mbbs.json', content: mbbsJson);
    expect(preview.tracks.length, 1);
    expect(preview.tracks.first.subjects.length, 2);
    expect(preview.totalImportedTopics, 5);
    // 71 min / 2 topics = 36 min each
    expect(preview.tracks.first.subjects.first.units.first.topics.first.estMinutes, 36);
    // 53m / 1 topic = 53 min
    expect(preview.tracks.first.subjects.first.units[1].topics.first.estMinutes, 53);
    // Auto-systems detects cross-subject Cardiovascular!
    expect(preview.systemRules.any((r) => r.name.toLowerCase().contains('cardiovascular')), true);
  });

  test('Reminder trigger offset (10am - 5m = 9:55am) and custom snooze work accurately', () {
    final todo = PaceTodo(
      id: 'rem-1',
      title: 'Revise ECG',
      dueDate: '2027-01-05',
      dueTime: '10:00',
      reminderOffsetMins: 5,
      ringAlarm: true,
    );
    expect(todo.triggerDateTime, DateTime(2027, 1, 5, 9, 55));
    expect(formatReminderOffset(0), 'At exact due time');
    expect(formatReminderOffset(5), '5 min before');
    expect(formatReminderOffset(45), '45 min before');
    expect(formatReminderOffset(60), '1 hour before');

    final store = PaceStore()..addTodo(todo);
    expect(store.takeDueReminders(DateTime(2027, 1, 5, 9, 54)), isEmpty);
    final fired = store.takeDueReminders(DateTime(2027, 1, 5, 9, 55));
    expect(fired.length, 1);
    // Already fired, won't spam twice
    expect(store.takeDueReminders(DateTime(2027, 1, 5, 9, 56)), isEmpty);

    // Snooze 2 minutes moves trigger forward
    store.snoozeTodo('rem-1', 2);
    expect(todo.snoozeUntilMs, isNotNull);
  });

  testWidgets('PC Lock screen hides keypad by default and unlocks with physical keyboard digits', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    SharedPreferences.setMockInitialValues({});
    final store = PaceStore();
    await store.init();
    store.continueOffline();
    store.configureAppLock(enabled: true, pin: '4829');
    store.lockNow();

    await tester.pumpWidget(ElvyntraPaceApp(store: store));
    await tester.pumpAndSettle();

    expect(find.text('Show keypad'), findsOneWidget);
    expect(find.text('Type your 4-digit PIN using your keyboard'), findsOneWidget);

    for (final key in [
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit8,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit9,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(store.isLocked, false);
  });

  test('exportSingleTrackJson exports only that track, its rules, and its progress', () {
    final store = PaceStore();
    final t1 = PaceTrack(
      id: 'trk-a',
      title: 'Track A',
      description: 'First',
      stages: const [StageDef(key: 'L', label: 'Learn', shortLabel: 'L')],
      subjects: [
        PaceSubject(
          id: 's1',
          name: 'Sub 1',
          units: [
            PaceUnit(
              id: 'u1',
              name: 'Unit 1',
              topics: [PaceTopic(id: 'tp1', title: 'Topic 1', estMinutes: 30, phase: 1, tags: ['a'])],
            ),
          ],
        ),
      ],
    );
    final t2 = PaceTrack(
      id: 'trk-b',
      title: 'Track B',
      description: 'Second',
      stages: const [StageDef(key: 'L', label: 'Learn', shortLabel: 'L')],
      subjects: [
        PaceSubject(
          id: 's2',
          name: 'Sub 2',
          units: [
            PaceUnit(
              id: 'u2',
              name: 'Unit 2',
              topics: [PaceTopic(id: 'tp2', title: 'Topic 2', estMinutes: 30, phase: 1, tags: ['b'])],
            ),
          ],
        ),
      ],
    );
    store.addTrack(t1, autoRules: const [
      PaceSystemRule(id: 'r1', trackId: 'trk-a', name: 'Rule A', phase: 1, tags: ['a'], keywords: []),
    ]);
    store.addTrack(t2, autoRules: const [
      PaceSystemRule(id: 'r2', trackId: 'trk-b', name: 'Rule B', phase: 1, tags: ['b'], keywords: []),
    ]);
    store.toggleStage('tp1', 'L');
    store.toggleStage('tp2', 'L');

    final exported = jsonDecode(store.exportSingleTrackJson(t1)) as Map<String, dynamic>;
    expect((exported['tracks'] as List).length, 1);
    expect((exported['tracks'] as List).first['id'], 'trk-a');
    expect((exported['systemRules'] as List).length, 1);
    expect((exported['systemRules'] as List).first['id'], 'r1');
    expect(exported['completedStages'], ['tp1::L']);
  });

  test('compareSemver orders versions properly', () {
    expect(compareSemver('1.0.1', '1.0.0'), greaterThan(0));
    expect(compareSemver('1.0.10', '1.0.2'), greaterThan(0));
    expect(compareSemver('1.0.0', '1.0.0'), equals(0));
    expect(compareSemver('1.0.0', '1.1.0'), lessThan(0));
    expect(compareSemver('2.0', '1.9.9'), greaterThan(0));
  });

  testWidgets('Deleting the only track works from Syllabus Delete button', (tester) async {
    SharedPreferences.setMockInitialValues({'pace_onboarding_done': true});
    final store = PaceStore();
    await store.init();
    store.continueOffline();
    store.setTab(1);
    store.addTrack(
      PaceTrack(
        id: 'trk-only',
        title: 'Only Track',
        description: 'Single track test',
        weightByTime: false,
        stages: const [StageDef(key: 'L', label: 'Learn', shortLabel: 'L')],
        subjects: [
          PaceSubject(
            id: 's1',
            name: 'Sub 1',
            units: [
              PaceUnit(
                id: 'u1',
                name: 'Unit 1',
                topics: [PaceTopic(id: 'tp1', title: 'Topic 1', estMinutes: 20, phase: 1, tags: [])],
              ),
            ],
          ),
        ],
      ),
    );

    await tester.pumpWidget(ElvyntraPaceApp(store: store));
    await tester.pumpAndSettle();

    // No direct Edit or Delete buttons on the track strip — both live inside the 3-dot menu.
    expect(find.text('Edit track'), findsNothing);
    expect(find.text('Delete'), findsNothing);
    expect(find.byTooltip('Track options'), findsOneWidget);

    await tester.tap(find.byTooltip('Track options'));
    await tester.pumpAndSettle();
    expect(find.text('Edit track'), findsOneWidget);
    expect(find.text('Delete track'), findsOneWidget);

    await tester.tap(find.text('Delete track'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Track?'), findsOneWidget);
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();

    expect(store.tracks, isEmpty);
    expect(find.text('No syllabus tracks yet'), findsOneWidget);
  });
}
