// Notifications in the app (FR-17, FR-18, UI-12). Who gets a message, and
// when, is tested in functions/src/test/notifications.test.ts.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tutor_app_management/data/firestore/firestore_repositories.dart';
import 'package:tutor_app_management/data/notification_repository.dart';
import 'package:tutor_app_management/features/auth/auth_provider.dart';
import 'package:tutor_app_management/features/notifications/notifications_provider.dart';
import 'package:tutor_app_management/features/notifications/notifications_screen.dart';
import 'package:tutor_app_management/features/student/student_schedule_screen.dart';
import 'package:tutor_app_management/features/tutor/home/tutor_home_screen.dart';
import 'package:tutor_app_management/features/tutor/students/student_profile_screen.dart';
import 'package:tutor_app_management/models/app_notification.dart';
import 'package:tutor_app_management/services/auth_service.dart';
import 'package:tutor_app_management/services/push_service.dart';

import 'helpers/fake_push.dart';
import 'helpers/test_app.dart';

class _MockAuthService extends Mock implements AuthService {}

class _MockMessaging extends Mock implements FirebaseMessaging {}

class _MockSettings extends Mock implements NotificationSettings {}

class _BrokenRepository implements NotificationRepository {
  bool broken = true;

  @override
  Future<List<AppNotification>> fetchFor(String uid) async =>
      broken ? throw Exception('offline') : [_overdue];

  @override
  Future<void> markRead(Iterable<String> ids) async =>
      throw Exception('offline');
}

final _overdue = AppNotification(
  id: 'o1',
  uid: 't1',
  type: NotificationType.overduePayment,
  title: 'Overdue payment',
  body: 'Aisyah Rahman still owes RM 150 for November 2026',
  createdAt: DateTime(2026, 12, 1, 9),
  refId: 's3',
);

final _older = AppNotification(
  id: 'o0',
  uid: 't1',
  type: NotificationType.overduePayment,
  title: 'Older alert',
  body: 'Kevin Wong still owes RM 180 for October 2026',
  createdAt: DateTime(2026, 11, 16, 9),
  refId: 's2',
);

final _reminder = AppNotification(
  id: 'c1',
  uid: 'u3',
  type: NotificationType.classReminder,
  title: 'Class at 9:00 AM',
  body: 'HSK 1. Location: Room 2',
  createdAt: DateTime(2026, 12, 8, 8),
  refId: 'c1',
);

