import '../models/app_notification.dart';

abstract class NotificationRepository {
  /// The notifications for [uid], newest first.
  Future<List<AppNotification>> fetchFor(String uid);

  Future<void> markRead(Iterable<String> ids);
}

/// In-memory version for tests and the mock app.
class MockNotificationRepository implements NotificationRepository {
  MockNotificationRepository({
    this.delay = const Duration(milliseconds: 300),
    List<AppNotification> seed = const [],
  }) : _items = {for (final n in seed) n.id: n};

  final Duration delay;
  final Map<String, AppNotification> _items;

  /// Like the server making a new notification.
  void add(AppNotification n) => _items[n.id] = n;

  @override
  Future<List<AppNotification>> fetchFor(String uid) async {
    await Future<void>.delayed(delay);
    return _items.values.where((n) => n.uid == uid).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<void> markRead(Iterable<String> ids) async {
    await Future<void>.delayed(delay);
    for (final id in ids) {
      if (_items[id] case final n?) _items[id] = n.asRead();
    }
  }
}
