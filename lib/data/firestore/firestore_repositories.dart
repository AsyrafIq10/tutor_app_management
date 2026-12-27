import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../models/app_notification.dart';
import '../../models/attendance.dart';
import '../../models/class_session.dart';
import '../../models/payment.dart';
import '../../models/progress_entry.dart';
import '../../models/student.dart';
import '../attendance_repository.dart';
import '../class_repository.dart';
import '../notification_repository.dart';
import '../payment_repository.dart';
import '../progress_repository.dart';
import '../student_repository.dart';
import 'firestore_mappers.dart';

/// Collection names, shared with firestore.rules and the sample data.
class FirestorePaths {
  FirestorePaths._();
  static const students = 'students';
  static const classes = 'classes';
  static const attendance = 'attendance';
  static const payments = 'payments';
  static const progress = 'progress';
  static const notifications = 'notifications';
}

/// Firestore keeps a write made offline on the phone and sends it when the
/// connection is back, but the Future only finishes once the server
/// confirms. So we wait at most [wait]; after that the write is safely
/// queued, and reads already show it (TC-NF-07: the app keeps working
/// offline instead of spinning).
Future<void> writeOrQueue(Future<void> write, Duration wait) =>
    write.timeout(wait, onTimeout: () {});

const defaultWriteWait = Duration(seconds: 8);

// ---- Students ----

class FirestoreStudentRepository implements StudentRepository {
  FirestoreStudentRepository(this._db, {this.writeWait = defaultWriteWait});

  final FirebaseFirestore _db;
  final Duration writeWait;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection(FirestorePaths.students);

  @override
  Future<List<Student>> fetchAll() async {
    final snap = await _col.get();
    return [
      for (final d in snap.docs) FirestoreMappers.studentFromMap(d.id, d.data()),
    ];
  }

  @override
  Future<Student?> fetchById(String id) async {
    final snap = await _col.doc(id).get();
    final data = snap.data();
    return data == null ? null : FirestoreMappers.studentFromMap(snap.id, data);
  }

  @override
  Future<Student> update(Student student) async {
    final ref = _col.doc(student.id);
    if (!(await ref.get()).exists) {
      throw StateError('Student ${student.id} not found');
    }
    await writeOrQueue(ref.set(FirestoreMappers.studentToMap(student)), writeWait);
    return student;
  }

  @override
  Future<Student> add(Student student) async {
    final ref = _col.doc(); // the id is made on the phone, so it works offline
    final saved = student.copyWith(id: ref.id);
    await writeOrQueue(ref.set(FirestoreMappers.studentToMap(saved)), writeWait);
    return saved;
  }
}

// ---- Classes ----

class FirestoreClassRepository implements ClassRepository {
  FirestoreClassRepository(this._db, {this.writeWait = defaultWriteWait});

  final FirebaseFirestore _db;
  final Duration writeWait;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection(FirestorePaths.classes);

  @override
  Future<List<ClassSession>> fetchForDay(DateTime day) {
    final from = DateTime(day.year, day.month, day.day);
    return fetchRange(from, DateTime(day.year, day.month, day.day + 1));
  }

  @override
  Future<List<ClassSession>> fetchRange(DateTime from, DateTime to) async {
    final snap = await _col
        .where('start', isGreaterThanOrEqualTo: Timestamp.fromDate(from))
        .where('start', isLessThan: Timestamp.fromDate(to))
        .get();
    return [
      for (final d in snap.docs) FirestoreMappers.classFromMap(d.id, d.data()),
    ];
  }

  /// Only array-contains (no date filter), so no extra Firestore index
  /// is needed and the rules can check the student is in each class.
  @override
  Future<List<ClassSession>> fetchForStudent(String studentId) async {
    final snap =
        await _col.where('studentIds', arrayContains: studentId).get();
    return [
      for (final d in snap.docs) FirestoreMappers.classFromMap(d.id, d.data()),
    ];
  }

  @override
  Future<ClassSession?> fetchById(String id) async {
    final snap = await _col.doc(id).get();
    final data = snap.data();
    return data == null ? null : FirestoreMappers.classFromMap(snap.id, data);
  }

  @override
  Future<ClassSession> add(ClassSession session) async {
    final ref = _col.doc();
    final saved = session.copyWith(id: ref.id);
    await writeOrQueue(ref.set(FirestoreMappers.classToMap(saved)), writeWait);
    return saved;
  }

