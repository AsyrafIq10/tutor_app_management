import 'package:flutter/foundation.dart';

import '../../data/notification_repository.dart';
import '../../models/app_notification.dart';
import '../auth/auth_provider.dart';

/// The logged-in user's notifications, for the bell and the list (UI-12).
/// Loads again when another user logs in.
class NotificationsProvider extends ChangeNotifier {
  NotificationsProvider(this._repo, this._auth) {
    _auth.addListener(_onAuthChanged);
    _onAuthChanged();
  }

  final NotificationRepository _repo;
  final AuthProvider _auth;

  String? _uid;
  List<AppNotification> _items = const [];
  bool _loaded = false;
  String? _error;
  bool _disposed = false;

  List<AppNotification> get items => _items;
  bool get loaded => _loaded;
  String? get error => _error;
  int get unread => _items.where((n) => !n.read).length;

  void _onAuthChanged() {
    final uid = _auth.user?.uid;
    if (uid == _uid) return;
    _uid = uid;
    _items = const [];
    _loaded = false;
    _error = null;
    _notify();
    if (uid != null) load();
  }

  Future<void> load() async {
    final uid = _uid;
    if (uid == null) return;
    try {
      final items = await _repo.fetchFor(uid);
      if (uid != _uid) return; // another user logged in while loading
      _items = items;
      _loaded = true;
      _error = null;
    } catch (_) {
      if (uid != _uid) return;
      _error = 'Could not load your notifications.';
    }
    _notify();
  }

  Future<void> markRead(AppNotification n) => _markRead([n]);

  Future<void> markAllRead() => _markRead(_items);

  Future<void> _markRead(List<AppNotification> list) async {
    final ids = {for (final n in list) if (!n.read) n.id};
    if (ids.isEmpty) return;
    // Show it at once; the list is loaded again if saving fails.
    _items = [for (final n in _items) ids.contains(n.id) ? n.asRead() : n];
    _notify();
    try {
      await _repo.markRead(ids);
    } catch (_) {
      await load();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _auth.removeListener(_onAuthChanged);
    super.dispose();
  }
}
