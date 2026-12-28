import 'package:flutter_test/flutter_test.dart';
import 'package:tutor_app_management/data/student_repository.dart';
import 'package:tutor_app_management/models/attendance.dart';
import 'package:tutor_app_management/models/class_session.dart';
import 'package:tutor_app_management/models/enums.dart';

ClassSession _class(String id, int startH, int startM, int endH, int endM,
        {bool cancelled = false}) =>
    ClassSession(
      id: id,
      title: 'Class $id',
      start: DateTime(2026, 12, 16, startH, startM),
      end: DateTime(2026, 12, 16, endH, endM),
      type: ClassType.group,
      location: 'Online',
      studentIds: const [],
      isCancelled: cancelled,
    );

void main() {
  group('FR-06 class time validation', () {
    test('TC-12 end time before start time is rejected with a message', () {
      expect(
        ClassSession.validateTimeRange(
            DateTime(2026, 12, 16, 17, 30), DateTime(2026, 12, 16, 16, 30)),
        'End time must be after the start time',
      );
    });

    test('TC-42 end time equal to start time is rejected', () {
      final t = DateTime(2026, 12, 16, 16, 30);
      expect(ClassSession.validateTimeRange(t, t), isNotNull);
    });

    test('a valid range is accepted', () {
      expect(
        ClassSession.validateTimeRange(
            DateTime(2026, 12, 16, 16, 30), DateTime(2026, 12, 16, 17, 30)),
        isNull,
      );
    });
  });

  group('FR-06 one-to-one classes', () {
    // Sample data: s1 Daniel is one-to-one, s3 Aisyah and s4 Mei Ling are group.
    final students = {for (final s in sampleStudents()) s.id: s};
    String? check(ClassType type, List<String> ids) =>
        ClassSession.validateStudents(type, ids, (id) => students[id]);

    test('a class needs at least one student', () {
      expect(check(ClassType.group, []), 'Choose at least one student');
      expect(check(ClassType.oneToOne, []), 'Choose at least one student');
    });

    test('a one-to-one class takes only one student', () {
      expect(check(ClassType.oneToOne, ['s1']), isNull);
      expect(check(ClassType.oneToOne, ['s3', 's4']),
          'Choose only one student for a one-to-one class');
    });

    test('a one-to-one student cannot be in a class with others', () {
      expect(check(ClassType.group, ['s3', 's1']),
          startsWith('Daniel Lim is registered for one-to-one classes'));
    });

    test('group students can share a group class', () {
      expect(check(ClassType.group, ['s3', 's4']), isNull);
    });

    test('students that are not loaded yet still count', () {
      expect(check(ClassType.group, ['unknown']), isNull);
      expect(check(ClassType.oneToOne, ['unknown', 'other']), isNotNull);
    });
  });

  group('FR-07 clash warning', () {
    final existing = [_class('a', 10, 0, 11, 0)];

    test('TC-13 overlapping class warns and names the conflicting class', () {
      final clashes = _class('new', 10, 30, 11, 30).findClashes(existing);
      expect(clashes.map((c) => c.title), ['Class a']);
    });

    test('TC-14 non-overlapping class gives no warning', () {
      expect(_class('new', 8, 0, 9, 0).findClashes(existing), isEmpty);
    });

    test('TC-43 back-to-back classes give no warning', () {
      expect(_class('new', 11, 0, 12, 0).findClashes(existing), isEmpty);
      expect(_class('new', 9, 0, 10, 0).findClashes(existing), isEmpty);
    });

    test('a class inside another one clashes', () {
      expect(_class('new', 10, 15, 10, 45).findClashes(existing), hasLength(1));
    });

    test('cancelled classes and the class being edited are ignored', () {
      final list = [
        _class('a', 10, 0, 11, 0),
        _class('b', 10, 0, 11, 0, cancelled: true),
      ];
      expect(_class('a', 10, 0, 11, 0).findClashes(list), isEmpty);
    });
  });

  group('FR-08 attendance', () {
    AttendanceRecord rec(String student, AttendanceStatus status) =>
        AttendanceRecord(
          classId: 'c1',
          studentId: student,
          status: status,
          markedAt: DateTime(2026, 12, 16, 11),
        );

    test('TC-45 an absent student is flagged for follow-up', () {
      expect(rec('s1', AttendanceStatus.absent).needsFollowUp, isTrue);
      expect(rec('s1', AttendanceStatus.present).needsFollowUp, isFalse);
      expect(rec('s1', AttendanceStatus.late).needsFollowUp, isFalse);
    });

    test('TC-15 (logic) marking again keeps one record per student', () {
      var records = <AttendanceRecord>[];
      records = AttendanceRecord.upsert(records, rec('s1', AttendanceStatus.present));
      records = AttendanceRecord.upsert(records, rec('s2', AttendanceStatus.absent));
      records = AttendanceRecord.upsert(records, rec('s1', AttendanceStatus.late));
      expect(records, hasLength(2));
      expect(records.firstWhere((r) => r.studentId == 's1').status,
          AttendanceStatus.late);
    });
  });

  group('FR-18 class reminders', () {
    test('TC-28 class at 9:00 am gets a reminder at 8:00 am', () {
      final c = _class('a', 9, 0, 10, 0);
      expect(c.reminderTime, DateTime(2026, 12, 16, 8, 0));
    });

    test('TC-29 cancelled class has no reminder; moved class gets a new one',
        () {
      final cancelled = _class('a', 9, 0, 10, 0).copyWith(isCancelled: true);
      expect(cancelled.reminderTime, isNull);

      final moved = _class('b', 9, 0, 10, 0).copyWith(
        start: DateTime(2026, 12, 16, 10, 0),
        end: DateTime(2026, 12, 16, 11, 0),
      );
      expect(moved.reminderTime, DateTime(2026, 12, 16, 9, 0));
    });
  });
}
