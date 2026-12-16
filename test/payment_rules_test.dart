import 'package:flutter_test/flutter_test.dart';
import 'package:tutor_app_management/core/utils/validators.dart';
import 'package:tutor_app_management/models/payment.dart';

Payment _pay(String student, int month,
        {int day = 5, int hour = 9, bool deposit = false}) =>
    Payment(
      id: '$student-$month-$day-$hour',
      studentId: student,
      year: 2026,
      month: month,
      amount: 150,
      paidAt: DateTime(2026, month, day, hour),
      isDeposit: deposit,
    );

PaymentStatus _status(List<Payment> payments, DateTime today) =>
    Payment.statusFor(
      payments: payments,
      studentId: 's1',
      year: 2026,
      month: 12,
      dueDay: 10,
      today: today,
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
  });

  group('FR-10 duplicate month', () {
    final existing = [_pay('s1', 12)];

    test('TC-48 same student in the same month is "Already paid"', () {
      expect(
        Payment.isDuplicate(existing, studentId: 's1', year: 2026, month: 12),
        isTrue,
      );
    });

    test('another month or another student is not a duplicate', () {
      expect(
        Payment.isDuplicate(existing, studentId: 's1', year: 2026, month: 11),
        isFalse,
      );
      expect(
        Payment.isDuplicate(existing, studentId: 's2', year: 2026, month: 12),
        isFalse,
      );
    });

    test('a deposit does not count as the month fee', () {
      expect(
        Payment.isDuplicate([_pay('s1', 12, deposit: true)],
            studentId: 's1', year: 2026, month: 12),
        isFalse,
      );
    });

    test('payments are listed in the order they were made', () {
      final ordered = Payment.byPaidOrder([
        _pay('s2', 12, day: 7),
        _pay('s1', 12, day: 3),
        _pay('s3', 12, day: 3, hour: 8),
      ]);
      expect(ordered.map((p) => p.studentId), ['s3', 's1', 's2']);
    });
  });

  group('FR-12 payment status (due day 10)', () {
    test('TC-49 today equals the due date is "Unpaid", not overdue', () {
      expect(_status([], DateTime(2026, 12, 10, 23, 59)), PaymentStatus.unpaid);
    });

    test('TC-20 unpaid after the due date is "Overdue"', () {
      expect(_status([], DateTime(2026, 12, 11)), PaymentStatus.overdue);
    });

    test('TC-19 (logic) current month paid is "Paid"', () {
      expect(_status([_pay('s1', 12)], DateTime(2026, 12, 20)),
          PaymentStatus.paid);
    });

    test('before the due date is "Unpaid"', () {
      expect(_status([], DateTime(2026, 12, 1)), PaymentStatus.unpaid);
    });
  });
}
