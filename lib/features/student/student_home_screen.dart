import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/initials_avatar.dart';
import '../../core/widgets/status_chip.dart';
import '../../data/attendance_repository.dart';
import '../../data/class_repository.dart';
import '../../data/payment_repository.dart';
import '../../data/student_repository.dart';
import '../../models/attendance.dart';
import '../../models/class_session.dart';
import '../../models/payment.dart';
import '../auth/auth_provider.dart';
import '../tutor/payments/payment_status_chip.dart';
import '../tutor/progress/progress_notes.dart';
import 'student_portal_provider.dart';

/// The student's own read-only view (FR-01 Student role): this month's
/// fee, upcoming classes, attendance, progress notes (FR-16) and payment
/// history.
class StudentHomeScreen extends StatelessWidget {
  const StudentHomeScreen({super.key, this.clock});

  /// "Now" for tests; the real app uses the phone's clock.
  final DateTime Function()? clock;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (context) => StudentPortalProvider(
        studentId: context.read<AuthProvider>().user?.studentId,
        students: context.read<StudentRepository>(),
        classes: context.read<ClassRepository>(),
        attendance: context.read<AttendanceRepository>(),
        payments: context.read<PaymentRepository>(),
        clock: clock,
      ),
      child: _StudentHomeView(clock: clock),
    );
  }
}

class _StudentHomeView extends StatefulWidget {
  const _StudentHomeView({this.clock});

  final DateTime Function()? clock;

  @override
  State<_StudentHomeView> createState() => _StudentHomeViewState();
}

class _StudentHomeViewState extends State<_StudentHomeView> {
  @override
  void initState() {
    super.initState();
    // Start loading after this build, not during it.
    Future.microtask(context.read<StudentPortalProvider>().ensureLoaded);
  }

