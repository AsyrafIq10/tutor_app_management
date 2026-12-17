import 'package:flutter/foundation.dart';

import '../../../data/payment_repository.dart';
import '../../../data/student_repository.dart';
import '../../../models/payment.dart';
import '../../../models/student.dart';

/// Filter chips on the Payments tab.
enum PaymentFilter {
  all('All'),
  paid('Paid'),
  deposit('Deposit'),
  unpaid('Unpaid'),
  overdue('Overdue');

  const PaymentFilter(this.label);
  final String label;

  bool matches(PaymentStatus status) => switch (this) {
        PaymentFilter.all => true,
        PaymentFilter.paid => status == PaymentStatus.paid,
        PaymentFilter.deposit => status == PaymentStatus.deposit,
        PaymentFilter.unpaid => status == PaymentStatus.unpaid,
        PaymentFilter.overdue => status == PaymentStatus.overdue,
      };
}

/// FR-10 to FR-12: the Payments tab (one month at a time), recording,
/// editing and deleting payments, and a student's payment history.
class PaymentsProvider extends ChangeNotifier {
  PaymentsProvider(this._payments, this._students,
      {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now {
    _month = FeeMonth.of(_clock());
  }

  final PaymentRepository _payments;
  final StudentRepository _students;
  final DateTime Function() _clock;

  late FeeMonth _month;
  FeeMonth? _loadedMonth;
  List<MonthFee> _rows = [];
  PaymentFilter _filter = PaymentFilter.all;
  bool _loading = false;
  String? _error;
  int _revision = 0;
  int _request = 0;

  DateTime get today => _clock();
  FeeMonth get month => _month;
  PaymentFilter get filter => _filter;
  bool get loading => _loading;
  String? get error => _error;
  bool get monthLoaded => _loadedMonth == _month;

  /// Goes up after every save or delete; Home listens and reloads.
  int get revision => _revision;

  /// Paying one month in advance is allowed, so the tab goes up to next
  /// month.
  bool get canGoNext => _month < FeeMonth.of(today).next();

  /// Every listed student for the month, most urgent first.
  List<MonthFee> get rows => _rows;

  /// Rows for the selected filter chip.
  List<MonthFee> get visible =>
      [for (final r in _rows) if (_filter.matches(r.status)) r];

  int countFor(PaymentFilter f) =>
      _rows.where((r) => f.matches(r.status)).length;

  double get collected => _rows.fold<double>(0, (s, r) => s + r.paid);
  double get outstanding => _rows.fold<double>(0, (s, r) => s + r.remaining);

  void setFilter(PaymentFilter value) {
    if (value == _filter) return;
    _filter = value;
    notifyListeners();
  }

  void previousMonth() => _goTo(_month.previous());

  void nextMonth() {
    if (canGoNext) _goTo(_month.next());
  }

  void _goTo(FeeMonth m) {
    _month = m;
    load();
  }

  /// After data changed outside this provider (e.g. sample data loaded):
  /// reloads the tab and tells Home to reload too.
  Future<void> refreshAll() async {
    _revision++;
    await load();
  }

  Future<void> ensureLoaded() async {
    if (monthLoaded || _loading) return;
    await load();
  }

  Future<void> load() async {
    final month = _month;
    final request = ++_request;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final results = await Future.wait([
        _students.fetchAll(),
        _payments.fetchForMonth(month.year, month.month),
      ]);
      if (request != _request) return;
      final students = results[0] as List<Student>;
      final payments = results[1] as List<Payment>;
      _rows = [
        for (final s in students)
          if (FeeMonth.listsStudent(s, month))
            MonthFee.of(
              student: s,
              allPayments: payments,
              year: month.year,
              month: month.month,
              today: today,
            ),
      ]..sort(_mostUrgentFirst);
      _loadedMonth = month;
    } catch (_) {
      if (request != _request) return;
      _error = 'Could not load payments. Please try again.';
    } finally {
      if (request == _request) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  static int _mostUrgentFirst(MonthFee a, MonthFee b) {
    const order = [
      PaymentStatus.overdue,
      PaymentStatus.deposit,
      PaymentStatus.unpaid,
      PaymentStatus.paid,
    ];
    final byStatus = order.indexOf(a.status) - order.indexOf(b.status);
    if (byStatus != 0) return byStatus;
    return a.student.name.toLowerCase().compareTo(b.student.name.toLowerCase());
  }

  /// The fee of one student for one month, fresh from the repository.
  Future<MonthFee> feeFor(Student student, FeeMonth month) async {
    final payments = await _payments.fetchForMonth(month.year, month.month);
    return MonthFee.of(
      student: student,
      allPayments: payments,
      year: month.year,
      month: month.month,
      today: today,
    );
  }

  Future<Payment?> findById(String id) => _payments.fetchById(id);

  /// FR-10: records a new payment ([draft] with an empty id) or saves an
  /// edited one. Checks the amount against what is still owed, so a
  /// month can never be paid twice ("Already paid", TC-48).
  /// Returns the saved payment and the month's new fee status.
  Future<(Payment, MonthFee)> save(Payment draft, Student student) async {
    final month = FeeMonth(draft.year, draft.month);
    final before = await feeFor(student, month);
    final remaining = draft.id.isEmpty
        ? before.remaining
        : before.remainingWithout(draft);
    final error = Payment.validateAmount(
      amount: draft.amount,
      remaining: remaining,
      isDeposit: draft.isDeposit,
    );
    if (error != null) throw PaymentException(error);

    final saved = draft.id.isEmpty
        ? await _payments.add(draft.copyWith(recordedAt: _clock()))
        : await _payments.update(draft);
    _revision++;
    final after = await feeFor(student, month);
    if (month == _month) await load();
    return (saved, after);
  }

  /// Removes a payment recorded by mistake.
  Future<void> delete(Payment payment) async {
    await _payments.delete(payment.id);
    _revision++;
    if (FeeMonth(payment.year, payment.month) == _month) await load();
  }

  /// FR-11: the student's months from when they were added up to this
  /// month (plus next month if already paid), newest first.
  Future<List<MonthFee>> historyFor(Student student) async {
    final payments = await _payments.fetchForStudent(student.id);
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

  /// Home tab: active students overdue for the current month.
  Future<List<MonthFee>> overdueThisMonth() async {
    final m = FeeMonth.of(today);
    final results = await Future.wait([
      _students.fetchAll(),
      _payments.fetchForMonth(m.year, m.month),
    ]);
    final students = results[0] as List<Student>;
    final payments = results[1] as List<Payment>;
    return [
      for (final s in students)
        if (FeeMonth.listsStudent(s, m))
          MonthFee.of(
            student: s,
            allPayments: payments,
            year: m.year,
            month: m.month,
            today: today,
          ),
    ].where((f) => f.status == PaymentStatus.overdue).toList()
      ..sort((a, b) => a.student.name.compareTo(b.student.name));
  }
}

/// A payment that breaks a rule (amount, "Already paid"). The message
/// is shown to the tutor.
class PaymentException implements Exception {
  const PaymentException(this.message);
  final String message;

  @override
  String toString() => message;
}
