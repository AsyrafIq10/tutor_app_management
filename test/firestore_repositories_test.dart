import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tutor_app_management/data/firestore/firestore_mappers.dart';
import 'package:tutor_app_management/data/firestore/firestore_repositories.dart';
import 'package:tutor_app_management/data/sample_data.dart';
import 'package:tutor_app_management/data/student_repository.dart';
import 'package:tutor_app_management/features/tutor/payments/payments_provider.dart';
import 'package:tutor_app_management/models/attendance.dart';
import 'package:tutor_app_management/models/class_session.dart';
import 'package:tutor_app_management/models/enums.dart';
import 'package:tutor_app_management/models/payment.dart';
import 'package:tutor_app_management/models/student.dart';

final _student = Student(
  id: '',
  name: 'Aisyah Rahman',
  phone: '017-889 1023',
  ageGroup: AgeGroup.child,
  level: 'Beginner',
  classType: ClassType.oneToOne,
  monthlyFee: 150.5,
  dueDay: 10,
  createdAt: DateTime(2026, 9, 1, 14, 30),
  notes: 'Mother picks up',
  isActive: false,
);

ClassSession _class(String id, DateTime start) => ClassSession(
      id: id,
      title: 'HSK 1 Group',
      start: start,
      end: start.add(const Duration(hours: 1)),
      type: ClassType.group,
      location: 'Online',
      studentIds: const ['s1', 's3'],
      conflictIds: const ['c9'],
    );

Payment _payment({int month = 12, String student = 's3'}) => Payment(
      id: '',
      studentId: student,
      year: 2026,
      month: month,
      amount: 100,
      paidOn: DateTime(2026, month, 3),
      recordedAt: DateTime(2026, month, 3, 18, 5),
      method: PaymentMethod.qr,
      isDeposit: true,
      receiptPath: '/data/receipt.jpg',
      note: 'Deposit',
    );

