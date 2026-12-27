import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/app_user.dart';
import '../../services/auth_service.dart';
import '../../services/push_service.dart';

enum AuthStatus { unknown, unauthenticated, authenticated }

class AuthProvider extends ChangeNotifier {
  AuthProvider(this._service, {this._push});

  final AuthService _service;

  /// Null in tests that do not need notifications.
  final PushService? _push;

  AuthStatus _status = AuthStatus.unknown;
  AppUser? _user;
  bool _loading = false;
  AuthException? _error;

  AuthStatus get status => _status;
  AppUser? get user => _user;
  bool get loading => _loading;
  AuthException? get error => _error;

  Future<void> init() async {
    _user = await _service.restoreSession();
    _status =
    _user == null ? AuthStatus.unauthenticated : AuthStatus.authenticated;
    _startPush();
    notifyListeners();
  }

  Future<bool> signIn(String email, String password) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _user = await _service.signIn(email, password);
      _status = AuthStatus.authenticated;
      _startPush();
      return true;
    } on AuthException catch (e) {
      _error = e;
      return false;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// FR-02: create a student login with an invite code. On success the
  /// router sends the new student to their home screen.
  Future<bool> redeemInvite({
    required String code,
    required String email,
    required String password,
  }) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _user = await _service.redeemInvite(
          code: code, email: email, password: password);
      _status = AuthStatus.authenticated;
      _startPush();
      return true;
    } on AuthException catch (e) {
      _error = e;
      return false;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Not awaited: the user can go on while the permission box is open.
  void _startPush() {
    if (_user case final user?) unawaited(_push?.start(user.uid));
  }

  Future<void> signOut() async {
    // First, because removing the phone needs the user to be logged in.
    await _push?.stop();
    await _service.signOut();
    _user = null;
    _error = null;
    _status = AuthStatus.unauthenticated;
    notifyListeners();
  }

  void clearError() {
    if (_error == null) return;
    _error = null;
    notifyListeners();
  }
}