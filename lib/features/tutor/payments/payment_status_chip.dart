import 'package:flutter/material.dart';

import '../../../core/widgets/status_chip.dart';
import '../../../models/payment.dart';

/// Paid / Deposit / Unpaid / Overdue chip with one colour per status.
class PaymentStatusChip extends StatelessWidget {
  const PaymentStatusChip(this.status, {super.key});

  final PaymentStatus status;

  @override
  Widget build(BuildContext context) {
    final (tone, icon) = switch (status) {
      PaymentStatus.paid => (StatusTone.mint, Icons.check_circle_outline),
      PaymentStatus.deposit => (StatusTone.neutral, Icons.pie_chart_outline),
      PaymentStatus.unpaid => (StatusTone.neutral, Icons.schedule),
      PaymentStatus.overdue => (StatusTone.error, Icons.warning_amber_rounded),
    };
    return StatusChip(label: status.label, tone: tone, icon: icon);
  }
}
