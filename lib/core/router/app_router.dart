import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/auth_provider.dart';
import '../../features/auth/join_screen.dart';
import '../../features/auth/login_screen.dart';
import '../../features/notifications/notifications_screen.dart';
import '../../features/student/student_home_screen.dart';
import '../../features/student/student_materials_screen.dart';
import '../../features/student/student_payment_screen.dart';
import '../../features/student/student_progress_screen.dart';
import '../../features/student/student_schedule_screen.dart';
import '../../features/student/student_shell.dart';
import '../../features/tutor/attendance/attendance_screen.dart';
import '../../features/tutor/chatbot/chatbot_screen.dart';
import '../../features/tutor/home/tutor_home_screen.dart';
import '../../features/tutor/payments/payment_form_screen.dart';
import '../../features/tutor/payments/payments_screen.dart';
import '../../features/tutor/schedule/class_form_screen.dart';
import '../../features/tutor/schedule/schedule_screen.dart';
import '../../features/tutor/students/add_student_screen.dart';
import '../../features/tutor/students/student_profile_screen.dart';
import '../../features/tutor/students/students_screen.dart';
import '../../features/tutor/tutor_shell.dart';
import '../../models/app_user.dart';
import '../../models/payment.dart';

/// Paths used by the tutor area, so screens don't repeat string literals.
class TutorRoutes {
  static const home = '/tutor';
  static const students = '/tutor/students';
  static const schedule = '/tutor/schedule';
  static const payments = '/tutor/payments';
  static const chatbot = '/tutor/chatbot';
  static const addStudent = '/tutor/add-student';
  static String student(String id) => '/tutor/student/$id';
  static String editStudent(String id) => '/tutor/student/$id/edit';
  static const addClass = '/tutor/class/new';
  static String editClass(String id) => '/tutor/class/$id';
  static String attendance(String classId) =>
      '/tutor/class/$classId/attendance';

  static const _newPayment = '/tutor/payment/new';
  static String editPayment(String id) => '/tutor/payment/$id';

  /// Record payment, optionally for one student and fee month,
  /// e.g. /tutor/payment/new?student=s1&month=2026-12.
  static String recordPayment({String? studentId, FeeMonth? month}) {
    final query = [
      if (studentId != null) 'student=$studentId',
      if (month != null) 'month=$month',
    ];
    return query.isEmpty ? _newPayment : '$_newPayment?${query.join('&')}';
  }

  /// New class on [day], e.g. /tutor/class/new?date=2026-12-17.
  static String addClassOn(DateTime day) =>
      '$addClass?date=${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}

/// Paths of the student tabs.
abstract final class StudentRoutes {
  static const home = '/student';
  static const schedule = '/student/schedule';
  static const progress = '/student/progress';
  static const materials = '/student/materials';
  static const payment = '/student/payment';
}

/// Notifications (UI-12), used by both roles.
const notificationsRoute = '/notifications';

/// Where the router should send the user, or null to stay.
/// Kept as a plain function so it can be unit tested (TC-03).
String? redirectFor(AuthStatus status, AppUser? user, String location) {
  if (status == AuthStatus.unknown) {
    return location == '/splash' ? null : '/splash';
  }
  if (status == AuthStatus.unauthenticated || user == null) {
    // FR-02: new students may open the invite sign-up page.
    return location == '/login' || location == '/join' ? null : '/login';
  }

  // Authenticated: send each role to its own area (FR-01 acceptance:
  // a student can never reach tutor screens).
  final isTutor = user.isTutor;
  final home = isTutor ? TutorRoutes.home : '/student';
  if (location == '/login' || location == '/splash' || location == '/join') {
    return home;
  }
  if (location.startsWith('/tutor') && !isTutor) return home;
  if (location.startsWith('/student') && isTutor) return home;
  return null;
}

/// [clock] is "now" for the student tabs in tests; the app leaves it out.
GoRouter createRouter(AuthProvider auth, {DateTime Function()? clock}) {
  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: auth,
    redirect: (context, state) =>
        redirectFor(auth.status, auth.user, state.matchedLocation),
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const _SplashScreen()),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/join', builder: (_, _) => const JoinScreen()),

      GoRoute(
        path: notificationsRoute,
        builder: (_, _) => const NotificationsScreen(),
      ),

      // Full-screen tutor pages (no bottom navigation bar).
      GoRoute(
        path: TutorRoutes.addStudent,
        builder: (_, _) => const AddStudentScreen(),
      ),
      // Must come before /tutor/class/:id so "new" is not read as an id.
      GoRoute(
        path: TutorRoutes.addClass,
        builder: (_, state) => ClassFormScreen(
          initialDate:
              DateTime.tryParse(state.uri.queryParameters['date'] ?? ''),
        ),
      ),
      GoRoute(
        path: '/tutor/class/:id/attendance',
        builder: (_, state) =>
            AttendanceScreen(classId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/tutor/class/:id',
        builder: (_, state) =>
            ClassFormScreen(classId: state.pathParameters['id']!),
      ),
      // Must come before /tutor/payment/:id so "new" is not read as an id.
      GoRoute(
        path: TutorRoutes._newPayment,
        builder: (_, state) => PaymentFormScreen(
          studentId: state.uri.queryParameters['student'],
          month: _parseMonth(state.uri.queryParameters['month']),
        ),
      ),
      GoRoute(
        path: '/tutor/payment/:id',
        builder: (_, state) =>
            PaymentFormScreen(paymentId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/tutor/student/:id/edit',
        builder: (_, state) =>
            AddStudentScreen(studentId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/tutor/student/:id',
        builder: (_, state) =>
            StudentProfileScreen(studentId: state.pathParameters['id']!),
      ),

      // Student area with its own bottom navigation bar (read-only).
      StatefulShellRoute.indexedStack(
        builder: (_, _, navigationShell) =>
            StudentShell(navigationShell: navigationShell, clock: clock),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
              path: StudentRoutes.home,
              builder: (_, _) => const StudentHomeScreen(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: StudentRoutes.schedule,
              builder: (_, _) => const StudentScheduleScreen(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: StudentRoutes.progress,
              builder: (_, _) => const StudentProgressScreen(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: StudentRoutes.materials,
              builder: (_, _) => const StudentMaterialsScreen(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: StudentRoutes.payment,
              builder: (_, _) => const StudentPaymentScreen(),
            ),
          ]),
        ],
      ),

      // Tutor area with the bottom navigation bar. Each tab keeps its
      // own state when you switch between tabs.
      StatefulShellRoute.indexedStack(
        builder: (_, _, navigationShell) =>
            TutorShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
              path: TutorRoutes.home,
              builder: (_, _) => const TutorHomeScreen(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: TutorRoutes.students,
              builder: (_, _) => const StudentsScreen(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: TutorRoutes.schedule,
              builder: (_, _) => const ScheduleScreen(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: TutorRoutes.payments,
              builder: (_, _) => const PaymentsScreen(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: TutorRoutes.chatbot,
              builder: (_, _) => const ChatbotScreen(),
            ),
          ]),
        ],
      ),
    ],
  );
}

/// Reads "2026-12" from a link; null if missing or wrong.
FeeMonth? _parseMonth(String? value) {
  final parts = (value ?? '').split('-');
  if (parts.length != 2) return null;
  final year = int.tryParse(parts[0]);
  final month = int.tryParse(parts[1]);
  if (year == null || month == null || month < 1 || month > 12) return null;
  return FeeMonth(year, month);
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}
