import 'package:flutter/foundation.dart';

import '../../data/attendance_repository.dart';
import '../../data/class_repository.dart';
import '../../data/material_repository.dart';
import '../../data/payment_repository.dart';
import '../../data/progress_repository.dart';
import '../../data/student_repository.dart';
import '../../models/attendance.dart';
import '../../models/class_session.dart';
import '../../models/payment.dart';
import '../../models/progress_entry.dart';
import '../../models/student.dart';
import '../../models/study_material.dart';

/// Data for the student's own read-only view: their record, classes,
/// attendance, payments and progress notes. Loaded once and shared by all
/// the student tabs. Every read is limited to [studentId], which
/// is also all the Firestore rules allow a student to read.
class StudentPortalProvider extends ChangeNotifier {
  StudentPortalProvider({
    required this.studentId,
    required this._students,
    required this._classes,
    required this._attendance,
    required this._payments,
    required this._progress,
    required this._materials,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// From users/{uid}.studentId. Null when the tutor has not linked the
  /// account to a student yet.
  final String? studentId;

  final StudentRepository _students;
  final ClassRepository _classes;
  final AttendanceRepository _attendance;
  final PaymentRepository _payments;
  final ProgressRepository _progress;
  final MaterialRepository _materials;
  final DateTime Function() _clock;

  /// How many past classes are shown with their attendance.
  static const pastLimit = 10;

  bool _loading = false;
  bool _loaded = false;
  bool _notLinked = false;
  String? _error;
  Student? _student;
  List<ClassSession> _upcoming = [];
  List<ClassSession> _past = [];
  Map<String, AttendanceStatus> _attendanceByClass = {};
  List<MonthFee> _history = [];
  List<ProgressEntry> _notes = [];
  List<StudyMaterial> _materialList = [];

  bool get loading => _loading;
  bool get loaded => _loaded;
  String? get error => _error;

  /// The account is not linked to a student record (ask the tutor).
  bool get notLinked => _notLinked;

  Student? get student => _student;

  /// Classes that have not ended yet, soonest first (cancelled included,
  /// so the student sees the class is off).
  List<ClassSession> get upcoming => _upcoming;

  /// The latest classes that already ended (not cancelled), newest first.
  List<ClassSession> get past => _past;

  /// Attendance status of a past class, or null if not taken yet.
  AttendanceStatus? attendanceFor(String classId) => _attendanceByClass[classId];

  AttendanceSummary get attendanceSummary => AttendanceSummary.of([
        for (final e in _attendanceByClass.entries)
          AttendanceRecord(
            classId: e.key,
            studentId: studentId ?? '',
            status: e.value,
            markedAt: DateTime(2000),
          ),
      ]);

  /// FR-16: the student's progress notes, newest lesson first.
  List<ProgressEntry> get notes => _notes;

  /// FR-14: materials shared with this student, newest first.
  List<StudyMaterial> get materials => _materialList;

  /// The next class that is not cancelled, or null.
  ClassSession? get nextClass {
    for (final c in _upcoming) {
      if (!c.isCancelled) return c;
    }
    return null;
  }

  /// Months since joining, newest first.
  List<MonthFee> get history => _history;

  /// This month's fee, or null if the student joined after this month.
  MonthFee? get thisMonth {
    final now = FeeMonth.of(_clock());
    for (final f in _history) {
      if (f.year == now.year && f.month == now.month) return f;
    }
    return null;
  }

  Future<void> ensureLoaded() async {
    if (_loaded || _loading) return;
    await load();
  }

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final id = studentId;
      final student = id == null ? null : await _students.fetchById(id);
      if (id == null || student == null) {
        _notLinked = true;
        _loaded = true;
        return;
      }
      _notLinked = false;
      _student = student;

      final results = await Future.wait([
        _classes.fetchForStudent(id),
        _payments.fetchForStudent(id),
        _progress.fetchForStudent(id),
        _materials.fetchForStudent(id),
      ]);
      final classes = results[0] as List<ClassSession>;
      final payments = results[1] as List<Payment>;
      _notes = ProgressEntry.timeline(results[2] as List<ProgressEntry>)
          .reversed
          .toList();
      _materialList = results[3] as List<StudyMaterial>;
      final now = _clock();

      _upcoming = [
        for (final c in classes)
          if (c.end.isAfter(now)) c,
      ]..sort((a, b) => a.start.compareTo(b.start));
      _past = ([
        for (final c in classes)
          if (!c.end.isAfter(now) && !c.isCancelled) c,
      ]..sort((a, b) => b.start.compareTo(a.start)))
          .take(pastLimit)
          .toList();

      final records =
          await _attendance.fetchForStudent(id, _past.map((c) => c.id));
      _attendanceByClass = {
        for (final r in records) r.classId: r.status,
      };
      _history =
          paymentHistory(student: student, payments: payments, today: now);
      _loaded = true;
    } catch (_) {
      _error = 'Could not load your information. Please try again.';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }
}