void main() {
  Finder bell(String tooltip) => find.byTooltip(tooltip);

  group('Bell and list (UI-12)', () {
    testWidgets('tutor: red dot, own messages newest first, tap opens student',
        (tester) async {
      usePhoneScreen(tester);
      final app = TestApp(
          signedInAs: testTutor, notifications: [_older, _overdue, _reminder]);
      await app.pump(tester);

      await tester.tap(bell('Notifications, 2 unread'));
      await tester.pumpAndSettle();
      expect(find.text('Class at 9:00 AM'), findsNothing); // the student's
      expect(tester.getTopLeft(find.text('Overdue payment')).dy,
          lessThan(tester.getTopLeft(find.text('Older alert')).dy));
      expect(find.text('Tue, 1 Dec, 9:00 AM'), findsOneWidget);

      await tester.tap(find.text('Overdue payment'));
      await tester.pumpAndSettle();
      expect(find.byType(StudentProfileScreen), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(bell('Notifications, 1 unread'), findsOneWidget);
    });

    testWidgets('mark all as read removes the red dot and is saved',
        (tester) async {
      usePhoneScreen(tester);
      final app =
          TestApp(signedInAs: testTutor, notifications: [_older, _overdue]);
      await app.pump(tester);
      await tester.tap(bell('Notifications, 2 unread'));
      await tester.pumpAndSettle();
      await tester.tap(bell('Mark all as read'));
      await tester.pumpAndSettle();
      expect(bell('Mark all as read'), findsNothing);
      expect((await tester.runAsync(() => app.notifications.fetchFor('t1')))!
          .every((n) => n.read), isTrue);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(bell('Notifications'), findsOneWidget);
    });

    testWidgets('student: a reminder opens the schedule', (tester) async {
      usePhoneScreen(tester);
      await TestApp(signedInAs: testStudent, notifications: [_reminder])
          .pump(tester);
      await tester.tap(bell('Notifications, 1 unread'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Class at 9:00 AM'));
      await tester.pumpAndSettle();
      expect(find.byType(StudentScheduleScreen), findsOneWidget);
    });

    testWidgets('empty list says what will appear for each role',
        (tester) async {
      usePhoneScreen(tester);
      await TestApp(signedInAs: testStudent).pump(tester);
      await tester.tap(bell('Notifications'));
      await tester.pumpAndSettle();
      expect(find.text('No notifications yet'), findsOneWidget);
      expect(find.textContaining('1 hour before each class'), findsOneWidget);
    });
  });

  group('Push', () {
    testWidgets('a message while the app is open shows a banner and the dot',
        (tester) async {
      usePhoneScreen(tester);
      final app = TestApp(signedInAs: testTutor);
      await app.pump(tester);
      expect(bell('Notifications'), findsOneWidget);

      app.notifications.add(_overdue);
      app.push.receivedController.add('Overdue payment');
      await tester.pumpAndSettle();
      expect(bell('Notifications, 1 unread'), findsOneWidget);
      // The banner's button, not "View" on the overdue payments card.
      await tester.tap(find.descendant(
          of: find.byType(SnackBar), matching: find.text('View')));
      await tester.pumpAndSettle();
      expect(find.byType(NotificationsScreen), findsOneWidget);
    });

    testWidgets('a tap opens the list once', (tester) async {
      usePhoneScreen(tester);
      final app = TestApp(signedInAs: testTutor, notifications: [_overdue]);
      await app.pump(tester);
      app.push.openedController.add(null);
      await tester.pumpAndSettle();
      app.push.openedController.add(null);
      await tester.pumpAndSettle();
      expect(find.byType(NotificationsScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(TutorHomeScreen), findsOneWidget);
    });

    testWidgets('a tap that starts the app opens the list, Back goes to Home',
        (tester) async {
      usePhoneScreen(tester);
      await TestApp(
        signedInAs: testTutor,
        notifications: [_overdue],
        push: FakePush(launchedByTap: true),
      ).pump(tester);
      expect(find.byType(NotificationsScreen), findsOneWidget);
      expect(find.text('Overdue payment'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(TutorHomeScreen), findsOneWidget);
    });

    testWidgets('a tap when nobody is logged in stays on the login screen',
        (tester) async {
      usePhoneScreen(tester);
      await TestApp(push: FakePush(launchedByTap: true)).pump(tester);
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.byType(NotificationsScreen), findsNothing);
    });
  });

  group('Login and logout', () {
    test('the phone is added after login and removed before sign out',
        () async {
      final log = <String>[];
      final service = _MockAuthService();
      when(service.restoreSession).thenAnswer((_) async => null);
      when(() => service.signIn(any(), any()))
          .thenAnswer((_) async => testTutor);
      when(service.signOut).thenAnswer((_) async => log.add('signOut'));
      final auth = AuthProvider(service, push: FakePush(log: log));
      await auth.init();
      expect(log, isEmpty);
      await auth.signIn('a', 'b');
      await auth.signOut();
      expect(log, ['start t1', 'stop', 'signOut']);
    });

    test('another user on the same phone never sees the first user\'s list',
        () async {
      final service = _MockAuthService();
      var user = testTutor;
      when(() => service.signIn(any(), any())).thenAnswer((_) async => user);
      when(service.signOut).thenAnswer((_) async {});
      final auth = AuthProvider(service);
      final p = NotificationsProvider(
          MockNotificationRepository(
              delay: Duration.zero, seed: [_overdue, _reminder]),
          auth);
      await auth.signIn('a', 'b');
      await pumpEventQueue();
      expect(p.items.single.id, 'o1');

      await auth.signOut();
      expect(p.items, isEmpty);
      user = testStudent;
      await auth.signIn('a', 'b');
      expect(p.items, isEmpty);
      await pumpEventQueue();
      expect(p.items.single.id, 'c1');
      p.dispose();
    });

    test('offline: clear error, then Try again works; failed read is undone',
        () async {
      final service = _MockAuthService();
      when(() => service.signIn(any(), any()))
          .thenAnswer((_) async => testTutor);
      final auth = AuthProvider(service);
      final repo = _BrokenRepository();
      final p = NotificationsProvider(repo, auth);
      await auth.signIn('a', 'b');
      await pumpEventQueue();
      expect(p.loaded, isFalse);
      expect(p.error, isNotNull);
      repo.broken = false;
      await p.load();
      expect(p.error, isNull);
      expect(p.unread, 1);
      await p.markRead(p.items.single);
      expect(p.unread, 1);
    });
  });

  group('Firestore', () {
    test('reads own notifications, skips unknown types, marks as read',
        () async {
      final db = FakeFirebaseFirestore();
      Future<void> put(String id, String uid, String type, int day) =>
          db.collection('notifications').doc(id).set({
            'uid': uid,
            'type': type,
            'title': 'T$id',
            'body': 'B',
            'refId': 's3',
            'read': false,
            'pushed': true,
            'createdAt': Timestamp.fromDate(DateTime(2026, 12, day)),
          });
      await put('a', 't1', 'overduePayment', 1);
      await put('b', 't1', 'overduePayment', 5);
      await put('c', 'u3', 'classReminder', 6);
      await put('d', 't1', 'somethingNew', 7);

      final repo = FirestoreNotificationRepository(db);
      expect((await repo.fetchFor('t1')).map((n) => n.id), ['b', 'a']);
      final n = (await repo.fetchFor('u3')).single;
      expect(n.type, NotificationType.classReminder);
      expect(n.refId, 's3');

      await repo.markRead(['a']);
      expect((await repo.fetchFor('t1')).map((n) => n.read), [false, true]);
      // Nothing else on the document changed.
      expect((await db.collection('notifications').doc('a').get())['pushed'],
          isTrue);
    });
  });

  group('FcmPushService', () {
    late FakeFirebaseFirestore db;
    late _MockMessaging messaging;
    late StreamController<String> registered;
    late FcmPushService push;

    setUp(() {
      db = FakeFirebaseFirestore();
      messaging = _MockMessaging();
      registered = StreamController<String>.broadcast();
      when(() => messaging.onRegistered).thenAnswer((_) => registered.stream);
      when(messaging.requestPermission)
          .thenAnswer((_) async => _MockSettings());
      // Like Firebase: every register() gives the same id for this phone.
      when(messaging.register)
          .thenAnswer((_) async => registered.add('phone1'));
      push = FcmPushService(db, messaging: messaging);
    });

    Future<Map<String, dynamic>?> phone() async {
      await pumpEventQueue();
      return (await db.collection('devices').doc('phone1').get()).data();
    }

    test('saves the phone at login, removes it at logout, next user takes over',
        () async {
      await push.start('t1');
      expect((await phone())!['uid'], 't1');
      await push.stop();
      expect(await phone(), isNull);
      await push.start('u3');
      expect((await phone())!['uid'], 'u3');
    });

    test('an id that arrives after sign out is not saved', () async {
      when(messaging.register).thenAnswer((_) async {});
      await push.start('t1');
      await push.stop();
      registered.add('phone1');
      expect(await phone(), isNull);
    });

    test('no Google Play services: login still works', () async {
      when(messaging.register).thenThrow(Exception('not available'));
      await push.start('t1');
      await push.stop();
      expect(await phone(), isNull);
    });
  });
}
