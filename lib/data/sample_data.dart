import 'package:cloud_firestore/cloud_firestore.dart';

import 'attendance_repository.dart';
import 'class_repository.dart';
import 'firestore/firestore_mappers.dart';
import 'firestore/firestore_repositories.dart';
import 'payment_repository.dart';
import 'progress_repository.dart';
import 'student_repository.dart';

/// Fills an empty database with the sample students, classes, attendance,
/// payments and progress notes, so the app can be tested without typing everything.
/// Screens see only this interface.
abstract class SampleDataService {
  Future<void> load();
}

/// Writes the same sample data the mock repositories use into Firestore,
/// in one batch (all or nothing). Uses fixed ids (s1, c1, ...), so running
/// it twice overwrites instead of making copies.
class FirestoreSampleData implements SampleDataService {
  FirestoreSampleData(this._db, {this.writeWait = defaultWriteWait});

  final FirebaseFirestore _db;
  final Duration writeWait;

  @override
  Future<void> load({DateTime? now}) {
    final today = now ?? DateTime.now();
    final batch = _db.batch();

    for (final s in sampleStudents()) {
      batch.set(_db.collection(FirestorePaths.students).doc(s.id),
          FirestoreMappers.studentToMap(s));
    }
    for (final c in sampleClasses(today)) {
      batch.set(_db.collection(FirestorePaths.classes).doc(c.id),
          FirestoreMappers.classToMap(c));
    }
    sampleAttendance(today).forEach((classId, records) {
      for (final r in records) {
        batch.set(
          _db
              .collection(FirestorePaths.classes)
              .doc(classId)
              .collection(FirestorePaths.attendance)
              .doc(r.studentId),
          FirestoreMappers.attendanceToMap(r),
        );
      }
    });
    for (final p in samplePayments(today)) {
      batch.set(_db.collection(FirestorePaths.payments).doc(p.id),
          FirestoreMappers.paymentToMap(p));
    }
    for (final e in sampleProgress(today)) {
      batch.set(_db.collection(FirestorePaths.progress).doc(e.id),
          FirestoreMappers.progressToMap(e));
    }
    return writeOrQueue(batch.commit(), writeWait);
  }
}
