import 'package:flutter/foundation.dart';

import '../../../data/attendance_repository.dart';
import '../../../models/attendance.dart';

/// FR-08: attendance per class. Shared by the attendance screen and the
/// class cards (which show "Attendance taken" and absent counts).
class AttendanceProvider extends ChangeNotifier {
  AttendanceProvider(this._repository, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final AttendanceRepository _repository;
  final DateTime Function() _clock;

  final Map<String, List<AttendanceRecord>> _byClass = {};
  final Set<String> _requested = {};

  /// The saved records of a class, or null if not loaded yet.
  List<AttendanceRecord>? recordsFor(String classId) => _byClass[classId];

  /// Counts for the class card, or null when attendance was not taken.
  AttendanceSummary? summaryFor(String classId) {
    final records = _byClass[classId];
    if (records == null || records.isEmpty) return null;
    return AttendanceSummary.of(records);
  }

  /// Loads the summaries for the classes on screen. Classes asked for
  /// before are skipped, so this is cheap to call after every load.
  Future<void> loadForClasses(Iterable<String> classIds) async {
    final missing = [
      for (final id in classIds)
        if (!_requested.contains(id)) id,
    ];
    if (missing.isEmpty) return;
    _requested.addAll(missing);
    try {
      final found = await _repository.fetchForClasses(missing);
      for (final id in missing) {
        _byClass[id] = found[id] ?? const [];
      }
      notifyListeners();
    } catch (_) {
      // Try again next time; the cards simply show no summary.
      _requested.removeAll(missing);
    }
  }

  /// Fresh records for the attendance screen.
  Future<List<AttendanceRecord>> loadForClass(String classId) async {
    final records = await _repository.fetchForClass(classId);
    _byClass[classId] = records;
    _requested.add(classId);
    notifyListeners();
    return records;
  }

  /// FR-08: saves one status per student. Saving again replaces the
  /// earlier records, so there is never more than one per student.
  Future<void> save(
    String classId,
    Map<String, AttendanceStatus> marks,
  ) async {
    final now = _clock();
    final records = [
      for (final e in marks.entries)
        AttendanceRecord(
          classId: classId,
          studentId: e.key,
          status: e.value,
          markedAt: now,
        ),
    ];
    final saved = await _repository.saveForClass(classId, records);
    _byClass[classId] = saved;
    _requested.add(classId);
    notifyListeners();
  }
}
