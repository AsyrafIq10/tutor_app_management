import 'package:flutter_test/flutter_test.dart';
import 'package:tutor_app_management/core/utils/validators.dart';
import 'package:tutor_app_management/models/enums.dart';
import 'package:tutor_app_management/models/payment.dart';
import 'package:tutor_app_management/models/student.dart';

final _due = DateTime(2026, 12, 10);

PaymentStatus _status(double paid, DateTime today, {double fee = 180}) =>
    Payment.statusFor(fee: fee, paid: paid, dueDate: _due, today: today);

Student _student({
  double fee = 180,
  bool active = true,
  DateTime? joined,
}) =>
    Student(
      id: 's1',
      name: 'Aisyah Rahman',
      phone: '017-889 1023',
      ageGroup: AgeGroup.child,
      level: 'Beginner',
      classType: ClassType.group,
      monthlyFee: fee,
      dueDay: 10,
      createdAt: joined ?? DateTime(2026, 9, 15),
      isActive: active,
    );

Payment _pay(double amount,
        {String id = 'p1', int month = 12, int hour = 9, bool deposit = false}) =>
    Payment(
      id: id,
      studentId: 's1',
      year: 2026,
      month: month,
      amount: amount,
      paidOn: DateTime(2026, month, 3),
      recordedAt: DateTime(2026, month, 3, hour),
      method: PaymentMethod.cash,
      isDeposit: deposit,
    );

MonthFee _fee(List<Payment> payments, {DateTime? today}) => MonthFee.of(
      student: _student(),
      allPayments: payments,
      year: 2026,
      month: 12,
      today: today ?? DateTime(2026, 12, 5),
    );

void main() {
  group('FR-10 payment amount', () {
    test('TC-46 amount 0 is rejected', () {
      expect(Validators.paymentAmount('0'), 'Amount must be more than 0');
    });

    test('TC-47 smallest valid amount 0.01 is accepted', () {
      expect(Validators.paymentAmount('0.01'), isNull);
    });

    test('empty, negative and 3-decimal amounts are rejected', () {
      expect(Validators.paymentAmount(''), isNotNull);
      expect(Validators.paymentAmount('-5'), isNotNull);
      expect(Validators.paymentAmount('1.005'), isNotNull);
    });

    test('TC-48 a fully paid month is "Already paid"', () {
      expect(
        Payment.validateAmount(amount: 180, remaining: 0, isDeposit: false),
        'Already paid',
      );
    });

    test('more than the remaining fee is refused', () {
      expect(
        Payment.validateAmount(amount: 100, remaining: 80, isDeposit: false),
        'Amount is more than the remaining RM 80.00',
      );
    });

    test('a deposit must be less than the remaining fee', () {
      expect(
        Payment.validateAmount(amount: 80, remaining: 80, isDeposit: true),
        isNotNull,
      );
      expect(
        Payment.validateAmount(amount: 79.99, remaining: 80, isDeposit: true),
        isNull,
      );
    });

    test('paying exactly the remaining fee is accepted', () {
      expect(
        Payment.validateAmount(amount: 80, remaining: 80, isDeposit: false),
        isNull,
      );
    });
  });

  group('FR-12 payment status (fee RM 180, due 10 Dec)', () {
    test('TC-19 (logic) paid = fee is "Paid"', () {
      expect(_status(180, DateTime(2026, 12, 20)), PaymentStatus.paid);
    });

    test('TC-57 0 < paid < fee before the due date is "Deposit"', () {
      expect(_status(100, DateTime(2026, 12, 5)), PaymentStatus.deposit);
      expect(_status(0.01, DateTime(2026, 12, 5)), PaymentStatus.deposit);
    });

    test('paid = 0 before the due date is "Unpaid"', () {
      expect(_status(0, DateTime(2026, 12, 1)), PaymentStatus.unpaid);
    });

    test('TC-49 today equals the due date is not overdue yet', () {
      expect(_status(0, DateTime(2026, 12, 10, 23, 59)), PaymentStatus.unpaid);
      expect(_status(100, DateTime(2026, 12, 10, 23, 59)),
          PaymentStatus.deposit);
    });

    test('TC-20 paid < fee after the due date is "Overdue" (even a deposit)',
        () {
      expect(_status(0, DateTime(2026, 12, 11)), PaymentStatus.overdue);
      expect(_status(100, DateTime(2026, 12, 11)), PaymentStatus.overdue);
    });

    test('a paid month stays "Paid" after the due date', () {
      expect(_status(180, DateTime(2027, 1, 20)), PaymentStatus.paid);
    });

    test('money is compared in cents (0.1 + 0.2 = 0.3)', () {
      expect(_status(0.1 + 0.2, DateTime(2026, 12, 1), fee: 0.3),
          PaymentStatus.paid);
    });
  });

  group('MonthFee: payments in one month add up', () {
    test('a deposit leaves the rest remaining', () {
      final fee = _fee([_pay(100, deposit: true)]);
      expect(fee.status, PaymentStatus.deposit);
      expect(fee.paid, 100);
      expect(fee.remaining, 80);
    });

    test('deposit + the rest = "Paid"', () {
      final fee = _fee([
        _pay(100, deposit: true),
        _pay(80, id: 'p2', hour: 15),
      ]);
      expect(fee.status, PaymentStatus.paid);
      expect(fee.remaining, 0);
    });

    test('payments of other months or students are ignored', () {
      final fee = _fee([
        _pay(180, month: 11),
        _pay(180).copyWith(studentId: 's2'),
      ]);
      expect(fee.status, PaymentStatus.unpaid);
      expect(fee.remaining, 180);
    });

    test('payments are listed in the order they were recorded', () {
      final fee = _fee([
        _pay(50, id: 'late', hour: 18, deposit: true),
        _pay(40, id: 'early', hour: 8, deposit: true),
      ]);
      expect(fee.payments.map((p) => p.id), ['early', 'late']);
    });

    test('editing a payment: remaining leaves that payment out', () {
      final deposit = _pay(100, deposit: true);
      final fee = _fee([deposit, _pay(30, id: 'p2', deposit: true)]);
      expect(fee.remaining, 50);
      expect(fee.remainingWithout(deposit), 150);
    });
  });

  group('FeeMonth', () {
    test('payable months: from the join month to next month', () {
      final months =
          FeeMonth.payableFor(_student(), DateTime(2026, 12, 16));
      expect(months.map((m) => m.toString()),
          ['2026-09', '2026-10', '2026-11', '2026-12', '2027-01']);
    });

    test('months before joining and inactive students are not listed', () {
      expect(FeeMonth.listsStudent(_student(), const FeeMonth(2026, 8)),
          isFalse);
      expect(FeeMonth.listsStudent(_student(), const FeeMonth(2026, 9)),
          isTrue);
      expect(
          FeeMonth.listsStudent(
              _student(active: false), const FeeMonth(2026, 12)),
          isFalse);
    });

    test('next and previous cross the year', () {
      expect(const FeeMonth(2026, 12).next(), const FeeMonth(2027, 1));
      expect(const FeeMonth(2027, 1).previous(), const FeeMonth(2026, 12));
      expect(const FeeMonth(2026, 11) < const FeeMonth(2026, 12), isTrue);
    });
  });
}
