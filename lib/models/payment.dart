import 'student.dart';

/// How the student paid. Only used to tell payment types apart.
enum PaymentMethod {
  cash('Cash'),
  qr('QR');

  const PaymentMethod(this.label);
  final String label;
}

/// FR-12: the status of one student's fee for one month.
/// Worked out from the payments, never stored.
enum PaymentStatus {
  paid('Paid'),
  deposit('Deposit'),
  unpaid('Unpaid'),
  overdue('Overdue');

  const PaymentStatus(this.label);
  final String label;
}

/// FR-10: one recorded payment. Several payments for the same month
/// add up (for example a deposit, then the rest).
class Payment {
  const Payment({
    required this.id,
    required this.studentId,
    required this.year,
    required this.month,
    required this.amount,
    required this.paidOn,
    required this.recordedAt,
    required this.method,
    this.isDeposit = false,
    this.receiptPath,
    this.note = '',
  });

  final String id;
  final String studentId;

  /// The fee month this payment is for (month is 1 to 12).
  final int year;
  final int month;

  /// Amount in RM.
  final double amount;

  /// The date the student paid, chosen by the tutor.
  final DateTime paidOn;

  /// When the payment was saved (TC-17 "saved with timestamp"). Firestore
  /// sets it with the server time when a payment is added (LOGD D-08).
  /// Payments of a month are listed in this order.
  final DateTime recordedAt;

  final PaymentMethod method;

  /// True when the tutor switched on "Deposit" (a part payment).
  final bool isDeposit;

  /// Optional receipt photo. For now a file on the phone; uploaded to
  /// Firebase Storage later.
  final String? receiptPath;

  final String note;

  bool isFor(String studentId, int year, int month) =>
      this.studentId == studentId && this.year == year && this.month == month;

  Payment copyWith({
    String? id,
    String? studentId,
    int? year,
    int? month,
    double? amount,
    DateTime? paidOn,
    DateTime? recordedAt,
    PaymentMethod? method,
    bool? isDeposit,
    String? receiptPath,
    bool clearReceipt = false,
    String? note,
  }) {
    return Payment(
      id: id ?? this.id,
      studentId: studentId ?? this.studentId,
      year: year ?? this.year,
      month: month ?? this.month,
      amount: amount ?? this.amount,
      paidOn: paidOn ?? this.paidOn,
      recordedAt: recordedAt ?? this.recordedAt,
      method: method ?? this.method,
      isDeposit: isDeposit ?? this.isDeposit,
      receiptPath: clearReceipt ? null : (receiptPath ?? this.receiptPath),
      note: note ?? this.note,
    );
  }

  /// Payments in the order they were recorded (first first).
  static List<Payment> inRecordedOrder(Iterable<Payment> payments) =>
      [...payments]..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));

  /// The due date of a month's fee, from the student's due day (1 to 28).
  static DateTime dueDate(int year, int month, int dueDay) =>
      DateTime(year, month, dueDay);

  /// FR-12 status rules:
  /// - Paid: paid = fee
  /// - Overdue: paid < fee and today is after the due date
  /// - Deposit: 0 < paid < fee (on or before the due date)
  /// - Unpaid: paid = 0 (on or before the due date)
  static PaymentStatus statusFor({
    required double fee,
    required double paid,
    required DateTime dueDate,
    required DateTime today,
  }) {
    if (_cents(paid) >= _cents(fee)) return PaymentStatus.paid;
    final day = DateTime(today.year, today.month, today.day);
    if (day.isAfter(dueDate)) return PaymentStatus.overdue;
    return paid > 0 ? PaymentStatus.deposit : PaymentStatus.unpaid;
  }

  /// FR-10: checks a new amount against what is still owed.
  /// [remaining] must already leave out the payment being edited.
  /// Returns an error message, or null when the amount is fine.
  static String? validateAmount({
    required double amount,
    required double remaining,
    required bool isDeposit,
    String Function(num)? formatRm,
  }) {
    final rm = formatRm ?? (num v) => 'RM ${v.toStringAsFixed(2)}';
    if (_cents(remaining) <= 0) return 'Already paid';
    if (_cents(amount) <= 0) return 'Amount must be more than 0';
    if (_cents(amount) > _cents(remaining)) {
      return 'Amount is more than the remaining ${rm(remaining)}';
    }
    if (isDeposit && _cents(amount) == _cents(remaining)) {
      return 'A deposit must be less than the remaining ${rm(remaining)}';
    }
    return null;
  }

  /// Compares money in whole cents so 0.1 + 0.2 still equals 0.3.
  static int _cents(double rm) => (rm * 100).round();
}

/// One student's fee for one month: fee, payments and status.
class MonthFee {
  const MonthFee({
    required this.student,
    required this.year,
    required this.month,
    required this.payments,
    required this.status,
  });

