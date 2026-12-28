import 'enums.dart';
import 'student.dart';

class ClassSession {
  const ClassSession({
    required this.id,
    required this.title,
    required this.start,
    required this.end,
    required this.type,
    required this.location,
    required this.studentIds,
    this.isCancelled = false,
    this.conflictIds = const [],
  });

  final String id;
  final String title;
  final DateTime start;
  final DateTime end;
  final ClassType type;
  final String location;
  final List<String> studentIds;

  /// FR-18: a cancelled class gets no reminder.
  final bool isCancelled;

  /// FR-07: ids of the classes it clashed with when the tutor chose
  /// "Save anyway" (TC-44). Empty when there was no clash.
  final List<String> conflictIds;

  bool get hasConflict => conflictIds.isNotEmpty;

  /// True when the class starts on the same calendar day as [day].
  bool isOn(DateTime day) =>
      start.year == day.year && start.month == day.month && start.day == day.day;

  /// How long before the class the reminder is sent (FR-18).
  static const reminderLead = Duration(hours: 1);

  /// FR-06: the end time must be after the start time.
  /// Returns an error message, or null when the times are valid.
  static String? validateTimeRange(DateTime start, DateTime end) {
    if (!end.isAfter(start)) return 'End time must be after the start time';
    return null;
  }

  /// FR-06: who may be in a class of this [type]. A one-to-one class has
  /// one student, and a student registered as one-to-one is never put in
  /// a class with others. [find] looks up a student by id.
  /// Returns an error message, or null when the students are valid.
  static String? validateStudents(
    ClassType type,
    Iterable<String> studentIds,
    Student? Function(String id) find,
  ) {
    if (studentIds.isEmpty) return 'Choose at least one student';
    if (studentIds.length == 1) return null;
    if (type == ClassType.oneToOne) {
      return 'Choose only one student for a one-to-one class';
    }
    for (final id in studentIds) {
      final s = find(id);
      if (s != null && s.classType == ClassType.oneToOne) {
        return '${s.name} is registered for one-to-one classes, so no other '
            'student can join this class';
      }
    }
    return null;
  }

  /// FR-07 overlap test. Back-to-back classes (one ends exactly when the
  /// next starts) do not overlap.
  bool overlaps(ClassSession other) =>
      start.isBefore(other.end) && other.start.isBefore(end);

  /// FR-07: the classes in [existing] that clash with this one.
  /// Cancelled classes and this class itself (when editing) are ignored.
  List<ClassSession> findClashes(Iterable<ClassSession> existing) => [
        for (final c in existing)
          if (c.id != id && !c.isCancelled && overlaps(c)) c,
      ];

  /// FR-18: when the reminder should be sent, or null if there is none.
  DateTime? get reminderTime => isCancelled ? null : start.subtract(reminderLead);

  ClassSession copyWith({
    String? id,
    String? title,
    DateTime? start,
    DateTime? end,
    ClassType? type,
    String? location,
    List<String>? studentIds,
    bool? isCancelled,
    List<String>? conflictIds,
  }) {
    return ClassSession(
      id: id ?? this.id,
      title: title ?? this.title,
      start: start ?? this.start,
      end: end ?? this.end,
      type: type ?? this.type,
      location: location ?? this.location,
      studentIds: studentIds ?? this.studentIds,
      isCancelled: isCancelled ?? this.isCancelled,
      conflictIds: conflictIds ?? this.conflictIds,
    );
  }
}
