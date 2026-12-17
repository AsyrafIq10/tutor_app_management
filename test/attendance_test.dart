import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:tutor_app_management/data/attendance_repository.dart';
import 'package:tutor_app_management/data/class_repository.dart';
import 'package:tutor_app_management/data/student_repository.dart';
import 'package:tutor_app_management/features/tutor/attendance/attendance_provider.dart';
import 'package:tutor_app_management/features/tutor/attendance/attendance_screen.dart';
import 'package:tutor_app_management/features/tutor/schedule/class_card.dart';
import 'package:tutor_app_management/features/tutor/schedule/schedule_provider.dart';
import 'package:tutor_app_management/features/tutor/students/students_provider.dart';
import 'package:tutor_app_management/models/attendance.dart';
import 'package:tutor_app_management/models/class_session.dart';
import 'package:tutor_app_management/models/enums.dart';

/// A group class with Daniel (s1), Kevin (s2) and Aisyah (s3).
final _class = ClassSession(
  id: 'k1',
  title: 'HSK 2 Group',
  start: DateTime(2026, 12, 17, 10),
  end: DateTime(2026, 12, 17, 11),
  type: ClassType.group,
  location: 'Online',
  studentIds: const ['s1', 's2', 's3'],
);

AttendanceRecord _rec(
  String student,
  AttendanceStatus status, {
  String classId = 'k1',
}) => AttendanceRecord(
  classId: classId,
  studentId: student,
  status: status,
  markedAt: DateTime(2026, 12, 17, 11),
);