  @override
  Future<ClassSession> update(ClassSession session) async {
    final ref = _col.doc(session.id);
    if (!(await ref.get()).exists) {
      throw StateError('Class ${session.id} not found');
    }
    await writeOrQueue(ref.set(FirestoreMappers.classToMap(session)), writeWait);
    return session;
  }
}

// ---- Attendance ----

class FirestoreAttendanceRepository implements AttendanceRepository {
  FirestoreAttendanceRepository(this._db, {this.writeWait = defaultWriteWait});

  final FirebaseFirestore _db;
  final Duration writeWait;

  CollectionReference<Map<String, dynamic>> _col(String classId) => _db
      .collection(FirestorePaths.classes)
      .doc(classId)
      .collection(FirestorePaths.attendance);

  @override
  Future<List<AttendanceRecord>> fetchForClass(String classId) async {
    final snap = await _col(classId).get();
    return [
      for (final d in snap.docs)
        FirestoreMappers.attendanceFromMap(classId, d.id, d.data()),
    ];
  }

  @override
  Future<Map<String, List<AttendanceRecord>>> fetchForClasses(
      Iterable<String> classIds) async {
    final ids = classIds.toSet().toList();
    final lists = await Future.wait(ids.map(fetchForClass));
    return {
      for (var i = 0; i < ids.length; i++)
        if (lists[i].isNotEmpty) ids[i]: lists[i],
    };
  }

  /// Reads only classes/{id}/attendance/{studentId}: the one document a
  /// student is allowed to read in each class.
  @override
  Future<List<AttendanceRecord>> fetchForStudent(
      String studentId, Iterable<String> classIds) async {
    final ids = classIds.toSet().toList();
    final snaps =
        await Future.wait(ids.map((id) => _getOrNull(_col(id).doc(studentId))));
    return [
      for (var i = 0; i < ids.length; i++)
        if (snaps[i]?.data() case final data?)
          FirestoreMappers.attendanceFromMap(ids[i], studentId, data),
    ];
  }

  /// Offline, Firestore throws "unavailable" for a document that does not
  /// exist (attendance not taken). Treat it as missing, so the student's
  /// screens, and their downloads, still open without internet.
  static Future<DocumentSnapshot<Map<String, dynamic>>?> _getOrNull(
      DocumentReference<Map<String, dynamic>> ref) async {
    try {
      return await ref.get();
    } on FirebaseException catch (e) {
      if (e.code == 'unavailable') return null;
      rethrow;
    }
  }

  /// FR-08: one document per student (the document id is the student id),
  /// so saving again overwrites instead of adding a second record.
  /// Records are never deleted (the rules keep attendance history).
  @override
  Future<List<AttendanceRecord>> saveForClass(
      String classId, List<AttendanceRecord> records) async {
    var cleaned = <AttendanceRecord>[];
    for (final r in records) {
      if (r.classId != classId) {
        throw ArgumentError('Record for ${r.classId} saved under $classId');
      }
      cleaned = AttendanceRecord.upsert(cleaned, r);
    }
    final batch = _db.batch();
    for (final r in cleaned) {
      batch.set(_col(classId).doc(r.studentId),
          FirestoreMappers.attendanceToMap(r));
    }
    await writeOrQueue(batch.commit(), writeWait);
    return List.unmodifiable(cleaned);
  }
}

// ---- Payments ----

class FirestorePaymentRepository implements PaymentRepository {
  FirestorePaymentRepository(this._db, {this.writeWait = defaultWriteWait});

  final FirebaseFirestore _db;
  final Duration writeWait;

  /// A payment saved offline has no server time until it is sent. Until then,
  /// read an estimate, so it still sorts after the earlier payments.
  static const _read = GetOptions(
      serverTimestampBehavior: ServerTimestampBehavior.estimate);

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection(FirestorePaths.payments);

  List<Payment> _list(QuerySnapshot<Map<String, dynamic>> snap) => [
        for (final d in snap.docs)
          FirestoreMappers.paymentFromMap(d.id, d.data()),
      ];

  @override
  Future<List<Payment>> fetchForMonth(int year, int month) async =>
      _list(await _col
          .where('year', isEqualTo: year)
          .where('month', isEqualTo: month)
          .get(_read));

