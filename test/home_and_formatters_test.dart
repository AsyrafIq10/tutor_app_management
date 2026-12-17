import 'package:flutter_test/flutter_test.dart';
import 'package:tutor_app_management/core/utils/formatters.dart';
import 'package:tutor_app_management/data/class_repository.dart';
import 'package:tutor_app_management/data/payment_repository.dart';
import 'package:tutor_app_management/data/student_repository.dart';
import 'package:tutor_app_management/features/tutor/payments/payments_provider.dart';
import 'package:tutor_app_management/features/tutor/home/tutor_home_provider.dart';
import 'package:tutor_app_management/models/app_user.dart';
import 'package:tutor_app_management/models/class_session.dart';

class _FailingClasses extends MockClassRepository {
  _FailingClasses() : super(delay: Duration.zero);

  @override
  Future<List<ClassSession>> fetchForDay(DateTime day) =>
      Future.error(Exception('offline'));
}

PaymentsProvider _payments() => PaymentsProvider(
      MockPaymentRepository(delay: Duration.zero),
      MockStudentRepository(delay: Duration.zero),
    );

void main() {
  group('Formatters', () {
    test('currency uses the "RM 1,200" format', () {
      expect(formatRm(1200), 'RM 1,200');
      expect(formatRm(85.5), 'RM 85.5');
      expect(formatRm(0), 'RM 0');
    });

    test('ordinal day numbers', () {
      expect([1, 2, 3, 4, 11, 12, 13, 21, 22, 23].map(ordinal).toList(),
          ['1st', '2nd', '3rd', '4th', '11th', '12th', '13th', '21st', '22nd', '23rd']);
    });

    test('greeting depends on the time of day', () {
      expect(greetingFor(DateTime(2026, 12, 16, 9)), 'Good morning');
      expect(greetingFor(DateTime(2026, 12, 16, 12)), 'Good afternoon');
      expect(greetingFor(DateTime(2026, 12, 16, 18)), 'Good evening');
    });

    test('dates and time ranges', () {
      expect(longDate(DateTime(2026, 12, 16)), 'Wednesday, 16 December');
      expect(
        timeRange(DateTime(2026, 12, 16, 10), DateTime(2026, 12, 16, 11, 30)),
        '10:00 AM – 11:30 AM',
      );
    });
  });

  group('AppUser.fromMap (FR-01 roles)', () {
    test('reads Tutor and Student roles, ignoring case', () {
      expect(AppUser.fromMap('u1', {'role': 'Tutor', 'name': 'Cath'})!.isTutor,
          isTrue);
      expect(AppUser.fromMap('u2', {'role': 'student'})!.role, UserRole.student);
    });

    test('a missing or unknown role gives null (no access)', () {
      expect(AppUser.fromMap('u3', {}), isNull);
      expect(AppUser.fromMap('u4', {'role': 'Admin'}), isNull);
    });

    test('falls back to the Auth email when the document has none', () {
      final user = AppUser.fromMap('u5', {'role': 'Student'},
          fallbackEmail: 'a@x.com');
      expect(user!.email, 'a@x.com');
    });
  });

  group('TutorHomeProvider', () {
    test('loads today\'s classes in time order and the overdue total',
        () async {
      final home = TutorHomeProvider(
        MockClassRepository(delay: Duration.zero),
        _payments().overdueThisMonth,
      );
      await home.load();
      expect(home.error, isNull);
      expect(home.loading, isFalse);
      expect(home.todayClasses, hasLength(3));
      final starts = home.todayClasses.map((c) => c.start).toList();
      expect(starts, [...starts]..sort());
      // Worked out from the real payments: what overdue students still owe.
      expect(home.overdueTotal,
          home.overdue.fold<double>(0, (s, f) => s + f.remaining));
      expect(home.overdue.every((f) => f.remaining > 0), isTrue);
    });

    test('shows an error message when loading fails', () async {
      final home = TutorHomeProvider(
        _FailingClasses(),
        _payments().overdueThisMonth,
      );
      await home.load();
      expect(home.error, isNotNull);
      expect(home.loading, isFalse);
    });
  });
}
