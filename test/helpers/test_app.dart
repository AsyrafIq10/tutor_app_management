import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:tutor_app_management/core/router/app_router.dart';
import 'package:tutor_app_management/core/theme/app_theme.dart';
import 'package:tutor_app_management/data/ai_repository.dart';
import 'package:tutor_app_management/data/attendance_repository.dart';
import 'package:tutor_app_management/data/class_repository.dart';
import 'package:tutor_app_management/data/download_store.dart';
import 'package:tutor_app_management/data/invite_repository.dart';
import 'package:tutor_app_management/data/material_repository.dart';
import 'package:tutor_app_management/data/notification_repository.dart';
import 'package:tutor_app_management/data/payment_repository.dart';
import 'package:tutor_app_management/data/progress_repository.dart';
import 'package:tutor_app_management/data/sample_data.dart';
import 'package:tutor_app_management/data/student_repository.dart';
import 'package:tutor_app_management/features/auth/auth_provider.dart';
import 'package:tutor_app_management/features/notifications/notifications_provider.dart';
import 'package:tutor_app_management/features/notifications/push_listener.dart';
import 'package:tutor_app_management/features/tutor/attendance/attendance_provider.dart';
import 'package:tutor_app_management/features/tutor/payments/payments_provider.dart';
import 'package:tutor_app_management/features/tutor/schedule/schedule_provider.dart';
import 'package:tutor_app_management/features/tutor/students/students_provider.dart';
import 'package:tutor_app_management/models/app_user.dart';
import 'package:tutor_app_management/models/app_notification.dart';
import 'package:tutor_app_management/models/class_session.dart';
import 'package:tutor_app_management/models/enums.dart';
import 'package:tutor_app_management/models/payment.dart';
import 'package:tutor_app_management/services/auth_service.dart';
import 'package:tutor_app_management/services/network_check.dart';
import 'package:tutor_app_management/services/push_service.dart';

import 'fake_push.dart';

class _MockAuthService extends Mock implements AuthService {}

class _OnlineNetwork implements NetworkCheck {
  @override
  Future<bool> isOnline() async => true;
}

/// "Now" in these tests: 8 Dec 2026, noon.
final testNow = DateTime(2026, 12, 8, 12);

const testTutor = AppUser(
  uid: 't1',
  name: 'Cath',
  email: 'cath@example.com',
  role: UserRole.tutor,
);

/// Linked to Aisyah Rahman (s3, RM 150 a month, due on the 10th).
const testStudent = AppUser(
  uid: 'u3',
  name: 'Aisyah',
  email: 'aisyah@example.com',
  role: UserRole.student,
  studentId: 's3',
);

/// Only for the fake login in these tests.
const testPassword = 'test-password';

/// The whole app (real screens, router and theme) on in-memory data.
class TestApp {
  TestApp({
    this.signedInAs,
    List<ClassSession>? classes,
    List<Payment>? payments,
    MaterialRepository? materials,
    List<AppNotification> notifications = const [],
    FakePush? push,
  })  : classes = MockClassRepository(
            delay: Duration.zero, seed: classes ?? sampleClasses(testNow)),
        payments = MockPaymentRepository(
            delay: Duration.zero, seed: payments ?? samplePayments(testNow)),
        materials = materials ??
            MockMaterialRepository(
                delay: Duration.zero, seed: sampleMaterials(testNow)),
        notifications = MockNotificationRepository(
            delay: Duration.zero, seed: notifications),
        push = push ?? FakePush();

  /// Null starts at the login screen.
  final AppUser? signedInAs;
  final students = MockStudentRepository(delay: Duration.zero);
  final MockClassRepository classes;
  final MockPaymentRepository payments;
  final MaterialRepository materials;
  final MockNotificationRepository notifications;
  final FakePush push;
  late final GoRouter router;

  Future<void> pump(WidgetTester tester) async {
    final service = _MockAuthService();
    when(service.restoreSession).thenAnswer((_) async => signedInAs);
    when(service.signOut).thenAnswer((_) async {});
    when(() => service.signIn(any(), any())).thenAnswer((call) async {
      final [email, password] = call.positionalArguments;
      for (final user in [testTutor, testStudent]) {
        if (user.email == email && password == testPassword) return user;
      }
      throw const AuthException(
          AuthErrorType.invalidCredentials, 'Invalid email or password.');
    });
    final auth = AuthProvider(service, push: push);
    // A tap that starts the app comes before the saved login is read.
    if (!push.launchedByTap) await auth.init();
    router = createRouter(auth, clock: () => testNow);
    addTearDown(router.dispose);

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: auth),
        Provider<StudentRepository>.value(value: students),
        Provider<ClassRepository>.value(value: classes),
        Provider<PaymentRepository>.value(value: payments),
        Provider<AttendanceRepository>.value(
            value: MockAttendanceRepository(
                delay: Duration.zero, seed: sampleAttendance(testNow))),
        Provider<MaterialRepository>.value(value: materials),
        Provider<DownloadStore>.value(value: MockDownloadStore()),
        Provider<NetworkCheck>.value(value: _OnlineNetwork()),
        Provider<AiRepository>.value(
            value: MockAiRepository(delay: Duration.zero)),
        Provider<InviteRepository>.value(
            value: MockInviteRepository(delay: Duration.zero)),
        Provider<ProgressRepository>.value(
            value: MockProgressRepository(
                delay: Duration.zero, seed: sampleProgress(testNow))),
        Provider<SampleDataService?>.value(value: null),
        Provider<PushService?>.value(value: push),
        ChangeNotifierProvider(
            create: (_) => NotificationsProvider(notifications, auth)),
        ChangeNotifierProvider(create: (_) => StudentsProvider(students)),
        ChangeNotifierProvider(
            create: (_) => ScheduleProvider(classes, clock: () => testNow)),
        ChangeNotifierProvider(
            create: (c) => AttendanceProvider(c.read<AttendanceRepository>(),
                clock: () => testNow)),
        ChangeNotifierProvider(
            create: (_) =>
                PaymentsProvider(payments, students, clock: () => testNow)),
      ],
      child:
          MaterialApp.router(
        theme: AppTheme.light,
        routerConfig: router,
        builder: (_, child) => PushListener(router: router, child: child!),
      ),
    ));
    if (push.launchedByTap) {
      await tester.pump();
      await auth.init();
    }
    await tester.pumpAndSettle();
  }
}

/// Uses a phone-sized screen (in dp) for this test.
void usePhoneScreen(WidgetTester tester, {Size size = const Size(360, 800)}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

/// Taps a tab in the bottom navigation bar.
Future<void> openTab(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(
      of: find.byType(NavigationBar), matching: find.text(label)));
  await tester.pumpAndSettle();
}

/// Fills in the Add student form and taps Save.
Future<void> addStudent(
  WidgetTester tester, {
  required String name,
  required String phone,
  required String fee,
}) async {
  Finder field(String label) => find.widgetWithText(TextFormField, label);
  Future<void> type(String label, String value) async {
    await tester.ensureVisible(field(label));
    await tester.enterText(field(label), value);
    await tester.pumpAndSettle();
  }

  Future<void> choose(String label, String option) async {
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(option).last);
    await tester.pumpAndSettle();
  }

  await type('Full name', name);
  await type('Contact number', phone);
  await choose('Age group', AgeGroup.teen.label);
  await choose('Level', 'HSK 1');
  await choose('Class type', ClassType.group.label);
  await type('Monthly fee', fee);
  await tester.ensureVisible(find.text('Save student'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Save student'));
  await tester.pumpAndSettle();
}
