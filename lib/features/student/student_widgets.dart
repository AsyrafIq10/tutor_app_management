import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/status_chip.dart';
import '../../models/attendance.dart';
import '../../models/class_session.dart';
import '../../models/payment.dart';
import '../auth/auth_provider.dart';
import '../tutor/payments/payment_status_chip.dart';
import 'student_portal_provider.dart';

/// One student tab: app bar, plus the loading, error and "not linked"
/// states; when the data is ready, a pull-to-refresh list built by
/// [children].
class StudentPage extends StatelessWidget {
  const StudentPage({
    super.key,
    required this.title,
    required this.children,
    this.actions,
  });

  final String title;
  final List<Widget>? actions;
  final List<Widget> Function(BuildContext context, StudentPortalProvider p)
      children;

  @override
  Widget build(BuildContext context) {
    final portal = context.watch<StudentPortalProvider>();
    return Scaffold(
      appBar: AppBar(title: Text(title), actions: actions),
      body: _body(context, portal),
    );
  }

  Widget _body(BuildContext context, StudentPortalProvider portal) {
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
      final name = context.watch<AuthProvider>().user?.name ?? '';
      return EmptyState(
        icon: Icons.link_off,
        title: 'Hi${name.isEmpty ? '' : ', $name'}',
        message: 'Your account is not linked to a student record yet. '
            'Please ask your tutor to link it.',
        actionLabel: 'Check again',
        onAction: portal.load,
      );
    }
    return RefreshIndicator(
      onRefresh: portal.load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: children(context, portal),
      ),
    );
  }
}

/// Section title with an optional "See all" link.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.onSeeAll});

  final String title;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textDark,
                  ),
            ),
          ),
          if (onSeeAll != null)
            TextButton(onPressed: onSeeAll, child: const Text('See all')),
        ],
      ),
    );
  }
}

/// A class with its date, time and place. Past classes show their
/// attendance; cancelled classes show "Cancelled".
class StudentClassTile extends StatelessWidget {
  const StudentClassTile({
    super.key,
    required this.session,
    required this.isPast,
    this.attendance,
    this.onTap,
  });

  final ClassSession session;
  final bool isPast;
  final AttendanceStatus? attendance;
  final VoidCallback? onTap;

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
        onTap: onTap,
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

/// Present / Late / Absent counts.
class AttendanceSummaryRow extends StatelessWidget {
  const AttendanceSummaryRow({super.key, required this.summary});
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
              Text(label, style: const TextStyle(color: AppColors.textMuted)),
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

/// Short "this month" card for the Home tab.
class ThisMonthSummaryCard extends StatelessWidget {
  const ThisMonthSummaryCard({super.key, required this.fee, this.onTap});

  final MonthFee fee;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final owing = !fee.isFullyPaid;
    final overdue = fee.status == PaymentStatus.overdue;
    return Card(
      color: overdue ? AppColors.warningSoft : AppColors.mintSoft,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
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
                  color: overdue ? AppColors.warning : AppColors.primary,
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
      ),
    );
  }
}

/// One month in the payment history.
class StudentMonthTile extends StatelessWidget {
  const StudentMonthTile({super.key, required this.fee});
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