void main() {
  late FakeFirebaseFirestore db;
  setUp(() => db = FakeFirebaseFirestore());

  group('Firestore mappers', () {
    test('a student survives the round trip', () {
      final map = FirestoreMappers.studentToMap(_student);
      expect(map['ageGroup'], 'child');
      expect(map['classType'], 'oneToOne');
      expect(map['createdAt'], isA<Timestamp>());
      final back = FirestoreMappers.studentFromMap('s1', map);
      expect(back.id, 's1');
      expect(back.name, _student.name);
      expect(back.ageGroup, AgeGroup.child);
      expect(back.classType, ClassType.oneToOne);
      expect(back.monthlyFee, 150.5);
      expect(back.createdAt, _student.createdAt);
      expect(back.notes, 'Mother picks up');
      expect(back.isActive, isFalse);
    });

    test('a class, attendance record and payment survive the round trip',
        () {
      final c = _class('c1', DateTime(2026, 12, 17, 10));
      final cBack = FirestoreMappers.classFromMap(
          'c1', FirestoreMappers.classToMap(c));
      expect(cBack.start, c.start);
      expect(cBack.end, c.end);
      expect(cBack.studentIds, ['s1', 's3']);
      expect(cBack.conflictIds, ['c9']);

      final r = AttendanceRecord(
        classId: 'c1',
        studentId: 's3',
        status: AttendanceStatus.late,
        markedAt: DateTime(2026, 12, 17, 11),
      );
      final rBack = FirestoreMappers.attendanceFromMap(
          'c1', 's3', FirestoreMappers.attendanceToMap(r));
      expect(rBack.status, AttendanceStatus.late);
      expect(rBack.markedAt, r.markedAt);

      final pMap = FirestoreMappers.paymentToMap(_payment());
      expect(pMap['method'], 'qr'); // matches firestore.rules
      final pBack = FirestoreMappers.paymentFromMap('p1', pMap);
      expect(pBack.method, PaymentMethod.qr);
      expect(pBack.isDeposit, isTrue);
      expect(pBack.receiptPath, '/data/receipt.jpg');
      expect(pBack.recordedAt, DateTime(2026, 12, 3, 18, 5));
    });

    test('missing or unknown values fall back safely instead of crashing',
        () {
      final s = FirestoreMappers.studentFromMap(
          'x', {'ageGroup': 'robot', 'monthlyFee': 200, 'dueDay': 31});
      expect(s.ageGroup, AgeGroup.adult);
      expect(s.monthlyFee, 200.0); // a whole number is read as RM 200.0
      expect(s.dueDay, 28);
      expect(s.isActive, isTrue);
      final p = FirestoreMappers.paymentFromMap('y', {'method': 'card'});
      expect(p.method, PaymentMethod.cash);
    });
  });

  group('FirestoreStudentRepository', () {
    test('adds a student with a new id and reads it back', () async {
      final repo = FirestoreStudentRepository(db);
      final saved = await repo.add(_student);
      expect(saved.id, isNotEmpty);
      final all = await repo.fetchAll();
      expect(all.single.id, saved.id);
      expect(all.single.name, 'Aisyah Rahman');
    });
  });

  group('FirestoreClassRepository', () {
    test('fetchForDay returns only that day\'s classes', () async {
      final repo = FirestoreClassRepository(db);
      await repo.add(_class('', DateTime(2026, 12, 17, 10)));
      await repo.add(_class('', DateTime(2026, 12, 17, 23, 30)));
      await repo.add(_class('', DateTime(2026, 12, 18, 0, 0)));
      await repo.add(_class('', DateTime(2026, 12, 16, 23, 59)));
      final day = await repo.fetchForDay(DateTime(2026, 12, 17));
      expect(day.map((c) => c.start.hour), unorderedEquals([10, 23]));
    });

    test('update edits a class; a missing class throws', () async {
      final repo = FirestoreClassRepository(db);
      final saved = await repo.add(_class('', DateTime(2026, 12, 17, 10)));
      await repo.update(saved.copyWith(isCancelled: true));
      expect((await repo.fetchById(saved.id))!.isCancelled, isTrue);
      expect(await repo.fetchById('nope'), isNull);
      expect(() => repo.update(saved.copyWith(id: 'nope')),
          throwsA(isA<StateError>()));
    });
  });

  group('FirestoreAttendanceRepository', () {
    AttendanceRecord rec(String student, AttendanceStatus status) =>
        AttendanceRecord(
          classId: 'c1',
          studentId: student,
          status: status,
          markedAt: DateTime(2026, 12, 17, 11),
        );

    test('TC-15 one document per student: saving again overwrites',
        () async {
      final repo = FirestoreAttendanceRepository(db);
      await repo.saveForClass('c1', [
        rec('s1', AttendanceStatus.present),
        rec('s3', AttendanceStatus.absent),
      ]);
      await repo.saveForClass('c1', [rec('s3', AttendanceStatus.late)]);
      final records = await repo.fetchForClass('c1');
      expect(records, hasLength(2));
      expect(records.firstWhere((r) => r.studentId == 's3').status,
          AttendanceStatus.late);
      final doc = await db.doc('classes/c1/attendance/s3').get();
      expect(doc.data()!['status'], 'late');
    });

    test('fetchForClasses leaves out classes without attendance', () async {
      final repo = FirestoreAttendanceRepository(db);
      await repo.saveForClass('c1', [rec('s1', AttendanceStatus.present)]);
      final map = await repo.fetchForClasses(['c1', 'c2']);
      expect(map.keys, ['c1']);
    });

    test('a record for another class is refused', () {
      final repo = FirestoreAttendanceRepository(db);
      expect(() => repo.saveForClass('c2', [rec('s1', AttendanceStatus.present)]),
          throwsArgumentError);
    });
  });

  group('FirestorePaymentRepository', () {
    test('add, fetch by month and student, update and delete', () async {
      final repo = FirestorePaymentRepository(db);
      final dec = await repo.add(_payment());
      await repo.add(_payment(month: 11));
      await repo.add(_payment(student: 's1'));

      expect(await repo.fetchForMonth(2026, 12), hasLength(2));
      expect(await repo.fetchForStudent('s3'), hasLength(2));

      await repo.update(dec.copyWith(amount: 150, isDeposit: false));
      expect((await repo.fetchById(dec.id))!.amount, 150);

      await repo.delete(dec.id);
      expect(await repo.fetchById(dec.id), isNull);
      expect(() => repo.update(dec), throwsA(isA<StateError>()));
    });

    test('D-08: the recorded time comes from the server, not the phone',
        () async {
      final repo = FirestorePaymentRepository(db);
      final before = DateTime.now().subtract(const Duration(minutes: 1));
      // The first phone clock is years ahead, the second is years behind.
      final first = await repo
          .add(_payment().copyWith(recordedAt: DateTime(2050), note: 'first'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await repo
          .add(_payment().copyWith(recordedAt: DateTime(2001), note: 'second'));

      final saved = (await repo.fetchById(first.id))!;
      expect(saved.recordedAt.isAfter(before), isTrue);
      expect(saved.recordedAt.year, lessThan(2050));
      // BR-07: the deposit that was saved first stays first.
      final order = Payment.inRecordedOrder(await repo.fetchForMonth(2026, 12));
      expect(order.map((p) => p.note), ['first', 'second']);
    });

    test('D-08: editing a payment does not change its recorded time',
        () async {
      final repo = FirestorePaymentRepository(db);
      final added = await repo.add(_payment());
      final before = (await repo.fetchById(added.id))!;

      await repo.update(
          before.copyWith(amount: 120, recordedAt: DateTime(2001)));

      final after = (await repo.fetchById(added.id))!;
      expect(after.amount, 120);
      expect(after.recordedAt, before.recordedAt);
    });

    test('works with PaymentsProvider: deposit, then the rest = Paid',
        () async {
      final students = MockStudentRepository(
          delay: Duration.zero, seed: [_student.copyWith(id: 's3', isActive: true)]);
      final payments = PaymentsProvider(
        FirestorePaymentRepository(db),
        students,
        clock: () => DateTime(2026, 12, 5),
      );
      final aisyah = (await students.fetchAll()).single;
      final (_, deposit) =
          await payments.save(_payment().copyWith(amount: 50.5), aisyah);
      expect(deposit.status, PaymentStatus.deposit);
      final (_, paid) = await payments.save(
          _payment().copyWith(amount: 100, isDeposit: false), aisyah);
      expect(paid.status, PaymentStatus.paid);
      expect(
        () => payments.save(_payment().copyWith(amount: 1), aisyah),
        throwsA(isA<PaymentException>()),
      );
    });
  });

  group('Offline writes (TC-NF-07)', () {
    test('a write the server has not confirmed stops waiting, no hang',
        () async {
      final never = Completer<void>().future; // like no connection
      final watch = Stopwatch()..start();
      await writeOrQueue(never, const Duration(milliseconds: 50));
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    });

    test('a write error that happens in time is still reported', () {
      expect(
        writeOrQueue(Future.error(StateError('denied')),
            const Duration(seconds: 1)),
        throwsStateError,
      );
    });
  });

  group('Sample data', () {
    test('loads students, classes, attendance and payments with fixed ids',
        () async {
      final now = DateTime(2026, 12, 17, 9);
      await FirestoreSampleData(db).load(now: now);
      await FirestoreSampleData(db).load(now: now); // twice: no copies

      final students = await FirestoreStudentRepository(db).fetchAll();
      expect(students, hasLength(8));
      expect(students.map((s) => s.id), contains('s1'));

      final today = await FirestoreClassRepository(db).fetchForDay(now);
      expect(today, isNotEmpty);

      final attendance =
          await FirestoreAttendanceRepository(db).fetchForClass('c6');
      expect(attendance.single.studentId, 's3');

      final dec = await FirestorePaymentRepository(db).fetchForMonth(2026, 12);
      expect(dec, isNotEmpty);
    });
  });
}
