import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:tutor_app_management/data/class_repository.dart';
import 'package:tutor_app_management/data/student_repository.dart';
import 'package:tutor_app_management/features/tutor/schedule/class_form_screen.dart';
import 'package:tutor_app_management/features/tutor/schedule/schedule_provider.dart';
import 'package:tutor_app_management/features/tutor/students/students_provider.dart';
import 'package:tutor_app_management/models/class_session.dart';
import 'package:tutor_app_management/models/enums.dart';

final _day = DateTime(2026, 12, 17);

/// Existing class on the test day: 10:00 to 11:30 am.
final _existing = ClassSession(
  id: 'x1',
  title: 'HSK 1 Group',
  start: DateTime(2026, 12, 17, 10),
  end: DateTime(2026, 12, 17, 11, 30),
  type: ClassType.group,
  location: 'Online',
  studentIds: const ['s3'],
);

/// Opens the form on [_day] (default time 10:00 to 11:00 am).
Future<ScheduleProvider> _openForm(WidgetTester tester,
    {List<ClassSession> seed = const []}) async {
  final schedule = ScheduleProvider(
    MockClassRepository(delay: Duration.zero, seed: seed),
    clock: () => DateTime(2026, 12, 16, 9),
  );
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('Home'))),
    GoRoute(
      path: '/new',
      builder: (_, _) => ClassFormScreen(initialDate: _day),
    ),
  ]);

  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider(
        create: (_) =>
            StudentsProvider(MockStudentRepository(delay: Duration.zero)),
      ),
      ChangeNotifierProvider.value(value: schedule),
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
  router.push('/new');
  await tester.pumpAndSettle();
  return schedule;
}

Future<void> _fillAndSave(WidgetTester tester) async {
  await tester.enterText(find.byType(TextFormField).at(0), 'HSK 2 Private');
  await tester.enterText(find.byType(TextFormField).at(1), 'Home studio');
  final chip = find.widgetWithText(FilterChip, 'Daniel Lim');
  await tester.scrollUntilVisible(chip, 200,
      scrollable: find.byType(Scrollable).first);
  await tester.tap(chip);
  await tester.pump();
  await _tapSave(tester);
}

Future<void> _tapSave(WidgetTester tester) async {
  final save = find.text('Save class');
  await tester.scrollUntilVisible(save, 200,
      scrollable: find.byType(Scrollable).first);
  await tester.tap(save);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('TC-11 a valid class is saved and appears in the schedule',
      (tester) async {
    final schedule = await _openForm(tester);
    await _fillAndSave(tester);

    expect(find.text('Home'), findsOneWidget); // form closed
    expect(find.text('Class added'), findsOneWidget);
    final saved = schedule.classesOn(_day).single;
    expect(saved.title, 'HSK 2 Private');
    expect(saved.start, DateTime(2026, 12, 17, 10));
    expect(saved.studentIds, ['s1']);
    expect(saved.hasConflict, isFalse);
  });

  testWidgets('empty form shows the required-field messages', (tester) async {
    final schedule = await _openForm(tester);
    await _tapSave(tester);

    expect(find.text('Enter a class title'), findsOneWidget);
    expect(find.text('Enter a location'), findsOneWidget);
    expect(find.text('Choose at least one student'), findsOneWidget);
    expect(schedule.revision, 0);
  });

  testWidgets('TC-13 overlapping class shows a warning naming the class',
      (tester) async {
    await _openForm(tester, seed: [_existing]);
    await _fillAndSave(tester);

    expect(find.text('Time clash'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('HSK 1 Group (10:00 AM – 11:30 AM)'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('TC-44 "Save anyway" saves the class with the conflict recorded',
      (tester) async {
    final schedule = await _openForm(tester, seed: [_existing]);
    await _fillAndSave(tester);
    await tester.tap(find.text('Save anyway'));
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsOneWidget);
    final saved =
        schedule.classesOn(_day).firstWhere((c) => c.title == 'HSK 2 Private');
    expect(saved.conflictIds, ['x1']);
  });

  testWidgets('"Change time" keeps the form open and saves nothing',
      (tester) async {
    final schedule = await _openForm(tester, seed: [_existing]);
    await _fillAndSave(tester);
    await tester.tap(find.text('Change time'));
    await tester.pumpAndSettle();

    expect(find.text('Add class'), findsOneWidget); // still on the form
    expect(schedule.revision, 0); // nothing was saved
  });

  Future<void> tapStudent(WidgetTester tester, String name) async {
    final chip = find.widgetWithText(FilterChip, name);
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();
  }

  testWidgets('a one-to-one student cannot share a class', (tester) async {
    final schedule = await _openForm(tester);
    await tester.enterText(find.byType(TextFormField).at(0), 'HSK 2');
    await tester.enterText(find.byType(TextFormField).at(1), 'Home studio');
    await tapStudent(tester, 'Daniel Lim');
    await tapStudent(tester, 'Aisyah Rahman');

    // The message shows at once, before Save.
    final error = find.textContaining('Daniel Lim is registered for one-to-one');
    expect(error, findsOneWidget);
    await _tapSave(tester);
    expect(schedule.revision, 0); // nothing was saved

    await tapStudent(tester, 'Aisyah Rahman'); // take the other student out
    expect(error, findsNothing);
    await _tapSave(tester);
    expect(schedule.classesOn(_day).single.studentIds, ['s1']);
  });

  testWidgets('changing the type to one-to-one checks the students again',
      (tester) async {
    await _openForm(tester);
    await tapStudent(tester, 'Aisyah Rahman');
    await tapStudent(tester, 'Mei Ling Tan');
    const message = 'Choose only one student for a one-to-one class';
    expect(find.text(message), findsNothing);

    await tester.ensureVisible(find.text('Group'));
    await tester.tap(find.text('Group'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('One-to-one').last);
    await tester.pumpAndSettle();
    expect(find.text(message), findsOneWidget);
  });
}
