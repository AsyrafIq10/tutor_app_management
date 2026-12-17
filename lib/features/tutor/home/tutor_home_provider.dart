import 'package:flutter/foundation.dart';

import '../../../data/class_repository.dart';
import '../../../models/class_session.dart';
import '../../../models/payment.dart';

/// Data for the Home tab: today's classes and this month's overdue fees.
class TutorHomeProvider extends ChangeNotifier {
  /// [loadOverdue] works out this month's overdue fees from the real
  /// payments (PaymentsProvider.overdueThisMonth in the app).
  TutorHomeProvider(this._classes, this._loadOverdue,
      {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final ClassRepository _classes;
  final Future<List<MonthFee>> Function() _loadOverdue;
  final DateTime Function() _clock;

  bool _loading = false;
  String? _error;
  List<ClassSession> _today = [];
  List<MonthFee> _overdue = [];

  bool get loading => _loading;
  String? get error => _error;
  List<ClassSession> get todayClasses => _today;
  List<MonthFee> get overdue => _overdue;

  /// What overdue students still owe this month.
  double get overdueTotal => _overdue.fold(0, (sum, f) => sum + f.remaining);

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final results = await Future.wait([
        _classes.fetchForDay(_clock()),
        _loadOverdue(),
      ]);
      _today = [...results[0] as List<ClassSession>]
        ..sort((a, b) => a.start.compareTo(b.start));
      _overdue = results[1] as List<MonthFee>;
    } catch (_) {
      _error = 'Could not load today\'s overview. Pull down to try again.';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }
}