  @override
  Widget build(BuildContext context) {
    final portal = context.watch<StudentPortalProvider>();
    final user = context.watch<AuthProvider>().user;

    return Scaffold(
      appBar: AppBar(
        title: const Text('TutorIQ'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () => context.read<AuthProvider>().signOut(),
          ),
        ],
      ),
      body: _body(portal, user?.name ?? ''),
    );
  }

  Widget _body(StudentPortalProvider portal, String accountName) {
    if (!portal.loaded && portal.error == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (portal.error != null && !portal.loaded) {
      return EmptyState(
        icon: Icons.cloud_off_outlined,
        title: portal.error!,
        actionLabel: 'Try again',
        onAction: portal.load,
      );
    }
    if (portal.notLinked) {
      return EmptyState(
        icon: Icons.link_off,
        title: 'Hi${accountName.isEmpty ? '' : ', $accountName'}',
        message: 'Your account is not linked to a student record yet. '
            'Please ask your tutor to link it.',
        actionLabel: 'Check again',
        onAction: portal.load,
      );
    }

    final student = portal.student!;
    final text = Theme.of(context).textTheme;
    final heading = text.titleMedium?.copyWith(
      fontWeight: FontWeight.w700,
      color: AppColors.textDark,
    );
    const gap = SizedBox(height: 20);

    return RefreshIndicator(
      onRefresh: portal.load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              InitialsAvatar(initials: student.initials, size: 52),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Hi, ${student.name.split(' ').first}',
                      style: text.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textDark,
                      ),
                    ),
                    Text(
                      '${student.level} · ${student.classType.label}',
                      style:
                          text.bodyMedium?.copyWith(color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          gap,
          if (portal.thisMonth case final fee?) ...[
            _ThisMonthCard(fee: fee),
            gap,
          ],
          Text('Upcoming classes', style: heading),
          const SizedBox(height: 8),
          if (portal.upcoming.isEmpty)
            const EmptyState(
              compact: true,
              icon: Icons.event_available_outlined,
              title: 'No upcoming classes',
            )
          else
            for (final c in portal.upcoming)
              _ClassTile(session: c, isPast: false),
          gap,
          Text('Attendance', style: heading),
          const SizedBox(height: 8),
          if (portal.past.isEmpty)
            const EmptyState(
              compact: true,
              icon: Icons.fact_check_outlined,
              title: 'No past classes yet',
            )
          else ...[
            _AttendanceSummaryRow(summary: portal.attendanceSummary),
            const SizedBox(height: 8),
            for (final c in portal.past)
              _ClassTile(
                session: c,
                isPast: true,
                attendance: portal.attendanceFor(c.id),
              ),
          ],
          gap,
          ProgressNotes(
            student: student,
            readOnly: true,
            clock: widget.clock,
          ),
          gap,
          Text('Payment history', style: heading),
          const SizedBox(height: 8),
          if (portal.history.isEmpty)
            const EmptyState(
              compact: true,
              icon: Icons.receipt_long_outlined,
              title: 'No payment history yet',
            )
          else
            for (final f in portal.history) _MonthTile(fee: f),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

class _ThisMonthCard extends StatelessWidget {
  const _ThisMonthCard({required this.fee});
  final MonthFee fee;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final owing = !fee.isFullyPaid;
    return Card(
      color: fee.status == PaymentStatus.overdue
          ? AppColors.warningSoft
          : AppColors.mintSoft,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Fee for ${monthYear(fee.dueDate)}',
                    style: text.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textDark,
                    ),
                  ),
                ),
                PaymentStatusChip(fee.status),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              owing ? formatRm(fee.remaining) : formatRm(fee.fee),
              style: text.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: fee.status == PaymentStatus.overdue
                    ? AppColors.warning
                    : AppColors.primary,
              ),
            ),
            Text(
              owing
                  ? '${fee.paid > 0 ? '${formatRm(fee.paid)} paid · ' : ''}'
                      'still to pay, due ${shortDate(fee.dueDate)}'
                  : 'Paid in full. Thank you!',
              style: text.bodySmall?.copyWith(color: AppColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

class _ClassTile extends StatelessWidget {
  const _ClassTile({
    required this.session,
    required this.isPast,
    this.attendance,
  });

  final ClassSession session;

  /// Past classes show their attendance chip.
  final bool isPast;
  final AttendanceStatus? attendance;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final Widget? chip = session.isCancelled
        ? const StatusChip(label: 'Cancelled', tone: StatusTone.neutral)
        : !isPast
            ? null
            : switch (attendance) {
                AttendanceStatus.present =>
                  const StatusChip(label: 'Present', tone: StatusTone.mint),
                AttendanceStatus.late =>
                  const StatusChip(label: 'Late', tone: StatusTone.warning),
                AttendanceStatus.absent =>
                  const StatusChip(label: 'Absent', tone: StatusTone.error),
                null => const StatusChip(
                    label: 'Not taken', tone: StatusTone.neutral),
              };
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: const Icon(Icons.event_outlined, color: AppColors.primary),
        title: Text(
          session.title,
          style: const TextStyle(
            color: AppColors.textDark,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          '${shortDate(session.start)} · '
          '${timeRange(session.start, session.end)}\n${session.location}',
          style: text.bodySmall?.copyWith(color: AppColors.textMuted),
        ),
        isThreeLine: true,
        trailing: chip,
      ),
    );
  }
}

class _AttendanceSummaryRow extends StatelessWidget {
  const _AttendanceSummaryRow({required this.summary});
  final AttendanceSummary summary;

  @override
  Widget build(BuildContext context) {
    Widget count(String label, int n, Color color) => Expanded(
          child: Column(
            children: [
              Text(
                '$n',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
              ),
              Text(label,
                  style: const TextStyle(color: AppColors.textMuted)),
            ],
          ),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            count('Present', summary.present, AppColors.primary),
            count('Late', summary.late, AppColors.warning),
            count('Absent', summary.absent, AppColors.error),
          ],
        ),
      ),
    );
  }
}

class _MonthTile extends StatelessWidget {
  const _MonthTile({required this.fee});
  final MonthFee fee;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        title: Text(
          monthYear(fee.dueDate),
          style: const TextStyle(
            color: AppColors.textDark,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          fee.isFullyPaid
              ? '${formatRm(fee.paid)} paid'
              : '${formatRm(fee.paid)} of ${formatRm(fee.fee)} paid · '
                  '${formatRm(fee.remaining)} remaining',
        ),
        trailing: PaymentStatusChip(fee.status),
      ),
    );
  }
}
