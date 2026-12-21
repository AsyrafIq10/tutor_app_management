import 'package:cloud_firestore/cloud_firestore.dart';

import '../../models/attendance.dart';
import '../../models/class_session.dart';
import '../../models/enums.dart';
import '../../models/payment.dart';
import '../../models/progress_entry.dart';
import '../../models/student.dart';

/// Converts the plain model classes to and from Firestore documents.
/// Field names match firestore.rules. Enums are stored by name
/// (e.g. "oneToOne", "present", "qr"); dates as Firestore Timestamps.
///
/// Reading is forgiving: a missing or unknown value falls back to a safe
/// default instead of crashing the app.
class FirestoreMappers {
  FirestoreMappers._();

  // ---- Students: students/{studentId} ----

  static Map<String, dynamic> studentToMap(Student s) => {
        'name': s.name,
        'phone': s.phone,
        'ageGroup': s.ageGroup.name,
        'level': s.level,
        'classType': s.classType.name,
        'monthlyFee': s.monthlyFee,
        'dueDay': s.dueDay,
        'createdAt': Timestamp.fromDate(s.createdAt),
        'notes': s.notes,
        'email': s.email,
        'isActive': s.isActive,
      };

  static Student studentFromMap(String id, Map<String, dynamic> d) => Student(
        id: id,
        name: d['name'] as String? ?? '',
        phone: d['phone'] as String? ?? '',
        ageGroup: _enum(AgeGroup.values, d['ageGroup'], AgeGroup.adult),
        level: d['level'] as String? ?? studentLevels.first,
        classType: _enum(ClassType.values, d['classType'], ClassType.group),
        monthlyFee: _double(d['monthlyFee']),
        dueDay: (_int(d['dueDay']) ?? 1).clamp(1, 28),
        createdAt: _date(d['createdAt']) ?? DateTime(2026, 1, 1),
        notes: d['notes'] as String? ?? '',
        email: d['email'] as String? ?? '',
        isActive: d['isActive'] as bool? ?? true,
      );

  // ---- Classes: classes/{classId} ----

  static Map<String, dynamic> classToMap(ClassSession c) => {
        'title': c.title,
        'start': Timestamp.fromDate(c.start),
        'end': Timestamp.fromDate(c.end),
        'type': c.type.name,
        'location': c.location,
        'studentIds': c.studentIds,
        'isCancelled': c.isCancelled,
        'conflictIds': c.conflictIds,
      };

  static ClassSession classFromMap(String id, Map<String, dynamic> d) {
    final start = _date(d['start']) ?? DateTime(2026, 1, 1);
    return ClassSession(
      id: id,
      title: d['title'] as String? ?? '',
      start: start,
      end: _date(d['end']) ?? start.add(const Duration(hours: 1)),
      type: _enum(ClassType.values, d['type'], ClassType.group),
      location: d['location'] as String? ?? '',
      studentIds: _strings(d['studentIds']),
      isCancelled: d['isCancelled'] as bool? ?? false,
      conflictIds: _strings(d['conflictIds']),
    );
  }

  // ---- Attendance: classes/{classId}/attendance/{studentId} ----

  static Map<String, dynamic> attendanceToMap(AttendanceRecord r) => {
        'studentId': r.studentId,
        'status': r.status.name,
        'markedAt': Timestamp.fromDate(r.markedAt),
      };

  static AttendanceRecord attendanceFromMap(
          String classId, String studentId, Map<String, dynamic> d) =>
      AttendanceRecord(
        classId: classId,
        studentId: studentId,
        status: _enum(
            AttendanceStatus.values, d['status'], AttendanceStatus.present),
        markedAt: _date(d['markedAt']) ?? DateTime(2026, 1, 1),
      );

  // ---- Payments: payments/{paymentId} ----

  static Map<String, dynamic> paymentToMap(Payment p) => {
        'studentId': p.studentId,
        'year': p.year,
        'month': p.month,
        'amount': p.amount,
        'paidOn': Timestamp.fromDate(p.paidOn),
        'recordedAt': Timestamp.fromDate(p.recordedAt),
        'method': p.method.name,
        'isDeposit': p.isDeposit,
        // The photo stays on the phone that took it (no Firebase Storage
        // yet), so this path only works on that phone.
        'receiptLocalPath': p.receiptPath,
        'note': p.note,
      };

  static Payment paymentFromMap(String id, Map<String, dynamic> d) {
    final paidOn = _date(d['paidOn']) ?? DateTime(2026, 1, 1);
    return Payment(
      id: id,
      studentId: d['studentId'] as String? ?? '',
      year: _int(d['year']) ?? paidOn.year,
      month: _int(d['month']) ?? paidOn.month,
      amount: _double(d['amount']),
      paidOn: paidOn,
      recordedAt: _date(d['recordedAt']) ?? paidOn,
      method: _enum(PaymentMethod.values, d['method'], PaymentMethod.cash),
      isDeposit: d['isDeposit'] as bool? ?? false,
      receiptPath: d['receiptLocalPath'] as String?,
      note: d['note'] as String? ?? '',
    );
  }

  // ---- Progress notes: progress/{entryId} (append-only) ----

  static Map<String, dynamic> progressToMap(ProgressEntry e) => {
        'studentId': e.studentId,
        'lessonDate': Timestamp.fromDate(e.lessonDate),
        'note': e.note,
        'title': e.title,
        'createdAt': Timestamp.fromDate(e.createdAt),
      };

  static ProgressEntry progressFromMap(String id, Map<String, dynamic> d) {
    final lesson = _date(d['lessonDate']) ?? DateTime(2026, 1, 1);
    return ProgressEntry(
      id: id,
      studentId: d['studentId'] as String? ?? '',
      lessonDate: lesson,
      note: d['note'] as String? ?? '',
      title: d['title'] as String? ?? '',
      createdAt: _date(d['createdAt']) ?? lesson,
    );
  }

  // ---- Helpers ----

  static T _enum<T extends Enum>(List<T> values, Object? name, T fallback) {
    for (final v in values) {
      if (v.name == name) return v;
    }
    return fallback;
  }

  static DateTime? _date(Object? v) => switch (v) {
        Timestamp t => t.toDate(),
        DateTime d => d,
        _ => null,
      };

  static double _double(Object? v) => v is num ? v.toDouble() : 0;

  static int? _int(Object? v) => v is num ? v.toInt() : null;

  static List<String> _strings(Object? v) =>
      v is List ? [for (final e in v) if (e is String) e] : const [];
}
