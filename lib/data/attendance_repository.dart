import '../models/attendance.dart';

/// Screens and providers depend only on this interface.
/// The Firestore version (lib/data/firestore) replaces [MockAttendanceRepository] later.
abstract class AttendanceRepository {
  /// The records of one class (empty when attendance was not taken).
  Future<List<AttendanceRecord>> fetchForClass(String classId);

  /// Records for several classes at once, keyed by class id.
  /// Classes without attendance are left out of the map.
  Future<Map<String, List<AttendanceRecord>>> fetchForClasses(
      Iterable<String> classIds);

  /// One student's own records in [classIds] (the student's view, which
  /// may read only its own attendance).
  Future<List<AttendanceRecord>> fetchForStudent(
      String studentId, Iterable<String> classIds);

  /// FR-08: replaces all records of [classId] with [records], so each
  /// student has one record per class.
  Future<List<AttendanceRecord>> saveForClass(
      String classId, List<AttendanceRecord> records);
}

/// In-memory data for development. Data resets when the app restarts.
class MockAttendanceRepository implements AttendanceRepository {
  MockAttendanceRepository({
    this.delay = const Duration(milliseconds: 300),
    Map<String, List<AttendanceRecord>>? seed,
  }) : _byClass = {...(seed ?? sampleAttendance(DateTime.now()))};

  /// Fake network delay so loading states are visible.
  final Duration delay;
  final Map<String, List<AttendanceRecord>> _byClass;

  @override
  Future<List<AttendanceRecord>> fetchForClass(String classId) async {
    await Future<void>.delayed(delay);
    return List.unmodifiable(_byClass[classId] ?? const []);
  }

  @override
  Future<Map<String, List<AttendanceRecord>>> fetchForClasses(
      Iterable<String> classIds) async {
    await Future<void>.delayed(delay);
    return {
      for (final id in classIds)
        if (_byClass[id]?.isNotEmpty ?? false)
          id: List.unmodifiable(_byClass[id]!),
    };
  }

  @override
  Future<List<AttendanceRecord>> fetchForStudent(
      String studentId, Iterable<String> classIds) async {
    await Future<void>.delayed(delay);
    return [
      for (final id in classIds)
        for (final r in _byClass[id] ?? const <AttendanceRecord>[])
          if (r.studentId == studentId) r,
    ];
  }

  @override
  Future<List<AttendanceRecord>> saveForClass(
      String classId, List<AttendanceRecord> records) async {
    await Future<void>.delayed(delay);
    var cleaned = <AttendanceRecord>[];
    for (final r in records) {
      if (r.classId != classId) {
        throw ArgumentError('Record for ${r.classId} saved under $classId');
      }
      cleaned = AttendanceRecord.upsert(cleaned, r);
    }
    _byClass[classId] = cleaned;
    return List.unmodifiable(cleaned);
  }
}

/// Yesterday's class "c6" (Aisyah) already has attendance, so the
/// "Attendance taken" state is visible in the app.
Map<String, List<AttendanceRecord>> sampleAttendance(DateTime now) => {
      'c6': [
        AttendanceRecord(
          classId: 'c6',
          studentId: 's3',
          status: AttendanceStatus.present,
          markedAt: DateTime(now.year, now.month, now.day - 1, 17, 5),
        ),
      ],
    };
