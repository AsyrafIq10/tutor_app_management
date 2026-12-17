import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/initials_avatar.dart';
import '../../../models/payment.dart';
import 'payment_status_chip.dart';
import 'payments_provider.dart';

/// FR-10 to FR-12: the Payments tab. One month at a time, with a summary
/// and filter chips (All, Paid, Deposit, Unpaid, Overdue).
class PaymentsScreen extends StatefulWidget {
  const PaymentsScreen({super.key});

  @override
  State<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends State<PaymentsScreen> {
  @override
  void initState() {
    super.initState();
    // Start loading after this build, not during it.
    Future.microtask(context.read<PaymentsProvider>().ensureLoaded);
  }

  void _record([MonthFee? fee]) {
    final payments = context.read<PaymentsProvider>();
    context.push(TutorRoutes.recordPayment(
      studentId: fee?.student.id,
      month: fee == null ? payments.month : FeeMonth(fee.year, fee.month),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final payments = context.watch<PaymentsProvider>();

    return Scaffold(
      appBar: AppBar(title: const Text('Payments')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _record,
        icon: const Icon(Icons.add),
        label: const Text('Record payment'),
      ),
      body: Column(
        children: [
          _MonthSwitcher(payments: payments),
          if (payments.monthLoaded) ...[
            _SummaryCard(payments: payments),
            _FilterChips(payments: payments),
          ],
          Expanded(child: _buildList(payments)),
        ],
      ),
    );
  }

  Widget _buildList(PaymentsProvider payments) {
    if (!payments.monthLoaded && payments.error == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (payments.error != null && !payments.monthLoaded) {
      return EmptyState(
        icon: Icons.cloud_off_outlined,
        title: payments.error!,
        actionLabel: 'Try again',
        onAction: payments.load,
      );
    }
    if (payments.rows.isEmpty) {
      return EmptyState(
        icon: Icons.people_outline,
        title: 'No students for ${monthYear(payments.month.firstDay)}',
        message: 'Active students added by this month appear here.',
      );
    }
    final list = payments.visible;
    if (list.isEmpty) {
      return EmptyState(
        icon: Icons.filter_alt_off_outlined,
        title: 'No ${payments.filter.label.toLowerCase()} payments',
        message: 'Nothing matches this filter in '
            '${monthYear(payments.month.firstDay)}.',
        actionLabel: 'Show all',
        onAction: () => payments.setFilter(PaymentFilter.all),
      );
    }
    return RefreshIndicator(
      onRefresh: payments.load,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
        itemCount: list.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, i) => _FeeRow(
          fee: list[i],
          onTap: () => context.push(TutorRoutes.student(list[i].student.id)),
          onRecord: list[i].isFullyPaid ? null : () => _record(list[i]),
        ),
      ),
    );
  }
}

class _MonthSwitcher extends StatelessWidget {
  const _MonthSwitcher({required this.payments});
  final PaymentsProvider payments;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Previous month',
            onPressed: payments.previousMonth,
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: Text(
              monthYear(payments.month.firstDay),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textDark,
                  ),
            ),
          ),
          IconButton(
            tooltip: 'Next month',
            onPressed: payments.canGoNext ? payments.nextMonth : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.payments});
  final PaymentsProvider payments;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget figure(String label, double amount, Color color) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: text.bodySmall?.copyWith(color: AppColors.textMuted)),
              const SizedBox(height: 2),
              Text(
                formatRm(amount),
                style: text.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700, color: color),
              ),
            ],
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              figure('Collected', payments.collected, AppColors.primary),
              figure('Outstanding', payments.outstanding,
                  payments.outstanding > 0
                      ? AppColors.warning
                      : AppColors.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterChips extends StatelessWidget {
  const _FilterChips({required this.payments});
  final PaymentsProvider payments;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          for (final f in PaymentFilter.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text('${f.label} (${payments.countFor(f)})'),
                selected: payments.filter == f,
                onSelected: (_) => payments.setFilter(f),
              ),
            ),
        ],
      ),
    );
  }
}

class _FeeRow extends StatelessWidget {
  const _FeeRow({required this.fee, required this.onTap, this.onRecord});

  final MonthFee fee;
  final VoidCallback onTap;
  final VoidCallback? onRecord;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final dueText = 'due ${shortDate(fee.dueDate)}';
    final detail = switch (fee.status) {
      PaymentStatus.paid => '${formatRm(fee.paid)} paid',
      PaymentStatus.unpaid => '${formatRm(fee.fee)} · $dueText',
      _ when fee.paid > 0 => '${formatRm(fee.paid)} of ${formatRm(fee.fee)} · '
          '${formatRm(fee.remaining)} left · $dueText',
      _ => '${formatRm(fee.fee)} · $dueText',
    };

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
          child: Row(
            children: [
              InitialsAvatar(initials: fee.student.initials, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            fee.student.name,
                            style: text.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: AppColors.textDark,
                            ),
                          ),
                        ),
                        PaymentStatusChip(fee.status),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(detail,
                        style: text.bodySmall
                            ?.copyWith(color: AppColors.textMuted)),
                  ],
                ),
              ),
              if (onRecord != null)
                IconButton(
                  tooltip: 'Record payment for ${fee.student.name}',
                  onPressed: onRecord,
                  icon: const Icon(Icons.add_card_outlined,
                      color: AppColors.primary),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
