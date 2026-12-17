import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:tutor_app_management/data/payment_repository.dart';
import 'package:tutor_app_management/data/student_repository.dart';
import 'package:tutor_app_management/features/tutor/payments/payment_form_screen.dart';
import 'package:tutor_app_management/features/tutor/payments/payment_history.dart';
import 'package:tutor_app_management/features/tutor/payments/payments_provider.dart';
import 'package:tutor_app_management/features/tutor/payments/payments_screen.dart';
import 'package:tutor_app_management/features/tutor/students/students_provider.dart';
import 'package:tutor_app_management/models/enums.dart';
import 'package:tutor_app_management/models/payment.dart';
import 'package:tutor_app_management/models/student.dart';

/// "Today" for every test: 8 Dec 2026. Mock students joined 1 Sep 2026.
DateTime _today() => DateTime(2026, 12, 8, 9);

Payment _pay(String id, String student, int month, double amount,
        {bool deposit = false, int hour = 9}) =>
    Payment(
      id: id,
      studentId: student,
      year: 2026,
      month: month,
      amount: amount,
      paidOn: DateTime(2026, month, 2),
      recordedAt: DateTime(2026, month, 2, hour),
      method: PaymentMethod.cash,
      isDeposit: deposit,
    );

/// December 2026 (8 Dec):
/// s1 Daniel 240 (due 10) paid       -> Paid
/// s2 Kevin 180 (due 5) RM 80        -> Overdue
/// s3 Aisyah 150 (due 10) nothing    -> Unpaid
/// s4 Mei Ling 150 (due 15) RM 50    -> Deposit
/// s5 Arjun 280 (due 10) 140 + 140   -> Paid
/// s6 Sophia 150, s7 Hafiz 240       -> Unpaid
/// s8 Brandon is inactive            -> not listed (BR-10)
List<Payment> _seed() => [
      _pay('d1', 's1', 12, 240),
      _pay('d2', 's2', 12, 80, deposit: true),
      _pay('d4', 's4', 12, 50, deposit: true),
      _pay('d5a', 's5', 12, 140, deposit: true),
      _pay('d5b', 's5', 12, 140, hour: 15),
      _pay('n4', 's4', 11, 150),
      _pay('o4', 's4', 10, 100, deposit: true),
    ];

final _meiLing = Student(
  id: 's4',
  name: 'Mei Ling Tan',
  phone: '016-404 7788',
  ageGroup: AgeGroup.teen,
  level: 'HSK 1',
  classType: ClassType.group,
  monthlyFee: 150,
  dueDay: 15,
  createdAt: DateTime(2026, 9, 1),
);

class _Setup {
  _Setup()
      : repo = MockPaymentRepository(delay: Duration.zero, seed: _seed()),
        studentRepo = MockStudentRepository(delay: Duration.zero) {
    payments = PaymentsProvider(repo, studentRepo, clock: _today);
    students = StudentsProvider(studentRepo);
  }

  final MockPaymentRepository repo;
  final MockStudentRepository studentRepo;
  late final PaymentsProvider payments;
  late final StudentsProvider students;

  Future<Student> student(String id) async =>
      (await studentRepo.fetchAll()).firstWhere((s) => s.id == id);

  Widget wrap(Widget child) => MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: payments),
          ChangeNotifierProvider.value(value: students),
        ],
        child: child,
      );
}