  /// Builds the fee for [student] in [year]/[month] from [allPayments].
  factory MonthFee.of({
    required Student student,
    required Iterable<Payment> allPayments,
    required int year,
    required int month,
    required DateTime today,
  }) {
    final mine = Payment.inRecordedOrder(
      allPayments.where((p) => p.isFor(student.id, year, month)),
    );
    final paid = mine.fold<double>(0, (sum, p) => sum + p.amount);
    return MonthFee(
      student: student,
      year: year,
      month: month,
      payments: mine,
      status: Payment.statusFor(
        fee: student.monthlyFee,
        paid: paid,
        dueDate: Payment.dueDate(year, month, student.dueDay),
        today: today,
      ),
    );
  }

  final Student student;
  final int year;
  final int month;

  /// This month's payments in recorded order.
  final List<Payment> payments;
  final PaymentStatus status;

  double get fee => student.monthlyFee;
  double get paid => payments.fold<double>(0, (sum, p) => sum + p.amount);

  /// What is still owed (never below 0).
  double get remaining {
    final left = ((fee - paid) * 100).round() / 100;
    return left < 0 ? 0 : left;
  }

  DateTime get dueDate => Payment.dueDate(year, month, student.dueDay);
  bool get isFullyPaid => status == PaymentStatus.paid;

  /// What is still owed if [excluding] (the payment being edited) is
  /// taken out.
  double remainingWithout(Payment excluding) {
    final others = payments
        .where((p) => p.id != excluding.id)
        .fold<double>(0, (sum, p) => sum + p.amount);
    final left = ((fee - others) * 100).round() / 100;
    return left < 0 ? 0 : left;
  }
}

/// A year and month, e.g. December 2026.
class FeeMonth implements Comparable<FeeMonth> {
  const FeeMonth(this.year, this.month);

  FeeMonth.of(DateTime d) : this(d.year, d.month);

  final int year;
  final int month;

  DateTime get firstDay => DateTime(year, month);

  FeeMonth next() => FeeMonth.of(DateTime(year, month + 1));
  FeeMonth previous() => FeeMonth.of(DateTime(year, month - 1));

  @override
  int compareTo(FeeMonth other) =>
      year != other.year ? year - other.year : month - other.month;

  bool operator <(FeeMonth other) => compareTo(other) < 0;
  bool operator >(FeeMonth other) => compareTo(other) > 0;

  @override
  bool operator ==(Object other) =>
      other is FeeMonth && other.year == year && other.month == month;

  @override
  int get hashCode => Object.hash(year, month);

  @override
  String toString() => '$year-${month.toString().padLeft(2, '0')}';

  /// Months a payment can be recorded for: from the month the student
  /// was added up to one month after [today] (paying in advance).
  static List<FeeMonth> payableFor(Student student, DateTime today) {
    final first = FeeMonth.of(student.createdAt);
    final last = FeeMonth.of(today).next();
    return [for (var m = first; !(m > last); m = m.next()) m];
  }

  /// BR-10 and the join rule: a student is listed for [month] only when
  /// active and already added by then.
  static bool listsStudent(Student student, FeeMonth month) =>
      student.isActive && !(FeeMonth.of(student.createdAt) > month);
}

/// FR-11: a student's months from when they were added up to this month
/// (plus next month if already paid in advance), newest first.
/// [payments] are that student's payments.
List<MonthFee> paymentHistory({
  required Student student,
  required Iterable<Payment> payments,
  required DateTime today,
}) {
  final thisMonth = FeeMonth.of(today);
  final months = [
    for (final m in FeeMonth.payableFor(student, today))
      if (!(m > thisMonth) ||
          payments.any((p) => p.year == m.year && p.month == m.month))
        m,
  ];
  return [
    for (final m in months.reversed)
      MonthFee.of(
        student: student,
        allPayments: payments,
        year: m.year,
        month: m.month,
        today: today,
      ),
  ];
}

/// One student who has not paid this month's fee in full (FR-AI-02).
class UnpaidFee {
  const UnpaidFee(this.fee);

  final MonthFee fee;

  Student get student => fee.student;
  DateTime get dueDate => fee.dueDate;
  PaymentStatus get status => fee.status;

  /// What is still owed.
  double get amount => fee.remaining;
}

/// FR-AI-02: the active students who have not paid [year]/[month] in full,
/// with what is still owed and the due date, earliest due date first.
List<UnpaidFee> unpaidFees({
  required Iterable<Student> students,
  required Iterable<Payment> payments,
  required int year,
  required int month,
  required DateTime today,
}) {
  final result = <UnpaidFee>[];
  final feeMonth = FeeMonth(year, month);
  for (final s in students) {
    if (!FeeMonth.listsStudent(s, feeMonth)) continue;
    final fee = MonthFee.of(
      student: s,
      allPayments: payments,
      year: year,
      month: month,
      today: today,
    );
    if (!fee.isFullyPaid) result.add(UnpaidFee(fee));
  }
  result.sort((a, b) => a.dueDate.compareTo(b.dueDate));
  return result;
}
