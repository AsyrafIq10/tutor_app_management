enum AttendanceStatus {
  present('Present'),
  absent('Absent'),
  late('Late');

  const AttendanceStatus(this.label);
  final String label;
}

/// FR-08: one record per student per class.
class AttendanceRecord {
  const AttendanceRecord({
    required this.classId,
    required this.studentId,
    required this.status,
    required this.markedAt,
  });

  final String classId;
  final String studentId;
  final AttendanceStatus status;

  /// When the record was last saved. Editing overwrites it.
  final DateTime markedAt;

  /// FR-08: absent students are flagged for follow-up.
  bool get needsFollowUp => status == AttendanceStatus.absent;

  bool sameSlot(AttendanceRecord other) =>
      classId == other.classId && studentId == other.studentId;

  /// FR-08: adds [record], replacing any earlier record for the same
  /// student in the same class, so there is never more than one.
  static List<AttendanceRecord> upsert(
    List<AttendanceRecord> records,
    AttendanceRecord record,
  ) =>
      [
        for (final r in records)
          if (!r.sameSlot(record)) r,
        record,
      ];
}

/// Counts for one class, shown on the class card.
class AttendanceSummary {
  const AttendanceSummary({
    required this.present,
    required this.late,
    required this.absent,
  });

  factory AttendanceSummary.of(Iterable<AttendanceRecord> records) {
    var present = 0, late = 0, absent = 0;
    for (final r in records) {
      switch (r.status) {
        case AttendanceStatus.present:
          present++;
        case AttendanceStatus.late:
          late++;
        case AttendanceStatus.absent:
          absent++;
      }
    }
    return AttendanceSummary(present: present, late: late, absent: absent);
  }

  final int present;
  final int late;
  final int absent;

  int get total => present + late + absent;

  /// FR-08: at least one student needs a follow-up.
  bool get needsFollowUp => absent > 0;
}
