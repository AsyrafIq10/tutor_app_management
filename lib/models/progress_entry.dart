/// FR-15: one progress note. Append-only, so there is no copyWith or update.
class ProgressEntry {
  const ProgressEntry({
    required this.id,
    required this.studentId,
    required this.lessonDate,
    required this.note,
    required this.createdAt,
    this.title = '',
  });

  final String id;
  final String studentId;
  final DateTime lessonDate;
  final String note;
  final DateTime createdAt;

  /// Optional short title, e.g. "Tones & greetings" ('' when not given).
  final String title;

  /// FR-15 / FR-16: entries in date order (oldest lesson first), only for
  /// [studentId] when given.
  static List<ProgressEntry> timeline(
    Iterable<ProgressEntry> entries, {
    String? studentId,
  }) =>
      [
        for (final e in entries)
          if (studentId == null || e.studentId == studentId) e,
      ]..sort((a, b) {
          final byDate = a.lessonDate.compareTo(b.lessonDate);
          return byDate != 0 ? byDate : a.createdAt.compareTo(b.createdAt);
        });
}
