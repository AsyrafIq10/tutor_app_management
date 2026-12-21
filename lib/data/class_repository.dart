import '../models/class_session.dart';
import '../models/enums.dart';

/// Screens and providers depend only on this interface.
/// The Firestore version (lib/data/firestore) replaces [MockClassRepository] later.
abstract class ClassRepository {
  /// Classes that start on the same calendar day as [day].
  Future<List<ClassSession>> fetchForDay(DateTime day);

  /// Classes that start at or after [from] and before [to].
  Future<List<ClassSession>> fetchRange(DateTime from, DateTime to);

  /// Every class [studentId] is in (the student's own view).
  Future<List<ClassSession>> fetchForStudent(String studentId);

  /// The class with this id, or null if there is none.
  Future<ClassSession?> fetchById(String id);

  /// Saves a new class and returns it with its final id.
  Future<ClassSession> add(ClassSession session);

  /// Replaces an existing class (edit, cancel). Throws if it does not exist.
  Future<ClassSession> update(ClassSession session);
}

/// In-memory data for development. Data resets when the app restarts.
/// The seed classes are dated around today so the app always has data.
class MockClassRepository implements ClassRepository {
  MockClassRepository({
    this.delay = const Duration(milliseconds: 400),
    List<ClassSession>? seed,
  }) : _classes = [...(seed ?? sampleClasses(DateTime.now()))];

  /// Fake network delay so loading states are visible.
  final Duration delay;
  final List<ClassSession> _classes;
  int _nextId = 100;

  @override
  Future<List<ClassSession>> fetchForDay(DateTime day) {
    final from = DateTime(day.year, day.month, day.day);
    return fetchRange(from, DateTime(day.year, day.month, day.day + 1));
  }

  @override
  Future<List<ClassSession>> fetchRange(DateTime from, DateTime to) async {
    await Future<void>.delayed(delay);
    return List.unmodifiable([
      for (final c in _classes)
        if (!c.start.isBefore(from) && c.start.isBefore(to)) c,
    ]);
  }

  @override
  Future<List<ClassSession>> fetchForStudent(String studentId) async {
    await Future<void>.delayed(delay);
    return List.unmodifiable(
        _classes.where((c) => c.studentIds.contains(studentId)));
  }

  @override
  Future<ClassSession?> fetchById(String id) async {
    await Future<void>.delayed(delay);
    for (final c in _classes) {
      if (c.id == id) return c;
    }
    return null;
  }

  @override
  Future<ClassSession> add(ClassSession session) async {
    await Future<void>.delayed(delay);
    final saved = session.copyWith(id: 'c${_nextId++}');
    _classes.add(saved);
    return saved;
  }

  @override
  Future<ClassSession> update(ClassSession session) async {
    await Future<void>.delayed(delay);
    final index = _classes.indexWhere((c) => c.id == session.id);
    if (index < 0) throw StateError('Class ${session.id} not found');
    _classes[index] = session;
    return session;
  }
}

List<ClassSession> sampleClasses(DateTime now) {
  DateTime at(int dayOffset, int hour, int minute) =>
      DateTime(now.year, now.month, now.day + dayOffset, hour, minute);

  return [
    ClassSession(
      id: 'c1',
      title: 'HSK 1 Group',
      start: at(0, 10, 0),
      end: at(0, 11, 30),
      type: ClassType.group,
      location: 'Online (Google Meet)',
      studentIds: const ['s3', 's4', 's6'],
    ),
    ClassSession(
      id: 'c2',
      title: 'Daniel Lim',
      start: at(0, 15, 0),
      end: at(0, 16, 0),
      type: ClassType.oneToOne,
      location: 'Home studio',
      studentIds: const ['s1'],
    ),
    ClassSession(
      id: 'c3',
      title: 'HSK 3 Adults',
      start: at(0, 20, 0),
      end: at(0, 21, 30),
      type: ClassType.group,
      location: 'Online (Zoom)',
      studentIds: const ['s2', 's5'],
    ),
    ClassSession(
      id: 'c4',
      title: 'Kevin Wong',
      start: at(1, 17, 0),
      end: at(1, 18, 0),
      type: ClassType.oneToOne,
      location: 'Home studio',
      studentIds: const ['s2'],
    ),
    ClassSession(
      id: 'c5',
      title: 'HSK 1 Group',
      start: at(2, 10, 0),
      end: at(2, 11, 30),
      type: ClassType.group,
      location: 'Online (Google Meet)',
      studentIds: const ['s3', 's4', 's6'],
    ),
    ClassSession(
      id: 'c6',
      title: 'Aisyah Rahman',
      start: at(-1, 16, 0),
      end: at(-1, 17, 0),
      type: ClassType.oneToOne,
      location: 'Online (Zoom)',
      studentIds: const ['s3'],
    ),
  ];
}
