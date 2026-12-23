import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../data/attendance_repository.dart';
import '../../data/class_repository.dart';
import '../../data/download_store.dart';
import '../../data/material_repository.dart';
import '../../data/payment_repository.dart';
import '../../data/progress_repository.dart';
import '../../data/student_repository.dart';
import '../../services/network_check.dart';
import '../auth/auth_provider.dart';
import '../materials/downloads_provider.dart';
import 'student_portal_provider.dart';

/// Tab order of the student bottom navigation bar.
abstract final class StudentTabs {
  static const home = 0;
  static const schedule = 1;
  static const progress = 2;
  static const materials = 3;
  static const payment = 4;
}

/// Opens another student tab (does nothing outside the tab frame, e.g. in
/// a test that shows one tab on its own).
void goToStudentTab(BuildContext context, int tab) =>
    StatefulNavigationShell.maybeOf(context)?.goBranch(tab);

/// The student area frame: the current tab plus the bottom navigation bar.
/// The student's data is loaded once here and shared by all tabs.
class StudentShell extends StatelessWidget {
  const StudentShell({super.key, required this.navigationShell, this.clock});

  final StatefulNavigationShell navigationShell;

  /// "Now" for tests; the real app uses the phone's clock.
  final DateTime Function()? clock;

  @override
  Widget build(BuildContext context) {
    return StudentPortalScope(
      clock: clock,
      child: Scaffold(
        body: navigationShell,
        bottomNavigationBar: NavigationBar(
          selectedIndex: navigationShell.currentIndex,
          onDestinationSelected: (index) => navigationShell.goBranch(
            index,
            initialLocation: index == navigationShell.currentIndex,
          ),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.calendar_month_outlined),
              selectedIcon: Icon(Icons.calendar_month),
              label: 'Schedule',
            ),
            NavigationDestination(
              icon: Icon(Icons.trending_up),
              label: 'Progress',
            ),
            NavigationDestination(
              icon: Icon(Icons.folder_open_outlined),
              selectedIcon: Icon(Icons.folder),
              label: 'Materials',
            ),
            NavigationDestination(
              icon: Icon(Icons.request_quote_outlined),
              selectedIcon: Icon(Icons.request_quote),
              label: 'Payment',
            ),
          ],
        ),
      ),
    );
  }
}

/// Creates the [StudentPortalProvider] and [DownloadsProvider] for the
/// signed-in student and starts loading. Kept for the life of the student area.
class StudentPortalScope extends StatefulWidget {
  const StudentPortalScope({super.key, required this.child, this.clock});

  final Widget child;
  final DateTime Function()? clock;

  @override
  State<StudentPortalScope> createState() => _StudentPortalScopeState();
}

class _StudentPortalScopeState extends State<StudentPortalScope> {
  late final StudentPortalProvider _portal = StudentPortalProvider(
    studentId: context.read<AuthProvider>().user?.studentId,
    students: context.read<StudentRepository>(),
    classes: context.read<ClassRepository>(),
    attendance: context.read<AttendanceRepository>(),
    payments: context.read<PaymentRepository>(),
    progress: context.read<ProgressRepository>(),
    materials: context.read<MaterialRepository>(),
    clock: widget.clock,
  );
  late final DownloadsProvider _downloads = DownloadsProvider(
    owner: context.read<AuthProvider>().user?.uid ?? '',
    store: context.read<DownloadStore>(),
    materials: context.read<MaterialRepository>(),
    network: context.read<NetworkCheck>(),
  );

  @override
  void initState() {
    super.initState();
    // Start loading after this build, not during it.
    Future.microtask(_portal.ensureLoaded);
  }

  @override
  void dispose() {
    _portal.dispose();
    _downloads.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: _portal),
          // Nullable type: the viewer also opens for the tutor, who has none.
          ChangeNotifierProvider<DownloadsProvider?>.value(value: _downloads),
          ChangeNotifierProvider<DownloadsProvider>.value(value: _downloads),
        ],
        child: widget.child,
      );
}
