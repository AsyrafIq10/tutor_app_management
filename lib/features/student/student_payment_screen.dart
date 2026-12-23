import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/empty_state.dart';
import '../../models/enums.dart';
import '../../models/payment.dart';
import '../tutor/payments/payment_status_chip.dart';
import 'student_widgets.dart';

/// Student Payment tab (FR-11, read-only): this month's fee card, a note
/// that the tutor records payments, then earlier months.
class StudentPaymentScreen extends StatelessWidget {
  const StudentPaymentScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return StudentPage(
      title: 'My payment',
      children: (context, portal) {
        final current = portal.thisMonth;
        final earlier = [
          for (final f in portal.history)
            if (current == null ||
                f.year != current.year ||
                f.month != current.month)
              f,
        ];
        return [
          if (current == null)
            const EmptyState(
              compact: true,
              icon: Icons.receipt_long_outlined,
              title: 'No fee for this month',
            )
          else
            MonthFeeCard(
                fee: current, classType: portal.student!.classType),
          const SizedBox(height: 16),
          const _InfoNote(),
          const SizedBox(height: 24),
          const SectionHeader('Payment history'),
          if (earlier.isEmpty)
            const EmptyState(
              compact: true,
              icon: Icons.history,
              title: 'No earlier months yet',
            )
          else
            for (final f in earlier) StudentMonthTile(fee: f),
        ];
      },
    );
  }
}

/// The big card from the design: month, status, fee, class type and due
/// date. A part-paid month also shows what is paid and what is left.
class MonthFeeCard extends StatelessWidget {
  const MonthFeeCard({super.key, required this.fee, required this.classType});

  final MonthFee fee;
  final ClassType classType;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(monthYear(fee.dueDate),
                      style:
                          text.bodyMedium?.copyWith(color: AppColors.textMuted)),
                ),
                PaymentStatusChip(fee.status),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              formatRm(fee.fee),
              style: text.displaySmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.textDark,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Monthly fee for ${classType.label.toLowerCase()} classes',
              style: text.bodyMedium?.copyWith(color: AppColors.textMuted),
            ),
            if (fee.isFullyPaid) ...[
              const SizedBox(height: 8),
              Text('Paid in full. Thank you!',
                  style: text.bodyMedium?.copyWith(
                      color: AppColors.primary, fontWeight: FontWeight.w600)),
            ] else if (fee.paid > 0) ...[
              const SizedBox(height: 8),
              Text(
                '${formatRm(fee.paid)} paid · '
                '${formatRm(fee.remaining)} still to pay',
                style: text.bodyMedium?.copyWith(
                    color: AppColors.textDark, fontWeight: FontWeight.w600),
              ),
            ],
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Divider(height: 1),
            ),
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.mintSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.calendar_today_outlined,
                      color: AppColors.primary, size: 22),
                ),
                const SizedBox(width: 12),
                // Expanded lets large text wrap (D-06).
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Due date',
                          style: text.bodySmall
                              ?.copyWith(color: AppColors.textMuted)),
                      Text(
                        DateFormat('d MMMM yyyy', 'en_US').format(fee.dueDate),
                        style: text.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.textDark),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoNote extends StatelessWidget {
  const _InfoNote();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.mintSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle_outline, color: AppColors.textDark),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Your tutor updates this page once your payment is received.',
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: AppColors.textDark),
            ),
          ),
        ],
      ),
    );
  }
}
