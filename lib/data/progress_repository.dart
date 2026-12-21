import '../models/progress_entry.dart';

/// Screens and providers depend only on this interface.
/// FR-15 / FR-16: notes are append-only (no update or delete), which the
/// Firestore rules also enforce.
abstract class ProgressRepository {
  /// One student's notes, in no particular order.
  Future<List<ProgressEntry>> fetchForStudent(String studentId);

  /// Saves a new note and returns it with its final id.
  Future<ProgressEntry> add(ProgressEntry entry);
}

/// In-memory data for development. Data resets when the app restarts.
class MockProgressRepository implements ProgressRepository {
  MockProgressRepository({
    this.delay = const Duration(milliseconds: 300),
    List<ProgressEntry>? seed,
  }) : _entries = [...(seed ?? sampleProgress(DateTime.now()))];

  /// Fake network delay so loading states are visible.
  final Duration delay;
  final List<ProgressEntry> _entries;
  int _nextId = 100;

  @override
  Future<List<ProgressEntry>> fetchForStudent(String studentId) async {
    await Future<void>.delayed(delay);
    return List.unmodifiable(_entries.where((e) => e.studentId == studentId));
  }

  @override
  Future<ProgressEntry> add(ProgressEntry entry) async {
    await Future<void>.delayed(delay);
    final saved = ProgressEntry(
      id: 'e${_nextId++}',
      studentId: entry.studentId,
      lessonDate: entry.lessonDate,
      note: entry.note,
      title: entry.title,
      createdAt: entry.createdAt,
    );
    _entries.add(saved);
    return saved;
  }
}

/// A few notes for Daniel (s1) and Aisyah (s3), matching the sample
/// students and classes.
List<ProgressEntry> sampleProgress(DateTime now) {
  ProgressEntry e(String id, String student, int daysAgo, String title,
      String note) {
    final day = DateTime(now.year, now.month, now.day - daysAgo);
    return ProgressEntry(
      id: id,
      studentId: student,
      lessonDate: day,
      note: note,
      title: title,
      createdAt: day.add(const Duration(hours: 18)),
    );
  }

  return [
    e('e1', 's3', 15, 'Greetings and numbers',
        'Learned greetings and numbers 1 to 10. Very keen.'),
    e('e2', 's3', 8, 'Tones 2 and 3',
        'Tones 2 and 3 still mixed up. Practise with the tone chart.'),
    e('e3', 's3', 1, 'Tones & greetings',
        'Tones much better today. Read the dialogue on page 12 well.'),
    e('e4', 's1', 10, 'HSK 2 vocabulary',
        'HSK 2 vocabulary list 3 done. Needs more listening practice.'),
    e('e5', 's1', 3, 'Listening quiz',
        'Good listening quiz (8/10). Next: measure words.'),
  ];
}
