import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'data/ai_repository.dart';
import 'data/attendance_repository.dart';
import 'data/class_repository.dart';
import 'data/download_store.dart';
import 'data/firestore/firestore_repositories.dart';
import 'data/notification_repository.dart';
import 'data/payment_repository.dart';
import 'data/invite_repository.dart';
import 'data/material_repository.dart';
import 'data/progress_repository.dart';
import 'data/sample_data.dart';
import 'data/student_repository.dart';
import 'features/auth/auth_provider.dart';
import 'features/notifications/notifications_provider.dart';
import 'features/notifications/push_listener.dart';
import 'features/tutor/attendance/attendance_provider.dart';
import 'features/tutor/payments/payments_provider.dart';
import 'features/tutor/schedule/schedule_provider.dart';
import 'features/tutor/students/students_provider.dart';
import 'firebase_options.dart'; // created by `flutterfire configure`
import 'services/auth_service.dart';
import 'services/network_check.dart';
import 'services/push_service.dart';

/// Run with `--dart-define=MOCK_DATA=true` to use the in-memory sample
/// data instead of Firestore (handy for trying screens; nothing is saved).
const useMockData = bool.fromEnvironment('MOCK_DATA');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  final db = FirebaseFirestore.instance;
  // If the network drops while getting a file, give up after 30 seconds
  // (the default is 10 minutes).
  FirebaseStorage.instance
      .setMaxDownloadRetryTime(const Duration(seconds: 30));
  final PushService? push = useMockData ? null : FcmPushService(db);
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => AuthProvider(AuthService(), push: push)..init(),
        ),
        Provider<PushService?>.value(value: push),
        // Repositories: Firestore (real, saved data) or the in-memory
        // mocks. Screens only know the interfaces, so they do not change.
        Provider<StudentRepository>(
          create: (_) => useMockData
              ? MockStudentRepository()
              : FirestoreStudentRepository(db),
        ),
        Provider<ClassRepository>(
          create: (_) => useMockData
              ? MockClassRepository()
              : FirestoreClassRepository(db),
        ),
        Provider<PaymentRepository>(
          create: (_) => useMockData
              ? MockPaymentRepository()
              : FirestorePaymentRepository(db),
        ),
        Provider<AttendanceRepository>(
          create: (_) => useMockData
              ? MockAttendanceRepository()
              : FirestoreAttendanceRepository(db),
        ),
        Provider<MaterialRepository>(
          create: (_) => useMockData
              ? MockMaterialRepository()
              : FirestoreMaterialRepository(db, FirebaseStorage.instance),
        ),
        // Materials the student saved on this phone (NFR-SUS-01).
        Provider<DownloadStore>(
          create: (_) => useMockData
              ? MockDownloadStore()
              : FileDownloadStore(getApplicationSupportDirectory),
        ),
        Provider<NetworkCheck>.value(value: const NetworkCheck()),
        Provider<AiRepository>(
          create: (_) => useMockData
              ? MockAiRepository()
              : FunctionsAiRepository(
                  FirebaseFunctions.instanceFor(region: 'asia-southeast1')),
        ),
        Provider<InviteRepository>(
          create: (_) => useMockData
              ? MockInviteRepository()
              : FirestoreInviteRepository(db),
        ),
        Provider<ProgressRepository>(
          create: (_) => useMockData
              ? MockProgressRepository()
              : FirestoreProgressRepository(db),
        ),
        Provider<NotificationRepository>(
          create: (_) => useMockData
              ? MockNotificationRepository()
              : FirestoreNotificationRepository(db),
        ),
        // "Load sample data" on an empty Students tab (Firestore only).
        Provider<SampleDataService?>.value(
          value: useMockData ? null : FirestoreSampleData(db),
        ),
        ChangeNotifierProvider(
          create: (context) =>
              StudentsProvider(context.read<StudentRepository>()),
        ),
        ChangeNotifierProvider(
          create: (context) =>
              ScheduleProvider(context.read<ClassRepository>()),
        ),
        ChangeNotifierProvider(
          create: (context) =>
              AttendanceProvider(context.read<AttendanceRepository>()),
        ),
        ChangeNotifierProvider(
          create: (context) => PaymentsProvider(
            context.read<PaymentRepository>(),
            context.read<StudentRepository>(),
          ),
        ),
        ChangeNotifierProvider(
          create: (context) => NotificationsProvider(
            context.read<NotificationRepository>(),
            context.read<AuthProvider>(),
          ),
        ),
      ],
      child: const TutorIQApp(),
    ),
  );
}

class TutorIQApp extends StatefulWidget {
  const TutorIQApp({super.key});

  @override
  State<TutorIQApp> createState() => _TutorIQAppState();
}

class _TutorIQAppState extends State<TutorIQApp> {
  late final GoRouter _router = createRouter(context.read<AuthProvider>());

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'TutorIQ',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      routerConfig: _router,
      builder: (_, child) => PushListener(router: _router, child: child!),
    );
  }
}
