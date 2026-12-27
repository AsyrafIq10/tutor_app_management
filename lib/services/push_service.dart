import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

/// Push notifications on this phone (FR-17, FR-18).
abstract class PushService {
  /// After login: ask for permission and save this phone for [uid].
  Future<void> start(String uid);

  /// Before sign out: this phone no longer gets the user's messages.
  Future<void> stop();

  /// A message arrived while the app is open. Android shows no banner
  /// then, so the app does. Gives the message title.
  Stream<String> get received;

  /// The user tapped a notification while the app was in the background.
  Stream<void> get opened;

  /// True when a tap on a notification started the app.
  Future<bool> openedFromLaunch();
}

/// Firebase Cloud Messaging. Each phone is devices/{installationId}, with
/// the uid of the user who is logged in on it.
///
/// Problems here never stop the user from logging in or out: without push,
/// the notification list in the app still works.
class FcmPushService implements PushService {
  FcmPushService(
    this._db, {
    FirebaseMessaging? messaging,
    this.wait = const Duration(seconds: 3),
  }) : _messaging = messaging ?? FirebaseMessaging.instance;

  static const collection = 'devices';

  final FirebaseFirestore _db;
  final FirebaseMessaging _messaging;

  /// The longest that sign out waits for a slow or missing connection.
  final Duration wait;

  String? _uid;
  String? _deviceId;
  StreamSubscription<String>? _registered;

  @override
  Future<void> start(String uid) async {
    _uid = uid;
    try {
      // Listen first: register() gives the id through this stream, and
      // Firebase uses it again if the id ever changes.
      _registered ??= _messaging.onRegistered.listen(_save);
      await _messaging.requestPermission();
      await _messaging.register();
    } catch (e) {
      debugPrint('Push notifications are not available: $e');
    }
  }

  Future<void> _save(String deviceId) async {
    _deviceId = deviceId;
    final uid = _uid;
    if (uid == null) return; // signed out in the meantime
    try {
      await _db.collection(collection).doc(deviceId).set({
        'uid': uid,
        'platform': 'android',
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Could not save this phone for notifications: $e');
    }
  }

  @override
  Future<void> stop() async {
    _uid = null;
    final id = _deviceId;
    if (id == null) return;
    try {
      await _db.collection(collection).doc(id).delete().timeout(wait);
    } catch (e) {
      // Offline: the next user who logs in on this phone takes it over.
      debugPrint('Could not remove this phone: $e');
    }
  }

  @override
  Stream<String> get received =>
      FirebaseMessaging.onMessage.map((m) => m.notification?.title ?? '');

  @override
  Stream<void> get opened => FirebaseMessaging.onMessageOpenedApp;

  @override
  Future<bool> openedFromLaunch() async =>
      await _messaging.getInitialMessage() != null;
}
