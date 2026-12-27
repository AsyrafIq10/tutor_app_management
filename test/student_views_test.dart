import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:tutor_app_management/data/attendance_repository.dart';
import 'package:tutor_app_management/data/class_repository.dart';
import 'package:tutor_app_management/data/download_store.dart';
import 'package:tutor_app_management/data/firestore/firestore_repositories.dart';
import 'package:tutor_app_management/data/material_repository.dart';
import 'package:tutor_app_management/data/notification_repository.dart';
import 'package:tutor_app_management/data/payment_repository.dart';
import 'package:tutor_app_management/data/progress_repository.dart';
import 'package:tutor_app_management/data/student_repository.dart';
import 'package:tutor_app_management/features/auth/auth_provider.dart';
import 'package:tutor_app_management/features/notifications/notifications_provider.dart';
import 'package:tutor_app_management/core/router/app_router.dart';
import 'package:tutor_app_management/features/student/student_portal_provider.dart';
import 'package:tutor_app_management/features/tutor/students/add_student_screen.dart';
import 'package:tutor_app_management/features/tutor/students/students_provider.dart';
import 'package:tutor_app_management/models/app_user.dart';
import 'package:tutor_app_management/models/attendance.dart';
import 'package:tutor_app_management/models/class_session.dart';
import 'package:tutor_app_management/models/enums.dart';
import 'package:tutor_app_management/models/payment.dart';
import 'package:tutor_app_management/services/auth_service.dart';
import 'package:tutor_app_management/services/network_check.dart';

class _MockAuthService extends Mock implements AuthService {}

/// The form's own scroll area (dropdowns add other Scrollables).
final _formScroll = find.descendant(
  of: find.byType(SingleChildScrollView),
  matching: find.byType(Scrollable),
).first;

/// "Now" for the student view tests: 8 Dec 2026, noon.
DateTime _now() => DateTime(2026, 12, 8, 12);

ClassSession _class(String id, int day, List<String> students,
        {bool cancelled = false}) =>
    ClassSession(
      id: id,
      title: 'Class $id',
      start: DateTime(2026, 12, day, 10),
      end: DateTime(2026, 12, day, 11),
      type: ClassType.group,
      location: 'Online',
      studentIds: students,
      isCancelled: cancelled,
    );

/// Aisyah (s3, RM 150, due 10th) has two past classes, one upcoming and
/// one upcoming cancelled class. c5 belongs to Daniel (s1) only.
List<ClassSession> _classes() => [
      _class('c1', 7, ['s3', 's1']),
      _class('c2', 5, ['s3']),
      _class('c3', 10, ['s3']),
      _class('c4', 12, ['s3'], cancelled: true),
      _class('c5', 6, ['s1']),
    ];

AttendanceRecord _rec(String classId, String student, AttendanceStatus s) =>
    AttendanceRecord(
      classId: classId,
      studentId: student,
      status: s,
      markedAt: DateTime(2026, 12, 7, 11),
    );

class _Repos {
  final students = MockStudentRepository(delay: Duration.zero);
  final classes = MockClassRepository(delay: Duration.zero, seed: _classes());
  final attendance = MockAttendanceRepository(delay: Duration.zero, seed: {
    'c1': [
      _rec('c1', 's3', AttendanceStatus.absent),
      _rec('c1', 's1', AttendanceStatus.present),
    ],
    'c5': [_rec('c5', 's1', AttendanceStatus.present)],
  });
  final payments = MockPaymentRepository(delay: Duration.zero, seed: [
    Payment(
      id: 'p1',
      studentId: 's3',
      year: 2026,
      month: 12,
      amount: 50,
      paidOn: DateTime(2026, 12, 2),
      recordedAt: DateTime(2026, 12, 2, 9),
      method: PaymentMethod.cash,
      isDeposit: true,
    ),
  ]);

  final progress = MockProgressRepository(
      delay: Duration.zero, seed: sampleProgress(_now()));

  final materials = MockMaterialRepository(
      delay: Duration.zero, seed: sampleMaterials(_now()));

  StudentPortalProvider portal(String? studentId) => StudentPortalProvider(
        studentId: studentId,
        students: students,
        classes: classes,
        attendance: attendance,
        payments: payments,
        progress: progress,
        materials: materials,
        clock: _now,
      );
}

