import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../models/payment.dart';
import '../../../models/student.dart';
import 'payment_status_chip.dart';
import 'payments_provider.dart';

/// FR-11 (TC-18): a student's payment history, newest month first, with
/// each month's status. Tap a payment to edit or delete it.
class PaymentHistory extends StatefulWidget {
  const PaymentHistory({
    super.key,
    required this.student,
    this.showYearTotal = false,
  });

  final Student student;

  /// Show the "Total paid this year" card above the list (profile tab).
  final bool showYearTotal;

  @override
  State<PaymentHistory> createState() => _PaymentHistoryState();
}

class _PaymentHistoryState extends State<PaymentHistory> {
  late Future<List<MonthFee>> _history;
  int _seenRevision = -1;

  void _reloadIfChanged(PaymentsProvider payments) {
    if (payments.revision == _seenRevision) return;
    _seenRevision = payments.revision;
    _history = payments.historyFor(widget.student);
  }

  @override
  Widget build(BuildContext context) {
    // Reload after a payment is saved, edited or deleted.
    _reloadIfChanged(context.watch<PaymentsProvider>());
    final text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Payment history',
                style: text.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textDark,
                ),
              ),
            ),
            if (widget.student.isActive)
              TextButton.icon(
                onPressed: () => context.push(
                    TutorRoutes.recordPayment(studentId: widget.student.id)),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Record'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<MonthFee>>(
          future: _history,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snap.hasError) {
              return EmptyState(
                compact: true,
                icon: Icons.cloud_off_outlined,
                title: 'Could not load payments',
                actionLabel: 'Try again',
                onAction: () => setState(() => _seenRevision = -1),
              );
            }
            final months = snap.data!;
            if (months.isEmpty) {
              return const EmptyState(
                compact: true,
                icon: Icons.receipt_long_outlined,
                title: 'No payment history yet',
              );
            }
            final year = DateTime.now().year;
            final paidThisYear = months
                .where((m) => m.year == year)
                .fold<double>(0, (sum, m) => sum + m.paid);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.showYearTotal) ...[
                  _YearTotalCard(
                      paid: paidThisYear, student: widget.student),
                  const SizedBox(height: 16),
                ],
                for (final fee in months)
                  _MonthCard(fee: fee, canRecord: widget.student.isActive),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _MonthCard extends StatelessWidget {
  const _MonthCard({required this.fee, required this.canRecord});

  final MonthFee fee;
  final bool canRecord;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: AppColors.textMuted);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: fee.status == PaymentStatus.overdue ? AppColors.errorSoft : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    monthYear(fee.dueDate),
                    style: text.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textDark,
                    ),
                  ),
                ),
                PaymentStatusChip(fee.status),
                const SizedBox(width: 8),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              fee.isFullyPaid
                  ? '${formatRm(fee.paid)} paid'
                  : '${formatRm(fee.paid)} of ${formatRm(fee.fee)} paid · '
                      '${formatRm(fee.remaining)} remaining · '
                      'due ${shortDate(fee.dueDate)}',
              style: muted,
            ),
            for (final p in fee.payments)
              ListTile(
                contentPadding: const EdgeInsets.only(right: 8),
                dense: true,
                leading: Icon(
                  p.method == PaymentMethod.qr
                      ? Icons.qr_code_2
                      : Icons.payments_outlined,
                  color: AppColors.primary,
                ),
                title: Text(
                  '${formatRm(p.amount)}${p.isDeposit ? ' · Deposit' : ''}',
                  style: const TextStyle(color: AppColors.textDark),
                ),
                subtitle: Text(
                  '${p.method.label} · ${shortDate(p.paidOn)}'
                  '${p.note.isEmpty ? '' : ' · ${p.note}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (p.receiptPath != null)
                      const Icon(Icons.receipt_long_outlined,
                          size: 18, color: AppColors.textMuted),
                    const Icon(Icons.chevron_right,
                        color: AppColors.textMuted),
                  ],
                ),
                onTap: () => context.push(TutorRoutes.editPayment(p.id)),
              ),
            if (!fee.isFullyPaid && canRecord)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => context.push(TutorRoutes.recordPayment(
                    studentId: fee.student.id,
                    month: FeeMonth(fee.year, fee.month),
                  )),
                  child: Text(fee.paid > 0 ? 'Pay the rest' : 'Record payment'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// "Total paid this year" with the student's monthly fee and due day.
class _YearTotalCard extends StatelessWidget {
  const _YearTotalCard({required this.paid, required this.student});

  final double paid;
  final Student student;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Total paid this year',
                style: text.bodySmall?.copyWith(color: AppColors.textMuted)),
            const SizedBox(height: 2),
            Text(
              formatRm(paid),
              style: text.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.textDark,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${formatRm(student.monthlyFee)} a month · due on the '
              '${ordinal(student.dueDay)}',
              style: text.bodySmall?.copyWith(color: AppColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}