void main() {
  group('PaymentsProvider (FR-10 to FR-12)', () {
    late _Setup s;
    setUp(() => s = _Setup());

    test('lists active students for the month with their status', () async {
      await s.payments.load();
      final byName = {
        for (final r in s.payments.rows) r.student.name: r.status,
      };
      expect(byName, hasLength(7));
      expect(byName.containsKey('Brandon Lee'), isFalse); // BR-10
      expect(byName['Daniel Lim'], PaymentStatus.paid);
      expect(byName['Arjun Nair'], PaymentStatus.paid); // 140 + 140
      expect(byName['Kevin Wong'], PaymentStatus.overdue);
      expect(byName['Mei Ling Tan'], PaymentStatus.deposit);
      expect(byName['Aisyah Rahman'], PaymentStatus.unpaid);
      // Most urgent first.
      expect(s.payments.rows.first.status, PaymentStatus.overdue);
      expect(s.payments.rows.last.status, PaymentStatus.paid);
    });

    test('filters and totals', () async {
      await s.payments.load();
      expect(s.payments.countFor(PaymentFilter.all), 7);
      expect(s.payments.countFor(PaymentFilter.paid), 2);
      expect(s.payments.countFor(PaymentFilter.deposit), 1);
      expect(s.payments.countFor(PaymentFilter.unpaid), 3);
      expect(s.payments.countFor(PaymentFilter.overdue), 1);
      expect(s.payments.collected, 650);
      expect(s.payments.outstanding, 740);

      s.payments.setFilter(PaymentFilter.deposit);
      expect(s.payments.visible.single.student.name, 'Mei Ling Tan');
    });

    test('TC-17 recording a full payment makes the student "Paid"', () async {
      await s.payments.load();
      final aisyah = await s.student('s3');
      final revision = s.payments.revision;
      final (saved, fee) = await s.payments.save(
        _pay('', 's3', 12, 150),
        aisyah,
      );
      expect(saved.id, isNotEmpty);
      expect(saved.recordedAt, _today()); // saved with a timestamp
      expect(fee.status, PaymentStatus.paid);
      expect(s.payments.revision, revision + 1);
      expect(
        s.payments.rows.firstWhere((r) => r.student.id == 's3').status,
        PaymentStatus.paid,
      );
    });

    test('TC-57 a deposit shows "Deposit", then paying the rest gives "Paid"',
        () async {
      final aisyah = await s.student('s3');
      final (_, afterDeposit) = await s.payments.save(
        _pay('', 's3', 12, 100, deposit: true),
        aisyah,
      );
      expect(afterDeposit.status, PaymentStatus.deposit);
      expect(afterDeposit.remaining, 50);

      final (_, afterRest) =
          await s.payments.save(_pay('', 's3', 12, 50), aisyah);
      expect(afterRest.status, PaymentStatus.paid);
    });

    test('TC-48 paying a fully paid month again is refused', () async {
      final daniel = await s.student('s1');
      expect(
        () => s.payments.save(_pay('', 's1', 12, 240), daniel),
        throwsA(isA<PaymentException>()
            .having((e) => e.message, 'message', 'Already paid')),
      );
    });

    test('paying more than the remaining fee is refused', () async {
      final kevin = await s.student('s2');
      expect(
        () => s.payments.save(_pay('', 's2', 12, 120), kevin),
        throwsA(isA<PaymentException>()),
      );
    });

    test('editing a payment checks the amount without counting itself',
        () async {
      final meiLing = await s.student('s4');
      final original = (await s.repo.fetchById('d4'))!;
      final (_, fee) = await s.payments.save(
        original.copyWith(amount: 150, isDeposit: false),
        meiLing,
      );
      expect(fee.status, PaymentStatus.paid);
      expect(fee.payments, hasLength(1));
    });

    test('deleting a payment puts the status back', () async {
      await s.payments.load();
      await s.payments.delete((await s.repo.fetchById('d1'))!);
      expect(
        s.payments.rows.firstWhere((r) => r.student.id == 's1').status,
        PaymentStatus.unpaid,
      );
    });

    test('TC-18 history: months since joining, newest first, with status',
        () async {
      final history = await s.payments.historyFor(_meiLing);
      expect(history.map((f) => '${f.year}-${f.month}: ${f.status.label}'), [
        '2026-12: Deposit',
        '2026-11: Paid',
        '2026-10: Overdue',
        '2026-9: Overdue',
      ]);
      expect(history[2].remaining, 50);
    });

    test('next month appears in history once it is paid in advance',
        () async {
      await s.payments.save(_pay('', 's4', 1, 150).copyWith(year: 2027),
          _meiLing);
      final history = await s.payments.historyFor(_meiLing);
      expect(history.first.status, PaymentStatus.paid);
      expect(history.first.month, 1);
    });

    test('month switcher goes back freely but only one month ahead',
        () async {
      await s.payments.load();
      expect(s.payments.canGoNext, isTrue);
      s.payments.nextMonth();
      await s.payments.ensureLoaded();
      expect(s.payments.month, const FeeMonth(2027, 1));
      expect(s.payments.canGoNext, isFalse);
      s.payments.nextMonth(); // ignored
      expect(s.payments.month, const FeeMonth(2027, 1));
      s.payments.previousMonth();
      s.payments.previousMonth();
      expect(s.payments.month, const FeeMonth(2026, 11));
    });

    test('Home: only overdue students of this month', () async {
      final overdue = await s.payments.overdueThisMonth();
      expect(overdue.map((f) => f.student.name), ['Kevin Wong']);
      expect(overdue.single.remaining, 100);
    });
  });

  group('Record payment screen', () {
    late _Setup s;
    late GoRouter router;

    Future<void> openForm(WidgetTester tester, Widget form) async {
      s = _Setup();
      router = GoRouter(routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('Payments tab')),
        ),
        GoRoute(path: '/form', builder: (_, _) => form),
      ]);
      await tester.pumpWidget(s.wrap(MaterialApp.router(routerConfig: router)));
      router.push('/form');
      await tester.pumpAndSettle();
    }

    Future<void> tapText(WidgetTester tester, String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.pumpAndSettle();
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    Finder amountField() => find.widgetWithText(TextFormField, 'Amount (RM)');

    testWidgets('TC-17 full payment: amount pre-filled, saved, shows Paid',
        (tester) async {
      await openForm(
        tester,
        const PaymentFormScreen(studentId: 's3', month: FeeMonth(2026, 12)),
      );
      expect(find.text('Aisyah Rahman'), findsOneWidget);
      expect(find.text('December 2026'), findsOneWidget);
      expect(
        tester.widget<TextFormField>(amountField()).controller!.text,
        '150.00',
      );

      await tapText(tester, 'Cash');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Payments tab'), findsOneWidget);
      expect(find.text('Payment saved. Aisyah Rahman is Paid for December 2026'),
          findsOneWidget);
      final saved = await tester.runAsync(() => s.repo.fetchForStudent('s3'));
      expect(saved!.single.amount, 150);
      expect(saved.single.method, PaymentMethod.cash);
    });

    testWidgets('the payment method must be chosen', (tester) async {
      await openForm(
        tester,
        const PaymentFormScreen(studentId: 's3', month: FeeMonth(2026, 12)),
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Choose cash or QR'), findsOneWidget);
      expect(find.text('Payments tab'), findsNothing);
    });

    testWidgets('TC-57 deposit: tutor types a smaller amount, rest remains',
        (tester) async {
      await openForm(
        tester,
        const PaymentFormScreen(studentId: 's3', month: FeeMonth(2026, 12)),
      );
      await tapText(tester, 'Deposit');
      expect(tester.widget<TextFormField>(amountField()).controller!.text, '');

      await tester.enterText(amountField(), '150');
      await tapText(tester, 'QR');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('A deposit must be less than the remaining RM 150'),
          findsOneWidget);

      await tester.enterText(amountField(), '50');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Deposit saved. RM 100 remaining for December 2026'),
          findsOneWidget);
    });

    testWidgets('after a deposit the amount is pre-filled with the remaining',
        (tester) async {
      await openForm(
        tester,
        const PaymentFormScreen(studentId: 's4', month: FeeMonth(2026, 12)),
      );
      expect(
        tester.widget<TextFormField>(amountField()).controller!.text,
        '100.00',
      );
      expect(find.textContaining('Remaining RM 100'), findsOneWidget);
    });

    testWidgets('TC-48 a fully paid month shows "Already paid" and cannot save',
        (tester) async {
      await openForm(
        tester,
        const PaymentFormScreen(studentId: 's1', month: FeeMonth(2026, 12)),
      );
      expect(find.textContaining('Already paid'), findsOneWidget);
      final save = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Save'));
      expect(save.onPressed, isNull);
    });

    testWidgets('edit a payment', (tester) async {
      await openForm(tester, const PaymentFormScreen(paymentId: 'd4'));
      expect(find.text('Edit payment'), findsOneWidget);
      expect(find.text('Mei Ling Tan'), findsOneWidget);
      await tester.enterText(amountField(), '60');
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(find.text('Deposit updated. RM 90 remaining for December 2026'),
          findsOneWidget);
      final edited = await tester.runAsync(() => s.repo.fetchById('d4'));
      expect(edited!.amount, 60);
    });

    testWidgets('delete a payment after confirming', (tester) async {
      await openForm(tester, const PaymentFormScreen(paymentId: 'd1'));
      await tester.tap(find.byTooltip('Delete payment'));
      await tester.pumpAndSettle();
      expect(find.text('Delete payment?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Payment deleted'), findsOneWidget);
      expect(await tester.runAsync(() => s.repo.fetchById('d1')), isNull);
    });
  });

  group('Payments tab and history', () {
    testWidgets('month summary, filter chips and "no match" state',
        (tester) async {
      final s = _Setup();
      await tester.pumpWidget(s.wrap(const MaterialApp(home: PaymentsScreen())));
      await tester.pumpAndSettle();

      expect(find.text('December 2026'), findsOneWidget);
      expect(find.text('RM 650'), findsOneWidget);
      expect(find.text('RM 740'), findsOneWidget);
      for (final chip in [
        'All (7)', 'Paid (2)', 'Deposit (1)', 'Unpaid (3)', 'Overdue (1)',
      ]) {
        expect(find.text(chip), findsOneWidget);
      }

      await tester.tap(find.text('Deposit (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Mei Ling Tan'), findsOneWidget);
      expect(find.text('Daniel Lim'), findsNothing);

      // January 2027 (one month ahead): nobody has paid yet.
      await tester.tap(find.byTooltip('Next month'));
      await tester.pumpAndSettle();
      expect(find.text('January 2027'), findsOneWidget);
      expect(
        tester.widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.chevron_right)).onPressed,
        isNull,
      );
      await tester.tap(find.text('Paid (0)'));
      await tester.pumpAndSettle();
      expect(find.text('No paid payments'), findsOneWidget);
    });

    testWidgets('TC-18 payment history shows each month with its status',
        (tester) async {
      final s = _Setup();
      await tester.pumpWidget(s.wrap(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: PaymentHistory(student: _meiLing)),
        ),
      )));
      await tester.pumpAndSettle();

      for (final month in [
        'December 2026', 'November 2026', 'October 2026', 'September 2026',
      ]) {
        expect(find.text(month), findsOneWidget);
      }
      expect(find.text('Deposit'), findsOneWidget);
      expect(find.text('Paid'), findsOneWidget);
      expect(find.text('Overdue'), findsNWidgets(2));
      expect(find.text('RM 50 · Deposit'), findsOneWidget);
      expect(find.text('Pay the rest'), findsNWidgets(2)); // Dec and Oct
    });
  });
}
