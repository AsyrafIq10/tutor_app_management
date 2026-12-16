import 'package:flutter_test/flutter_test.dart';
import 'package:tutor_app_management/data/class_repository.dart';
import 'package:tutor_app_management/features/tutor/schedule/schedule_provider.dart';
import 'package:tutor_app_management/models/class_session.dart';
import 'package:tutor_app_management/models/enums.dart';

/// Wednesday 16 December 2026, 9:00 am.
final _now = DateTime(2026, 12, 16, 9);

ClassSession _class(String id, int day, int startH, int endH,
        {bool cancelled = false, String title = ''}) =>
    ClassSession(
      id: id,
      title: title.isEmpty ? 'Class $id' : title,
      start: DateTime(2026, 12, day, startH),
      end: DateTime(2026, 12, day, endH),
      type: ClassType.group,
      location: 'Online',
      studentIds: const ['s1'],
      isCancelled: cancelled,
    );

void main() {
  late MockClassRepository repo;
  late ScheduleProvider schedule;

  setUp(() async {
    repo = MockClassRepository(delay: Duration.zero, seed: [
      _class('a', 16, 15, 16),
      _class('b', 16, 10, 11),
      _class('c', 17, 10, 11, cancelled: true),
      _class('d', 23, 10, 11), // next week
    ]);
    schedule = ScheduleProvider(repo, clock: () => _now);
    await schedule.load();
  });

  test('the week runs Monday to Sunday around today', () {
    expect(schedule.selectedDay, DateTime(2026, 12, 16));
    expect(schedule.weekStart, DateTime(2026, 12, 14));
    expect(schedule.weekDays.last, DateTime(2026, 12, 20));
    expect(schedule.weekLoaded, isTrue);
  });

  test('a day\'s classes are listed in time order', () {
    expect(schedule.classesOn(DateTime(2026, 12, 16)).map((c) => c.id),
        ['b', 'a']);
  });

  test('cancelled classes are listed but give no dot in the week strip', () {
    expect(schedule.classesOn(DateTime(2026, 12, 17)), hasLength(1));
    expect(schedule.hasClassesOn(DateTime(2026, 12, 17)), isFalse);
    expect(schedule.hasClassesOn(DateTime(2026, 12, 16)), isTrue);
  });

  test('moving to the next week loads that week', () async {
    schedule.nextWeek();
    expect(schedule.weekLoaded, isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(schedule.weekStart, DateTime(2026, 12, 21));
    expect(schedule.weekLoaded, isTrue);
    expect(schedule.classesOn(DateTime(2026, 12, 23)).single.id, 'd');

    schedule.goToToday();
    await Future<void>.delayed(Duration.zero);
    expect(schedule.selectedDay, DateTime(2026, 12, 16));
  });

  test('TC-11 (logic) saving a new class adds it and jumps to its day',
      () async {
    final saved = await schedule.save(_class('', 18, 14, 15, title: 'HSK 2'));
    expect(saved.id, isNotEmpty);
    expect(schedule.revision, 1);
    expect(schedule.selectedDay, DateTime(2026, 12, 18));
    expect(schedule.classesOn(DateTime(2026, 12, 18)).single.title, 'HSK 2');
  });

  test('TC-44 (logic) "Save anyway" keeps the conflict on the class',
      () async {
    final draft = _class('', 16, 10, 11, title: 'Clashing');
    final clashes = await schedule.clashesFor(draft);
    expect(clashes.map((c) => c.id), ['b']);

    final saved = await schedule.save(draft,
        conflictIds: [for (final c in clashes) c.id]);
    expect(saved.hasConflict, isTrue);
    expect(saved.conflictIds, ['b']);
  });

  test('clashes are found on days outside the loaded week', () async {
    final clashes = await schedule.clashesFor(_class('', 23, 10, 12));
    expect(clashes.map((c) => c.id), ['d']);
  });

  test('editing a class does not clash with itself', () async {
    final original = (await schedule.findById('b'))!;
    final moved = original.copyWith(end: DateTime(2026, 12, 16, 12));
    expect(await schedule.clashesFor(moved), isEmpty);

    await schedule.save(moved);
    expect(schedule.classesOn(DateTime(2026, 12, 16)), hasLength(2));
    expect((await repo.fetchById('b'))!.end, DateTime(2026, 12, 16, 12));
  });

  test('saving with an end time before the start time is refused', () {
    expect(
      () => schedule.save(_class('', 18, 15, 14)),
      throwsArgumentError,
    );
  });

  test('cancelling keeps the class but marks it cancelled', () async {
    final a = (await schedule.findById('a'))!;
    await schedule.cancel(a);
    expect(schedule.revision, 1);
    final after = schedule.classesOn(DateTime(2026, 12, 16));
    expect(after, hasLength(2));
    expect(after.firstWhere((c) => c.id == 'a').isCancelled, isTrue);
    expect(after.firstWhere((c) => c.id == 'a').reminderTime, isNull);
  });

  test('findById also finds classes outside the loaded week', () async {
    expect((await schedule.findById('d'))?.id, 'd');
    expect(await schedule.findById('nope'), isNull);
  });

  test('a load error shows a message', () async {
    final failing = ScheduleProvider(_FailingRepo(), clock: () => _now);
    await failing.load();
    expect(failing.error, isNotNull);
    expect(failing.weekLoaded, isFalse);
    expect(failing.loading, isFalse);
  });
}

class _FailingRepo extends MockClassRepository {
  _FailingRepo() : super(delay: Duration.zero, seed: const []);

  @override
  Future<List<ClassSession>> fetchRange(DateTime from, DateTime to) =>
      Future.error(Exception('offline'));
}
