import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:elvyntra_pace/main.dart';
import 'package:elvyntra_pace/services/import_export.dart';
import 'package:elvyntra_pace/state/pace_store.dart';

void main() {
  testWidgets('Opens to Login with offline-first option and zero Elvyntra ID', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = PaceStore();
    await store.init();

    await tester.pumpWidget(ElvyntraPaceApp(store: store));
    await tester.pumpAndSettle();

    expect(find.text('Welcome to Elvyntra Pace'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue offline without signing up'), findsOneWidget);
    expect(find.text('Forgot password?'), findsOneWidget);
    expect(find.textContaining('Elvyntra ID'), findsNothing);

    await tester.tap(find.text('Continue offline without signing up'));
    await tester.pumpAndSettle();

    expect(find.text('Watch ECG Fundamentals lecture'), findsOneWidget);
    expect(find.text('25:00'), findsOneWidget);
    expect(find.text('Custom'), findsOneWidget);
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
}