void main() {
  group('AppUser.studentId', () {
    test('read from users/{uid}.studentId; blank means not linked', () {
      expect(
        AppUser.fromMap('u', {'role': 'Student', 'studentId': ' s3 '})!
            .studentId,
        's3',
      );
      expect(AppUser.fromMap('u', {'role': 'Student'})!.studentId, isNull);
      expect(
        AppUser.fromMap('u', {'role': 'Student', 'studentId': ''})!.studentId,
        isNull,
      );
    });
  });

  group('StudentPortalProvider (student\'s own data)', () {
    test('an account with no studentId is "not linked"', () async {
      final portal = _Repos().portal(null);
      await portal.load();
      expect(portal.notLinked, isTrue);
      expect(portal.student, isNull);
    });

    test('a studentId with no student record is "not linked"', () async {
      final portal = _Repos().portal('nobody');
      await portal.load();
      expect(portal.notLinked, isTrue);
    });

    test('loads only this student\'s classes, attendance and payments',
        () async {
      final portal = _Repos().portal('s3');
      await portal.load();
      expect(portal.error, isNull);
      expect(portal.student!.name, 'Aisyah Rahman');

      expect(portal.upcoming.map((c) => c.id), ['c3', 'c4']); // soonest first
      expect(portal.past.map((c) => c.id), ['c1', 'c2']); // newest first
      expect(portal.past.any((c) => c.id == 'c5'), isFalse); // Daniel's

      expect(portal.attendanceFor('c1'), AttendanceStatus.absent);
      expect(portal.attendanceFor('c2'), isNull); // not taken
      expect(portal.attendanceSummary.absent, 1);
      expect(portal.attendanceSummary.present, 0); // not Daniel's record

      expect(portal.thisMonth!.status, PaymentStatus.deposit);
      expect(portal.thisMonth!.remaining, 100);
      expect(portal.history.map((f) => f.month), [12, 11, 10, 9]);
    });
  });

  group('Student tabs with bottom navigation', () {
    Future<void> pump(WidgetTester tester, AppUser user) async {
      final repos = _Repos();
      final service = _MockAuthService();
      when(service.restoreSession).thenAnswer((_) async => user);
      final auth = AuthProvider(service);
      await auth.init();
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: auth),
          Provider<StudentRepository>.value(value: repos.students),
          Provider<ClassRepository>.value(value: repos.classes),
          Provider<AttendanceRepository>.value(value: repos.attendance),
          Provider<PaymentRepository>.value(value: repos.payments),
          Provider<ProgressRepository>.value(value: repos.progress),
          Provider<MaterialRepository>.value(value: repos.materials),
          Provider<DownloadStore>.value(value: MockDownloadStore()),
          Provider<NetworkCheck>.value(value: const NetworkCheck()),
          ChangeNotifierProvider(
              create: (_) => NotificationsProvider(
                  MockNotificationRepository(delay: Duration.zero), auth)),
        ],
        child: MaterialApp.router(
            routerConfig: createRouter(auth, clock: _now)),
      ));
      await tester.pumpAndSettle();
    }

    const aisyah = AppUser(
      uid: 'u3',
      name: 'Aisyah',
      email: 'a@x.com',
      role: UserRole.student,
      studentId: 's3',
    );

    Future<void> openTab(WidgetTester tester, String label) async {
      await tester.tap(find.descendant(
          of: find.byType(NavigationBar), matching: find.text(label)));
      await tester.pumpAndSettle();
    }

    testWidgets('each tab shows only the student\'s own data, read-only',
        (tester) async {
      await pump(tester, aisyah);

      // Home: greeting, next class, this month, latest note.
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('Hi, Aisyah'), findsOneWidget);
      expect(find.text('Class c3'), findsOneWidget); // next class
      expect(find.text('Fee for December 2026'), findsOneWidget);
      await tester.scrollUntilVisible(
          find.textContaining('Tones much better today'), 200);
      expect(find.text('Latest progress note'), findsOneWidget);
      expect(find.textContaining('measure words'), findsNothing); // Daniel's

      // Schedule: upcoming (with cancelled) and past attendance.
      await openTab(tester, 'Schedule');
      expect(find.text('My schedule'), findsOneWidget);
      expect(find.text('Class c3'), findsOneWidget);
      expect(find.text('Cancelled'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Not taken'), 200);
      expect(find.text('Absent'), findsWidgets);
      expect(find.text('Class c5'), findsNothing); // not hers

      // Progress: all her notes, no "Add note".
      await openTab(tester, 'Progress');
      expect(find.text('My progress'), findsOneWidget);
      expect(find.text('Greetings and numbers'), findsOneWidget);
      expect(find.text('Add entry'), findsNothing);

      // Materials: only hers (a tone chart and a video), no delete.
      await openTab(tester, 'Materials');
      expect(find.text('Tone chart'), findsOneWidget);
      expect(find.text('Mandarin tones explained'), findsOneWidget);
      expect(find.text('Pinyin Tone Chart'), findsNothing); // Daniel's
      expect(find.text('Upload'), findsNothing);
      expect(find.byType(PopupMenuButton<String>), findsNothing);

      // Payment: the card from the design.
      await openTab(tester, 'Payment');
      expect(find.text('My payment'), findsOneWidget);
      expect(find.text('December 2026'), findsOneWidget);
      expect(find.text('Deposit'), findsOneWidget);
      expect(find.text('RM 150'), findsOneWidget);
      expect(find.text('Monthly fee for group classes'), findsOneWidget);
      expect(find.text('RM 50 paid · RM 100 still to pay'), findsOneWidget);
      expect(find.text('10 December 2026'), findsOneWidget);
      expect(
          find.text(
              'Your tutor updates this page once your payment is received.'),
          findsOneWidget);
      expect(find.text('Payment history'), findsOneWidget);

      // Read-only everywhere: no add, edit or record buttons.
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
      expect(find.text('Record payment'), findsNothing);
    });

    testWidgets('"See all" on Home opens the matching tab', (tester) async {
      await pump(tester, aisyah);
      await tester.tap(find.text('See all').first); // Next class
      await tester.pumpAndSettle();
      expect(find.text('My schedule'), findsOneWidget);
      await openTab(tester, 'Home');
      await tester.tap(find.text('Fee for December 2026'));
      await tester.pumpAndSettle();
      expect(find.text('My payment'), findsOneWidget);
    });

    testWidgets('an unlinked account asks the student to contact the tutor',
        (tester) async {
      await pump(
        tester,
        const AppUser(
          uid: 'u9',
          name: 'New',
          email: 'n@x.com',
          role: UserRole.student,
        ),
      );
      expect(find.textContaining('not linked to a student record'),
          findsOneWidget);
      await openTab(tester, 'Payment');
      expect(find.textContaining('not linked to a student record'),
          findsOneWidget);
    });
  });

  group('Edit student (FR-04, BR-10)', () {
    late StudentsProvider students;

    Future<void> openEdit(WidgetTester tester, String id) async {
      students = StudentsProvider(MockStudentRepository(delay: Duration.zero));
      final router = GoRouter(routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('Profile')),
        ),
        GoRoute(
          path: '/edit',
          builder: (_, _) => AddStudentScreen(studentId: id),
        ),
      ]);
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: students,
        child: MaterialApp.router(routerConfig: router),
      ));
      router.push('/edit');
      await tester.pumpAndSettle();
    }

    Finder field(String label) => find.widgetWithText(TextFormField, label);

    Future<void> save(WidgetTester tester) async {
      await tester.scrollUntilVisible(find.text('Save changes'), 300,
          scrollable: _formScroll);
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
    }

    testWidgets('fields are pre-filled and changes are saved', (tester) async {
      await openEdit(tester, 's1');
      expect(find.text('Edit student'), findsOneWidget);
      expect(tester.widget<TextFormField>(field('Full name')).controller!.text,
          'Daniel Lim');
      expect(tester.widget<TextFormField>(field('Monthly fee')).controller!.text,
          '240');

      await tester.enterText(field('Monthly fee'), '260');
      await save(tester);

      // Its own name is not a duplicate (BR-03 ignores itself).
      expect(find.text('Student already exists'), findsNothing);
      expect(find.text('Changes saved'), findsOneWidget);
      expect(find.text('Profile'), findsOneWidget);
      expect(students.byId('s1')!.monthlyFee, 260);
    });

    testWidgets('BR-03 renaming to another student\'s name warns',
        (tester) async {
      await openEdit(tester, 's1');
      await tester.enterText(field('Full name'), 'kevin  WONG');
      await save(tester);
      expect(find.text('Student already exists'), findsOneWidget);
    });

    testWidgets('BR-10 make inactive after confirming; history is kept',
        (tester) async {
      await openEdit(tester, 's1');
      await tester.scrollUntilVisible(find.text('Active'), 300,
          scrollable: _formScroll);
      await tester.tap(find.text('Active'));
      await tester.pumpAndSettle();
      await save(tester);

      expect(find.text('Make Daniel Lim inactive?'), findsOneWidget);
      await tester.tap(find.text('Make inactive'));
      await tester.pumpAndSettle();

      expect(find.text('Changes saved'), findsOneWidget);
      expect(students.byId('s1')!.isActive, isFalse); // record still there
      expect(students.active.any((s) => s.id == 's1'), isFalse);
    });

    testWidgets('an unknown student id shows "Student not found"',
        (tester) async {
      await openEdit(tester, 'nope');
      expect(find.text('Student not found'), findsOneWidget);
    });
  });

  group('Firestore reads for the student view', () {
    test('student fetchById / update, classes and attendance for a student',
        () async {
      final db = FakeFirebaseFirestore();
      final students = FirestoreStudentRepository(db);
      final classes = FirestoreClassRepository(db);
      final attendance = FirestoreAttendanceRepository(db);

      final added = await students.add(
          (await MockStudentRepository(delay: Duration.zero).fetchAll())
              .first);
      await students.update(added.copyWith(isActive: false));
      expect((await students.fetchById(added.id))!.isActive, isFalse);
      expect(await students.fetchById('nope'), isNull);
      expect(() => students.update(added.copyWith(id: 'nope')),
          throwsA(isA<StateError>()));

      final c1 = await classes.add(_class('', 7, ['s3', 's1']));
      final c2 = await classes.add(_class('', 9, ['s1']));
      expect((await classes.fetchForStudent('s3')).map((c) => c.id),
          [c1.id]);

      await attendance.saveForClass(c1.id, [
        _rec(c1.id, 's3', AttendanceStatus.late),
        _rec(c1.id, 's1', AttendanceStatus.present),
      ]);
      final mine = await attendance.fetchForStudent('s3', [c1.id, c2.id]);
      expect(mine.single.status, AttendanceStatus.late);
      expect(mine.single.studentId, 's3');
    });
  });
}
