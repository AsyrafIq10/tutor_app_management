import 'student.dart';

enum PaymentStatus {
  paid('Paid'),
  unpaid('Unpaid'),
  overdue('Overdue');

  const PaymentStatus(this.label);
  final String label;
}

/// FR-10: one recorded payment.
class Payment {
  const Payment({
    required this.id,
    required this.studentId,
    required this.year,
    required this.month,
    required this.amount,
    required this.paidAt,
    this.isDeposit = false,
  });

  final String id;
  final String studentId;

  /// The fee month this payment is for (month is 1 to 12).
  final int year;
  final int month;

  /// Amount in RM.
  final double amount;

  /// When the payment was recorded. Used to show who paid first.
  final DateTime paidAt;

  /// A deposit is recorded separately and does not count as the month's fee.
  final bool isDeposit;

  bool isFeeFor(String studentId, int year, int month) =>
      !isDeposit &&
      this.studentId == studentId &&
      this.year == year &&
      this.month == month;

  /// FR-10: true when a fee for this student and month is already recorded,
  /// so the form should show "Already paid".
  static bool isDuplicate(
    Iterable<Payment> existing, {
    required String studentId,
    required int year,
    required int month,
  }) =>
      existing.any((p) => p.isFeeFor(studentId, year, month));

  /// FR-10: payments for a month in the order they were made (first first).
  static List<Payment> byPaidOrder(Iterable<Payment> payments) =>
      [...payments]..sort((a, b) => a.paidAt.compareTo(b.paidAt));

  /// The due date of a month's fee, from the student's due day (1 to 28).
  static DateTime dueDate(int year, int month, int dueDay) =>
      DateTime(year, month, dueDay);

  /// FR-12: status is worked out from payments, never stored.
  /// - Paid: a fee for that month exists.
  /// - Unpaid: no fee yet, and today is on or before the due date.
  /// - Overdue: no fee yet, and today is after the due date.
  static PaymentStatus statusFor({
    required Iterable<Payment> payments,
    required String studentId,
    required int year,
    required int month,
    required int dueDay,
    required DateTime today,
  }) {
    if (isDuplicate(payments, studentId: studentId, year: year, month: month)) {
      return PaymentStatus.paid;
    }
    final day = DateTime(today.year, today.month, today.day);
    return day.isAfter(dueDate(year, month, dueDay))
        ? PaymentStatus.overdue
        : PaymentStatus.unpaid;
  }
}

/// One student who has not paid this month's fee (FR-AI-02).
class UnpaidFee {
  const UnpaidFee({
    required this.student,
    required this.dueDate,
    required this.status,
  });

  final Student student;
  final DateTime dueDate;
  final PaymentStatus status;

  double get amount => student.monthlyFee;
}

/// FR-AI-02: the active students who have not paid the fee for
/// [year]/[month], with amount and due date. Inactive students are skipped
/// (BR-10).
List<UnpaidFee> unpaidFees({
  required Iterable<Student> students,
  required Iterable<Payment> payments,
  required int year,
  required int month,
  required DateTime today,
}) {
  final result = <UnpaidFee>[];
  for (final s in students) {
    if (!s.isActive) continue;
    final status = Payment.statusFor(
      payments: payments,
      studentId: s.id,
      year: year,
      month: month,
      dueDay: s.dueDay,
      today: today,
    );
    if (status == PaymentStatus.paid) continue;
    result.add(UnpaidFee(
      student: s,
      dueDate: Payment.dueDate(year, month, s.dueDay),
      status: status,
    ));
  }
  result.sort((a, b) => a.dueDate.compareTo(b.dueDate));
  return result;
}
