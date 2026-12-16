import 'package:flutter/foundation.dart';

import '../../../data/class_repository.dart';
import '../../../models/class_session.dart';

/// FR-06 / FR-07: the Schedule tab. Shows one week at a time, with one
/// selected day. Saving checks the time rule and the clash rule.
class ScheduleProvider extends ChangeNotifier {
  ScheduleProvider(this._repository, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now {
    _selectedDay = dateOnly(_clock());
  }

  final ClassRepository _repository;
  final DateTime Function() _clock;

  late DateTime _selectedDay;
  DateTime? _loadedWeek;
  List<ClassSession> _week = [];
  bool _loading = false;
  String? _error;
  int _revision = 0;
  int _request = 0;

  DateTime get selectedDay => _selectedDay;
  DateTime get today => dateOnly(_clock());
  bool get loading => _loading;
  String? get error => _error;

  /// Goes up by one after every save or cancel. Other screens (Home)
  /// listen for this and reload.
  int get revision => _revision;

  /// True when the week of [selectedDay] has finished loading.
  bool get weekLoaded => _loadedWeek == weekStart;

  /// Monday of the selected week.
  DateTime get weekStart => weekStartOf(_selectedDay);

  /// Monday to Sunday of the selected week.
  List<DateTime> get weekDays {
    final m = weekStart;
    return [for (var i = 0; i < 7; i++) DateTime(m.year, m.month, m.day + i)];
  }

  /// The classes of [day] in time order. Cancelled classes are included
  /// so the tutor can still see them.
  List<ClassSession> classesOn(DateTime day) =>
      [for (final c in _week) if (c.isOn(day)) c]
        ..sort((a, b) => a.start.compareTo(b.start));

  /// For the dot under each day in the week strip.
  bool hasClassesOn(DateTime day) =>
      _week.any((c) => c.isOn(day) && !c.isCancelled);

  Future<void> load() async {
    final week = weekStart;
    final request = ++_request;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final result = await _repository.fetchRange(
        week,
        DateTime(week.year, week.month, week.day + 7),
      );
      // The tutor may have moved to another week while this was loading.
      if (request != _request) return;
      _week = [...result];
      _loadedWeek = week;
    } catch (_) {
      if (request != _request) return;
      _error = 'Could not load the schedule. Please try again.';
    } finally {
      if (request == _request) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  /// Loads only the first time it is called.
  Future<void> ensureLoaded() async {
    if (weekLoaded || _loading) return;
    await load();
  }

  void selectDay(DateTime day) {
    final newDay = dateOnly(day);
    if (newDay == _selectedDay) return;
    final changedWeek = weekStartOf(newDay) != weekStart;
    _selectedDay = newDay;
    if (changedWeek) {
      load();
    } else {
      notifyListeners();
    }
  }

  void goToToday() => selectDay(today);

  void previousWeek() => selectDay(_addDays(_selectedDay, -7));

  void nextWeek() => selectDay(_addDays(_selectedDay, 7));

  /// Finds a class for the edit screen, also outside the loaded week.
  Future<ClassSession?> findById(String id) async {
    for (final c in _week) {
      if (c.id == id) return c;
    }
    return _repository.fetchById(id);
  }

  /// FR-07: the classes on the same day that clash with [draft].
  Future<List<ClassSession>> clashesFor(ClassSession draft) async {
    final sameDay = await _repository.fetchForDay(draft.start);
    return draft.findClashes(sameDay);
  }

  /// Adds (empty id) or updates [draft]. [conflictIds] records the clash
  /// when the tutor chose "Save anyway" (TC-44). Jumps to the class's day.
  Future<ClassSession> save(
    ClassSession draft, {
    List<String> conflictIds = const [],
  }) async {
    final error = ClassSession.validateTimeRange(draft.start, draft.end);
    if (error != null) throw ArgumentError(error);

    final toSave = draft.copyWith(conflictIds: conflictIds);
    final saved = draft.id.isEmpty
        ? await _repository.add(toSave)
        : await _repository.update(toSave);
    _revision++;
    _selectedDay = dateOnly(saved.start);
    await load();
    return saved;
  }

  /// FR-18: a cancelled class stays in the history but gets no reminder.
  Future<void> cancel(ClassSession session) async {
    await _repository.update(session.copyWith(isCancelled: true));
    _revision++;
    await load();
  }

  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Monday of the week that contains [d].
  static DateTime weekStartOf(DateTime d) =>
      DateTime(d.year, d.month, d.day - (d.weekday - DateTime.monday));

  static DateTime _addDays(DateTime d, int days) =>
      DateTime(d.year, d.month, d.day + days);
}