void main() {
  group('AttendanceProvider', () {
    late MockAttendanceRepository repo;
    late AttendanceProvider attendance;

    setUp(() {
      repo = MockAttendanceRepository(
        delay: Duration.zero,
        seed: {
          'old': [_rec('s1', AttendanceStatus.absent, classId: 'old')],
        },
      );
      attendance = AttendanceProvider(
        repo,
        clock: () => DateTime(2026, 12, 17, 11, 5),
      );
    });

    test('TC-15 (logic) saving twice keeps one record per student', () async {
      await attendance.save('k1', {
        's1': AttendanceStatus.present,
        's2': AttendanceStatus.absent,
        's3': AttendanceStatus.late,
      });
      await attendance.save('k1', {
        's1': AttendanceStatus.present,
        's2': AttendanceStatus.present,
        's3': AttendanceStatus.late,
      });

      final saved = await repo.fetchForClass('k1');
      expect(saved, hasLength(3));
      expect(
        saved.firstWhere((r) => r.studentId == 's2').status,
        AttendanceStatus.present,
      );
      expect(saved.first.markedAt, DateTime(2026, 12, 17, 11, 5));
    });

    test(
      'TC-45 (logic) the summary flags absent students for follow-up',
      () async {
        await attendance.save('k1', {
          's1': AttendanceStatus.present,
          's2': AttendanceStatus.absent,
          's3': AttendanceStatus.late,
        });
        final summary = attendance.summaryFor('k1')!;
        expect((summary.present, summary.late, summary.absent), (1, 1, 1));
        expect(summary.needsFollowUp, isTrue);
      },
    );

    test('summaries load once per class; no attendance gives null', () async {
      await attendance.loadForClasses(['old', 'k1']);
      expect(attendance.summaryFor('old')!.absent, 1);
      expect(attendance.summaryFor('k1'), isNull);
      expect(attendance.recordsFor('k1'), isEmpty);

      // Changes made elsewhere are not fetched again until the class is
      // opened, so the call stays cheap.
      await repo.saveForClass('k1', [_rec('s1', AttendanceStatus.present)]);
      await attendance.loadForClasses(['k1']);
      expect(attendance.summaryFor('k1'), isNull);
      await attendance.loadForClass('k1');
      expect(attendance.summaryFor('k1')!.present, 1);
    });

    test('a record for another class is refused by the repository', () {
      expect(
        () => repo.saveForClass('k1', [
          _rec('s1', AttendanceStatus.present, classId: 'other'),
        ]),
        throwsArgumentError,
      );
    });
  });

  group('Attendance screen', () {
    late MockAttendanceRepository repo;

    Future<void> pumpApp(
      WidgetTester tester, {
      Map<String, List<AttendanceRecord>> seed = const {},
    }) async {
      repo = MockAttendanceRepository(delay: Duration.zero, seed: seed);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: Builder(
                builder: (context) => ClassCard(
                  session: _class,
                  onAttendance: () => context.push('/attendance'),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/attendance',
            builder: (_, _) => const AttendanceScreen(classId: 'k1'),
          ),
        ],
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(
              create: (_) =>
                  StudentsProvider(MockStudentRepository(delay: Duration.zero)),
            ),
            ChangeNotifierProvider(
              create: (_) => ScheduleProvider(
                MockClassRepository(delay: Duration.zero, seed: [_class]),
              ),
            ),
            ChangeNotifierProvider(create: (_) => AttendanceProvider(repo)),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('TC-NF-04 a normal class is marked in 2 taps', (tester) async {
      await pumpApp(tester);

      await tester.tap(find.text('Attendance')); // tap 1
      await tester.pumpAndSettle();
      expect(find.textContaining('Everyone starts as Present'), findsOneWidget);
      await tester.tap(find.text('Save attendance')); // tap 2
      await tester.pumpAndSettle();

      // runAsync: the mock's small delay needs real time in widget tests.
      final saved = (await tester.runAsync(() => repo.fetchForClass('k1')))!;
      expect(saved, hasLength(3));
      expect(saved.every((r) => r.status == AttendanceStatus.present), isTrue);
      expect(find.text('Attendance saved'), findsOneWidget);
      // Back on the card, which now shows the result.
      expect(find.text('Attendance taken'), findsOneWidget);
    });

    testWidgets(
      'TC-15 Present, Absent, Late then save: one record per student and '
      'a saved message',
      (tester) async {
        await pumpApp(tester);
        await tester.tap(find.text('Attendance'));
        await tester.pumpAndSettle();

        Future<void> mark(String name, String status) async {
          final row = find.ancestor(
            of: find.text(name),
            matching: find.byType(Card),
          );
          final button = find.descendant(of: row, matching: find.text(status));
          await tester.ensureVisible(button);
          await tester.tap(button);
          await tester.pump();
        }

        await mark('Kevin Wong', 'Absent');
        await mark('Aisyah Rahman', 'Late');

        // TC-45: the absent student is flagged.
        final kevinRow = find.ancestor(
          of: find.text('Kevin Wong'),
          matching: find.byType(Card),
        );
        expect(
          find.descendant(of: kevinRow, matching: find.text('Follow up')),
          findsOneWidget,
        );
        expect(find.text('1 present · 1 late · 1 absent'), findsOneWidget);

        await tester.tap(find.text('Save attendance'));
        await tester.pumpAndSettle();

        final saved = {
          for (final r in (await tester.runAsync(
            () => repo.fetchForClass('k1'),
          ))!)
            r.studentId: r.status,
        };
        expect(saved, {
          's1': AttendanceStatus.present,
          's2': AttendanceStatus.absent,
          's3': AttendanceStatus.late,
        });
        expect(
          find.text('Attendance saved. 1 absent to follow up'),
          findsOneWidget,
        );
        expect(find.text('1 absent · follow up'), findsOneWidget);
      },
    );

    testWidgets('opening again shows the saved marks and "Update"', (
      tester,
    ) async {
      await pumpApp(
        tester,
        seed: {
          'k1': [
            _rec('s1', AttendanceStatus.present),
            _rec('s2', AttendanceStatus.absent),
            _rec('s3', AttendanceStatus.present),
          ],
        },
      );
      // The card has no summary until its screen loads it.
      await tester.tap(find.text('Attendance'));
      await tester.pumpAndSettle();

      expect(find.text('Update attendance'), findsOneWidget);
      expect(find.textContaining('Everyone starts as Present'), findsNothing);
      expect(find.text('2 present · 0 late · 1 absent'), findsOneWidget);
    });
  });
}
