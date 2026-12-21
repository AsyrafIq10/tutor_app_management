import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/app_user.dart';
import '../models/invite.dart';

enum AuthErrorType { invalidCredentials, offline, noRole, invalidInvite, other }

class AuthException implements Exception {
  const AuthException(this.type, this.message);
  final AuthErrorType type;
  final String message;
}

class AuthService {
  AuthService({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    this.timeout = const Duration(seconds: 20),
  })  : _auth = auth ?? FirebaseAuth.instance,
        _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _db;

  /// TC-NF-07: how long to wait for Firebase before giving up with the
  /// "No internet connection" message, so the spinner never hangs forever.
  final Duration timeout;

  /// Called once at app start. Returns the saved user, or null.
  Future<AppUser?> restoreSession() async {
    final firebaseUser = await _auth.authStateChanges().first;
    if (firebaseUser == null) return null;
    try {
      return await _loadProfile(firebaseUser).timeout(
        timeout,
        onTimeout: () => throw _offline,
      );
    } on AuthException catch (e) {
      if (e.type == AuthErrorType.noRole) await _auth.signOut();
      return null;
    }
  }

  /// FR-01: sign in, then read the role from Firestore.
  Future<AppUser> signIn(String email, String password) async {
    try {
      return await _signIn(email, password).timeout(
        timeout,
        onTimeout: () => throw _offline,
      );
    } on FirebaseAuthException catch (e) {
      throw _mapAuthError(e);
    } on AuthException catch (e) {
      if (e.type == AuthErrorType.noRole) await _auth.signOut();
      rethrow;
    }
  }

  Future<AppUser> _signIn(String email, String password) async {
    final cred = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    return _loadProfile(cred.user!);
  }

  Future<void> signOut() => _auth.signOut();

  static const _badInvite = AuthException(
    AuthErrorType.invalidInvite,
    'This invite code is not valid or has expired. '
    'Ask your tutor for a new one.',
  );

  /// FR-02: a student creates their own login with the tutor's invite code.
  /// 1. Create the Firebase Auth account (email + password).
  /// 2. In ONE write: create users/{uid} as that Student and mark the
  ///    invite used. The Firestore rules allow this only for a valid,
  ///    unused, unexpired code.
  /// If step 2 fails, the new account is deleted again, so no half-made
  /// accounts are left behind.
  Future<AppUser> redeemInvite({
    required String code,
    required String email,
    required String password,
  }) async {
    final normalized = Invite.normalize(code);
    if (normalized == null) throw _badInvite;

    final UserCredential cred;
    try {
      cred = await _auth
          .createUserWithEmailAndPassword(
              email: email.trim(), password: password)
          .timeout(timeout, onTimeout: () => throw _offline);
    } on FirebaseAuthException catch (e) {
      throw _mapSignUpError(e);
    }

    final user = cred.user!;
    try {
      return await _linkInvite(user, normalized, email.trim())
          .timeout(timeout, onTimeout: () => throw _offline);
    } catch (e) {
      await _undoSignUp(user);
      if (e is AuthException) rethrow;
      if (e is FirebaseException && e.code == 'permission-denied') {
        throw _badInvite;
      }
      if (e is FirebaseException && e.code == 'unavailable') throw _offline;
      throw const AuthException(
        AuthErrorType.other,
        'Something went wrong. Please try again.',
      );
    }
  }

  Future<AppUser> _linkInvite(User user, String code, String email) async {
    final inviteRef = _db.collection('invites').doc(code);
    final snap = await inviteRef.get();
    final data = snap.data();
    if (data == null) throw _badInvite;
    final expiresAt = data['expiresAt'];
    if (data['used'] == true ||
        expiresAt is! Timestamp ||
        !DateTime.now().isBefore(expiresAt.toDate())) {
      throw _badInvite;
    }
    final studentId = data['studentId'] as String? ?? '';
    final name = data['studentName'] as String? ?? '';

    final profile = {
      'role': 'Student',
      'name': name,
      'email': email,
      'studentId': studentId,
      'inviteCode': code,
    };
    final batch = _db.batch()
      ..set(_db.collection('users').doc(user.uid), profile)
      ..update(inviteRef, {
        'used': true,
        'usedBy': user.uid,
        'usedAt': FieldValue.serverTimestamp(),
      });
    await batch.commit();
    return AppUser.fromMap(user.uid, profile, fallbackEmail: email)!;
  }

  /// Best effort: delete the account we just made, then sign out.
  Future<void> _undoSignUp(User user) async {
    try {
      await user.delete();
    } catch (_) {
      // Ignore: signing out below still leaves the user with no role.
    }
    try {
      await _auth.signOut();
    } catch (_) {}
  }

  AuthException _mapSignUpError(FirebaseAuthException e) {
    switch (e.code) {
      case 'email-already-in-use':
        return const AuthException(
          AuthErrorType.other,
          'This email already has an account. Sign in instead, '
          'or use another email.',
        );
      case 'invalid-email':
        return const AuthException(
            AuthErrorType.other, 'Enter a valid email address.');
      case 'weak-password':
        return const AuthException(AuthErrorType.other,
            'Password is too weak. Use at least 6 characters.');
      default:
        return _mapAuthError(e);
    }
  }

  Future<AppUser> _loadProfile(User firebaseUser) async {
    try {
      final doc = await _db.collection('users').doc(firebaseUser.uid).get();
      final data = doc.data();
      final user = data == null
          ? null
          : AppUser.fromMap(firebaseUser.uid, data,
          fallbackEmail: firebaseUser.email);
      if (user == null) {
        throw const AuthException(
          AuthErrorType.noRole,
          'This account has no role assigned. Please contact your tutor.',
        );
      }
      return user;
    } on FirebaseException catch (e) {
      if (e.code == 'unavailable') throw _offline;
      throw const AuthException(
        AuthErrorType.other,
        'Something went wrong. Please try again.',
      );
    }
  }

  static const _offline = AuthException(
    AuthErrorType.offline,
    'No internet connection. Check your connection and try again.',
  );

  AuthException _mapAuthError(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-credential':
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-email':
        return const AuthException(
          AuthErrorType.invalidCredentials,
          'Invalid email or password.',
        );
      case 'network-request-failed':
        return _offline;
      case 'too-many-requests':
        return const AuthException(
          AuthErrorType.other,
          'Too many attempts. Please try again later.',
        );
      case 'user-disabled':
        return const AuthException(
          AuthErrorType.other,
          'This account has been disabled. Please contact your tutor.',
        );
      default:
        return const AuthException(
          AuthErrorType.other,
          'Something went wrong. Please try again.',
        );
    }
  }
}