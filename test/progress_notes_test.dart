import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:tutor_app_management/data/firestore/firestore_mappers.dart';
import 'package:tutor_app_management/data/firestore/firestore_repositories.dart';
import 'package:tutor_app_management/data/progress_repository.dart';
import 'package:tutor_app_management/features/tutor/progress/progress_notes.dart';
import 'package:tutor_app_management/models/enums.dart';
import 'package:tutor_app_management/models/progress_entry.dart';
import 'package:tutor_app_management/models/student.dart';

DateTime _now() => DateTime(2026, 12, 21, 15);

final _aisyah = Student(
  id: 's3',
  name: 'Aisyah Rahman',
  phone: '017-889 1023',
  ageGroup: AgeGroup.child,
  level: 'Beginner',
  classType: ClassType.group,
  monthlyFee: 150,
  dueDay: 10,
  createdAt: DateTime(2026, 9, 1),
);

ProgressEntry _entry(String student, DateTime lesson, String note) =>
    ProgressEntry(
      id: '',
      studentId: student,
      lessonDate: lesson,
      note: note,
      createdAt: lesson.add(const Duration(hours: 18)),
    );

Future<MockProgressRepository> _pump(WidgetTester tester,
    {bool readOnly = false, List<ProgressEntry>? seed}) async {
  final repo = MockProgressRepository(
      delay: Duration.zero, seed: seed ?? sampleProgress(_now()));
  await tester.pumpWidget(Provider<ProgressRepository>.value(
    value: repo,
    child: MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ProgressNotes(
              student: _aisyah, readOnly: readOnly, clock: _now),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  group('Progress notes on the profile (FR-15)', () {
    testWidgets('shows only this student\'s notes, newest lesson first',
        (tester) async {
      await _pump(tester);
      final cards = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .where((t) => t.contains('Tones') || t.contains('greetings'))
          .toList();
      expect(cards.first, contains('Tones much better today'));
      expect(cards.last, contains('greetings'));
      expect(find.textContaining('measure words'), findsNothing); // Daniel's
      expect(find.text('Sun, 20 Dec 2026'), findsOneWidget); // 1 day ago
    });

    testWidgets('add a note: empty is refused, then saved and shown first',
        (tester) async {
      final repo = await _pump(tester);
      await tester.tap(find.text('Add note'));
      await tester.pumpAndSettle();
      expect(find.text('Progress note for Aisyah Rahman'), findsOneWidget);
      expect(find.text('Monday, 21 December 2026'), findsOneWidget);
      expect(find.text('Notes cannot be edited or deleted after saving.'),
          findsOneWidget);

      await tester.enterText(find.byType(TextFormField), '   ');
      await tester.tap(find.text('Save note'));
      await tester.pumpAndSettle();
      expect(find.text('Write a progress note'), findsOneWidget);

      await tester.enterText(
          find.byType(TextFormField), '  Wrote 10 new characters.  ');
      await tester.tap(find.text('Save note'));
      await tester.pumpAndSettle();

      expect(find.text('Progress note saved'), findsOneWidget);
      expect(find.text('Wrote 10 new characters.'), findsOneWidget);
      final saved = await tester.runAsync(() => repo.fetchForStudent('s3'));
      final mine = saved!.firstWhere((e) => e.note.startsWith('Wrote'));
      expect(mine.note, 'Wrote 10 new characters.'); // trimmed
      expect(mine.lessonDate, DateTime(2026, 12, 21));
      expect(mine.createdAt, _now());
    });

    testWidgets('read-only (student view) has no "Add note"', (tester) async {
      await _pump(tester, readOnly: true);
      expect(find.text('Add note'), findsNothing);
      expect(find.textContaining('Tones much better today'), findsOneWidget);
    });

    testWidgets('no notes shows the empty state', (tester) async {
      await _pump(tester, seed: []);
      expect(find.text('No progress notes yet'), findsOneWidget);
    });
  });

  group('Firestore progress repository', () {
    test('add and read back one student\'s notes; mapper round trip',
        () async {
      final db = FakeFirebaseFirestore();
      final repo = FirestoreProgressRepository(db);
      final saved = await repo.add(
          _entry('s3', DateTime(2026, 12, 20), 'Tones much better'));
      await repo.add(_entry('s1', DateTime(2026, 12, 19), 'Measure words'));
      expect(saved.id, isNotEmpty);

      final notes = await repo.fetchForStudent('s3');
      expect(notes.single.note, 'Tones much better');
      expect(notes.single.lessonDate, DateTime(2026, 12, 20));

      final map = FirestoreMappers.progressToMap(saved);
      expect(map.keys,
          unorderedEquals(['studentId', 'lessonDate', 'note', 'createdAt']));
    });
  });
}
