import '../models/payment.dart';

/// Screens and providers depend only on this interface.
/// The Firestore version (lib/data/firestore) replaces [MockPaymentRepository] later.
abstract class PaymentRepository {
  /// All payments for one fee month (every student).
  Future<List<Payment>> fetchForMonth(int year, int month);

  /// All payments of one student (every month), for the history.
  Future<List<Payment>> fetchForStudent(String studentId);

  Future<Payment?> fetchById(String id);

  /// Saves a new payment and returns it with its final id.
  Future<Payment> add(Payment payment);

  /// Replaces an existing payment (edit). Throws if it does not exist.
  Future<Payment> update(Payment payment);

  /// Removes a payment (the tutor fixing a mistake).
  Future<void> delete(String id);
}

/// In-memory data for development. Data resets when the app restarts.
class MockPaymentRepository implements PaymentRepository {
  MockPaymentRepository({
    this.delay = const Duration(milliseconds: 400),
    List<Payment>? seed,
  }) : _payments = [...(seed ?? samplePayments(DateTime.now()))];

  /// Fake network delay so loading states are visible.
  final Duration delay;
  final List<Payment> _payments;
  int _nextId = 100;

  @override
  Future<List<Payment>> fetchForMonth(int year, int month) async {
    await Future<void>.delayed(delay);
    return List.unmodifiable(
        _payments.where((p) => p.year == year && p.month == month));
  }

  @override
  Future<List<Payment>> fetchForStudent(String studentId) async {
    await Future<void>.delayed(delay);
    return List.unmodifiable(_payments.where((p) => p.studentId == studentId));
  }

  @override
  Future<Payment?> fetchById(String id) async {
    await Future<void>.delayed(delay);
    for (final p in _payments) {
      if (p.id == id) return p;
    }
    return null;
  }

  @override
  Future<Payment> add(Payment payment) async {
    await Future<void>.delayed(delay);
    final saved = payment.copyWith(id: 'p${_nextId++}');
    _payments.add(saved);
    return saved;
  }

  @override
  Future<Payment> update(Payment payment) async {
    await Future<void>.delayed(delay);
    final index = _payments.indexWhere((p) => p.id == payment.id);
    if (index < 0) throw StateError('Payment ${payment.id} not found');
    _payments[index] = payment;
    return payment;
  }

  @override
  Future<void> delete(String id) async {
    await Future<void>.delayed(delay);
    _payments.removeWhere((p) => p.id == id);
  }
}

/// Sample data matching the mock students (all added on 1 Sep 2026):
/// earlier months are paid in full; this month shows every status.
List<Payment> samplePayments(DateTime now) {
  final result = <Payment>[];
  var id = 0;
  void pay(String student, int monthOffset, double amount, int day,
      {PaymentMethod method = PaymentMethod.cash,
      bool deposit = false,
      String note = ''}) {
    final month = DateTime(now.year, now.month + monthOffset);
    final paidOn = DateTime(month.year, month.month, day);
    result.add(Payment(
      id: 'p${id++}',
      studentId: student,
      year: month.year,
      month: month.month,
      amount: amount,
      paidOn: paidOn,
      recordedAt: paidOn.add(Duration(hours: 18, minutes: id)),
      method: method,
      isDeposit: deposit,
      note: note,
    ));
  }

  const fees = {
    's1': 240.0, 's2': 180.0, 's3': 150.0, 's4': 150.0,
    's5': 280.0, 's6': 150.0, 's7': 240.0, 's8': 150.0,
  };

  // Earlier months since September 2026: everyone paid in full.
  // Brandon (s8) paused in November, so he stops after October.
  final first = DateTime(2026, 9);
  for (var offset = -1;; offset--) {
    final month = DateTime(now.year, now.month + offset);
    if (month.isBefore(first)) break;
    fees.forEach((student, fee) {
      if (student == 's8' && month.month > 10 && month.year == 2026) return;
      pay(student, offset, fee, 3,
          method: offset.isEven ? PaymentMethod.cash : PaymentMethod.qr);
    });
  }

  // This month: Paid, Paid in two parts, Deposit, Unpaid / Overdue.
  pay('s3', 0, 150, 2, note: 'Group class fee');
  pay('s6', 0, 150, 4, method: PaymentMethod.qr);
  pay('s5', 0, 140, 1, deposit: true);
  pay('s5', 0, 140, 8, method: PaymentMethod.qr);
  pay('s7', 0, 100, 6, deposit: true, note: 'Rest after payday');
  pay('s2', 0, 80, 3, deposit: true);
  // s1 Daniel and s4 Mei Ling have not paid yet.
  return result;
}