  @override
  Future<List<Payment>> fetchForStudent(String studentId) async =>
      _list(await _col.where('studentId', isEqualTo: studentId).get(_read));

  @override
  Future<Payment?> fetchById(String id) async {
    final snap = await _col.doc(id).get(_read);
    final data = snap.data();
    return data == null ? null : FirestoreMappers.paymentFromMap(snap.id, data);
  }

  /// The server sets the recorded time, not the phone, so the deposit order
  /// (BR-07) is right even if the phone's clock is wrong (LOGD D-08).
  @override
  Future<Payment> add(Payment payment) async {
    final ref = _col.doc();
    final saved = payment.copyWith(id: ref.id);
    await writeOrQueue(
        ref.set({
          ...FirestoreMappers.paymentToMap(saved),
          'recordedAt': FieldValue.serverTimestamp(),
        }),
        writeWait);
    return saved;
  }

  /// Editing a payment never changes its recorded time.
  @override
  Future<Payment> update(Payment payment) async {
    final ref = _col.doc(payment.id);
    if (!(await ref.get()).exists) {
      throw StateError('Payment ${payment.id} not found');
    }
    final changes = FirestoreMappers.paymentToMap(payment)
      ..remove('recordedAt');
    await writeOrQueue(ref.update(changes), writeWait);
    return payment;
  }

  @override
  Future<void> delete(String id) => writeOrQueue(_col.doc(id).delete(), writeWait);
}

// ---- Progress notes ----

class FirestoreProgressRepository implements ProgressRepository {
  FirestoreProgressRepository(this._db, {this.writeWait = defaultWriteWait});

  final FirebaseFirestore _db;
  final Duration writeWait;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection(FirestorePaths.progress);

  /// Filtered by studentId, so a student may run it for their own notes.
  @override
  Future<List<ProgressEntry>> fetchForStudent(String studentId) async {
    final snap = await _col.where('studentId', isEqualTo: studentId).get();
    return [
      for (final d in snap.docs)
        FirestoreMappers.progressFromMap(d.id, d.data()),
    ];
  }

  @override
  Future<ProgressEntry> add(ProgressEntry entry) async {
    final ref = _col.doc();
    final saved = ProgressEntry(
      id: ref.id,
      studentId: entry.studentId,
      lessonDate: entry.lessonDate,
      note: entry.note,
      title: entry.title,
      createdAt: entry.createdAt,
    );
    await writeOrQueue(ref.set(FirestoreMappers.progressToMap(saved)), writeWait);
    return saved;
  }
}

// ---- Notifications ----

/// notifications/{id}: created by the Cloud Functions (FR-17, FR-18).
class FirestoreNotificationRepository implements NotificationRepository {
  FirestoreNotificationRepository(this._db,
      {this.writeWait = defaultWriteWait});

  final FirebaseFirestore _db;
  final Duration writeWait;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection(FirestorePaths.notifications);

  /// Null for a type this version of the app does not know.
  static AppNotification? fromMap(String id, Map<String, dynamic> d) {
    final type = NotificationType.values.asNameMap()[d['type']];
    final createdAt = d['createdAt'];
    if (type == null || createdAt is! Timestamp) return null;
    return AppNotification(
      id: id,
      uid: d['uid'] as String? ?? '',
      type: type,
      title: d['title'] as String? ?? '',
      body: d['body'] as String? ?? '',
      createdAt: createdAt.toDate(),
      refId: d['refId'] as String? ?? '',
      read: d['read'] as bool? ?? false,
    );
  }

  /// Sorted here, so Firestore does not need an extra index.
  @override
  Future<List<AppNotification>> fetchFor(String uid) async {
    final snap = await _col.where('uid', isEqualTo: uid).get();
    return [for (final d in snap.docs) ?fromMap(d.id, d.data())]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<void> markRead(Iterable<String> ids) async {
    final all = ids.toList();
    // Firestore takes at most 500 changes in one batch.
    for (var i = 0; i < all.length; i += 500) {
      final batch = _db.batch();
      for (final id in all.skip(i).take(500)) {
        batch.update(_col.doc(id), {'read': true});
      }
      await writeOrQueue(batch.commit(), writeWait);
    }
  }
}
