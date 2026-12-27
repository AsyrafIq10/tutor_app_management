import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/router/app_router.dart';
import '../../services/push_service.dart';
import '../auth/auth_provider.dart';
import 'notifications_provider.dart';

/// Wraps the whole app and reacts to push notifications:
/// - a message while the app is open: a short banner, and the red dot;
/// - a tap on a notification: open the Notifications screen;
/// - back from the background: load the list again.
class PushListener extends StatefulWidget {
  const PushListener({super.key, required this.router, required this.child});

  final GoRouter router;
  final Widget child;

  @override
  State<PushListener> createState() => _PushListenerState();
}

class _PushListenerState extends State<PushListener> {
  late final AuthProvider _auth;
  late final NotificationsProvider _notifications;
  late final AppLifecycleListener _lifecycle;
  final _subscriptions = <StreamSubscription<void>>[];

  /// Tapped before the saved login was restored: open after that.
  bool _openAfterLogin = false;

  @override
  void initState() {
    super.initState();
    _auth = context.read<AuthProvider>()..addListener(_onAuthChanged);
    _notifications = context.read<NotificationsProvider>();
    _lifecycle = AppLifecycleListener(onResume: _notifications.load);
    final push = context.read<PushService?>();
    if (push == null) return;
    _subscriptions
      ..add(push.received.listen(_onReceived))
      ..add(push.opened.listen((_) => _openList()));
    push.openedFromLaunch().then((tapped) {
      if (tapped && mounted) _openList();
    }, onError: (_) {});
  }

  void _onReceived(String title) {
    if (_auth.status != AuthStatus.authenticated) return;
    _notifications.load();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(title.isEmpty ? 'New notification' : title),
        action: SnackBarAction(label: 'View', onPressed: _openList),
      ));
  }

  void _openList() {
    switch (_auth.status) {
      case AuthStatus.unknown:
        _openAfterLogin = true;
      case AuthStatus.unauthenticated:
        break; // the login screen is already open
      case AuthStatus.authenticated:
        _notifications.load();
        if (widget.router.state.matchedLocation != notificationsRoute) {
          widget.router.push(notificationsRoute);
        }
    }
  }

  void _onAuthChanged() {
    if (!_openAfterLogin || _auth.status == AuthStatus.unknown) return;
    _openAfterLogin = false;
    // Wait until the router has moved from the splash to the home screen,
    // so Back goes to Home.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openList();
    });
  }

  @override
  void dispose() {
    _auth.removeListener(_onAuthChanged);
    _lifecycle.dispose();
    for (final s in _subscriptions) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
