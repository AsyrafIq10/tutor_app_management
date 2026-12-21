import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:tutor_app_management/core/router/app_router.dart';
import 'package:tutor_app_management/core/utils/validators.dart';
import 'package:tutor_app_management/data/invite_repository.dart';
import 'package:tutor_app_management/features/auth/auth_provider.dart';
import 'package:tutor_app_management/features/auth/join_screen.dart';
import 'package:tutor_app_management/features/tutor/students/app_access_card.dart';
import 'package:tutor_app_management/models/app_user.dart';
import 'package:tutor_app_management/models/enums.dart';
import 'package:tutor_app_management/models/invite.dart';
import 'package:tutor_app_management/models/student.dart';
import 'package:tutor_app_management/services/auth_service.dart';

class _MockAuth extends Mock implements FirebaseAuth {}

class _MockUser extends Mock implements User {}

class _MockCredential extends Mock implements UserCredential {}

class _MockAuthService extends Mock implements AuthService {}

final _now = DateTime(2026, 12, 21, 15);

Student _student({String id = 's3', bool active = true}) => Student(
      id: id,
      name: 'Aisyah Rahman',
      phone: '017-889 1023',
      ageGroup: AgeGroup.child,
      level: 'Beginner',
      classType: ClassType.group,
      monthlyFee: 150,
      dueDay: 10,
      createdAt: DateTime(2026, 9, 1),
      isActive: active,
    );

void main() {
  group('Invite codes (FR-02)', () {
    test('new codes look like TQ-XXXX-XXXX with easy-to-read letters', () {
      final codes = {for (var i = 0; i < 200; i++) Invite.generateCode()};
      expect(codes.length, 200); // random, no repeats in practice
      for (final c in codes) {
        expect(c, matches(RegExp(r'^TQ-[2-9A-HJKMNP-Z]{4}-[2-9A-HJKMNP-Z]{4}$')));
      }
      expect(Invite.generateCode(Random(1)), Invite.generateCode(Random(1)));
    });

    test('normalize accepts what people type, refuses look-alikes', () {
      expect(Invite.normalize('TQ-7KQ2-M9XA'), 'TQ-7KQ2-M9XA');
      expect(Invite.normalize(' tq 7kq2 m9xa '), 'TQ-7KQ2-M9XA');
      expect(Invite.normalize('7KQ2M9XA'), 'TQ-7KQ2-M9XA');
      expect(Invite.normalize('7kq2-m9xa'), 'TQ-7KQ2-M9XA');
      expect(Invite.normalize('TQ-7KQ2-M9X'), isNull); // too short
      expect(Invite.normalize('TQ-0KQ2-M9XA'), isNull); // 0 is not used
      expect(Invite.normalize('TQ-IKQ2-M9XA'), isNull); // I is not used
      expect(Invite.normalize(''), isNull);
    });

    test('usable only when unused and before the expiry time', () {
      final i = Invite(
        code: 'TQ-AAAA-AAAA',
        studentId: 's3',
        studentName: 'Aisyah',
        createdAt: _now,
        expiresAt: _now.add(Invite.validFor),
      );
      expect(i.isUsable(_now), isTrue);
      expect(i.isUsable(_now.add(const Duration(days: 7))), isFalse);
      expect(
          Invite(
            code: i.code,
            studentId: 's3',
            studentName: 'Aisyah',
            createdAt: _now,
            expiresAt: i.expiresAt,
            used: true,
          ).isUsable(_now),
          isFalse);
    });

    test('validators for the sign-up form', () {
      expect(Validators.inviteCode(''), 'Enter your invite code');
      expect(Validators.inviteCode('hello'), contains('Check the code'));
      expect(Validators.inviteCode('tq-7kq2-m9xa'), isNull);
      expect(Validators.newPassword(''), 'Choose a password');
      expect(Validators.newPassword('12345'), 'Use at least 6 characters');
      expect(Validators.newPassword('123456'), isNull);
    });

    test('WhatsApp message has the first name, code, steps and expiry', () {
      final msg = inviteMessage(Invite(
        code: 'TQ-7KQ2-M9XA',
        studentId: 's3',
        studentName: 'Aisyah Rahman',
        createdAt: _now,
        expiresAt: DateTime(2026, 12, 28, 15),
      ));
      expect(msg, startsWith('Hi Aisyah!'));
      expect(msg, contains('TQ-7KQ2-M9XA'));
      expect(msg, contains('New student? Use invite code'));
      expect(msg, contains('expires on 28 Dec 2026'));
    });

    test('router lets signed-out users open /join, and moves signed-in '
        'users away from it', () {
      expect(redirectFor(AuthStatus.unauthenticated, null, '/join'), isNull);
      const student = AppUser(
          uid: 'u', name: 'A', email: 'a@b.c', role: UserRole.student);
      expect(redirectFor(AuthStatus.authenticated, student, '/join'),
          '/student');
    });
  });

  group('Invite repositories', () {
    test('mock: a new code replaces the old one and lasts 7 days', () async {
      var now = _now;
      final repo =
          MockInviteRepository(delay: Duration.zero, clock: () => now);
      final first = await repo.create(_student());
      final second = await repo.create(_student());
      expect((await repo.activeFor('s3'))!.code, second.code);
      expect(first.code, isNot(second.code));
      now = _now.add(const Duration(days: 7));
      expect(await repo.activeFor('s3'), isNull);
      now = _now;
      await repo.cancel(second.code);
      expect(await repo.activeFor('s3'), isNull);
    });

    test('Firestore: create, replace, cancel, and check for a login',
        () async {
      final db = FakeFirebaseFirestore();
      final repo = FirestoreInviteRepository(db, clock: () => _now);
      final first = await repo.create(_student());
      final doc = await db.collection('invites').doc(first.code).get();
      expect(doc.data()!['studentId'], 's3');
      expect(doc.data()!['used'], false);
      expect((doc.data()!['expiresAt'] as Timestamp).toDate(),
          _now.add(Invite.validFor));

      final second = await repo.create(_student());
      expect((await db.collection('invites').doc(first.code).get()).exists,
          isFalse);
      expect((await repo.activeFor('s3'))!.code, second.code);

      await repo.cancel(second.code);
      expect(await repo.activeFor('s3'), isNull);

      expect(await repo.hasLogin('s3'), isFalse);
      await db
          .collection('users')
          .doc('u1')
          .set({'role': 'Student', 'studentId': 's3'});
      expect(await repo.hasLogin('s3'), isTrue);
    });
  });

  group('AuthService.redeemInvite', () {
    late _MockAuth auth;
    late _MockUser user;
    late FakeFirebaseFirestore db;
    late AuthService service;

    Future<void> putInvite(String code, {bool used = false, int days = 7}) =>
        db.collection('invites').doc(code).set({
          'studentId': 's3',
          'studentName': 'Aisyah Rahman',
          'createdAt': Timestamp.fromDate(DateTime.now()),
          'expiresAt':
              Timestamp.fromDate(DateTime.now().add(Duration(days: days))),
          'used': used,
          'usedBy': null,
        });

    setUp(() {
      auth = _MockAuth();
      user = _MockUser();
      db = FakeFirebaseFirestore();
      service = AuthService(auth: auth, firestore: db);
      final cred = _MockCredential();
      when(() => cred.user).thenReturn(user);
      when(() => user.uid).thenReturn('new-uid');
      when(() => user.delete()).thenAnswer((_) async {});
      when(() => auth.signOut()).thenAnswer((_) async {});
      when(() => auth.createUserWithEmailAndPassword(
            email: any(named: 'email'),
            password: any(named: 'password'),
          )).thenAnswer((_) async => cred);
    });

    test('valid code: makes the Student profile and uses up the code',
        () async {
      await putInvite('TQ-7KQ2-M9XA');
      final result = await service.redeemInvite(
          code: 'tq 7kq2 m9xa', email: ' aisyah@mail.com ', password: 'secret1');

      expect(result.role, UserRole.student);
      expect(result.studentId, 's3');
      expect(result.name, 'Aisyah Rahman');
      final profile = (await db.collection('users').doc('new-uid').get()).data()!;
      expect(profile, {
        'role': 'Student',
        'name': 'Aisyah Rahman',
        'email': 'aisyah@mail.com',
        'studentId': 's3',
        'inviteCode': 'TQ-7KQ2-M9XA',
      });
      final invite =
          (await db.collection('invites').doc('TQ-7KQ2-M9XA').get()).data()!;
      expect(invite['used'], true);
      expect(invite['usedBy'], 'new-uid');
      verify(() => auth.createUserWithEmailAndPassword(
          email: 'aisyah@mail.com', password: 'secret1')).called(1);
      verifyNever(() => user.delete());
    });

    test('badly typed code: refused before any account is made', () async {
      await expectLater(
        service.redeemInvite(code: 'hello', email: 'a@b.co', password: 'x'),
        throwsA(isA<AuthException>()
            .having((e) => e.type, 'type', AuthErrorType.invalidInvite)),
      );
      verifyNever(() => auth.createUserWithEmailAndPassword(
          email: any(named: 'email'), password: any(named: 'password')));
    });

    for (final (name, setup) in [
      ('unknown', () async {}),
      ('used', () => putInvite('TQ-7KQ2-M9XA', used: true)),
      ('expired', () => putInvite('TQ-7KQ2-M9XA', days: -1)),
    ]) {
      test('$name code: the new account is deleted again', () async {
        await setup();
        await expectLater(
          service.redeemInvite(
              code: 'TQ-7KQ2-M9XA', email: 'a@b.co', password: 'secret1'),
          throwsA(isA<AuthException>()
              .having((e) => e.type, 'type', AuthErrorType.invalidInvite)
              .having((e) => e.message, 'message',
                  contains('Ask your tutor for a new one'))),
        );
        verify(() => user.delete()).called(1);
        verify(() => auth.signOut()).called(1);
        expect((await db.collection('users').doc('new-uid').get()).exists,
            isFalse);
      });
    }

    test('email already used: clear message, nothing to undo', () async {
      when(() => auth.createUserWithEmailAndPassword(
            email: any(named: 'email'),
            password: any(named: 'password'),
          )).thenThrow(FirebaseAuthException(code: 'email-already-in-use'));
      await expectLater(
        service.redeemInvite(
            code: 'TQ-7KQ2-M9XA', email: 'a@b.co', password: 'secret1'),
        throwsA(isA<AuthException>().having(
            (e) => e.message, 'message', contains('already has an account'))),
      );
      verifyNever(() => user.delete());
    });
  });

  group('App access card (tutor)', () {
    Future<MockInviteRepository> pump(WidgetTester tester,
        {Set<String> linked = const {}, bool active = true}) async {
      final repo = MockInviteRepository(
          delay: Duration.zero, clock: () => _now, linkedStudentIds: linked);
      await tester.pumpWidget(Provider<InviteRepository>.value(
        value: repo,
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
                child: AppAccessCard(student: _student(active: active))),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return repo;
    }

    testWidgets('no login: Invite to app shows a code to copy',
        (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });

      final repo = await pump(tester);
      expect(find.textContaining('No app login yet'), findsOneWidget);
      await tester.tap(find.text('Invite to app'));
      await tester.pumpAndSettle();

      final code = (await tester.runAsync(() => repo.activeFor('s3')))!.code;
      expect(find.text(code), findsOneWidget);
      expect(find.text('Works once. Valid until Mon, 28 Dec.'), findsOneWidget);

      await tester.tap(find.text('Copy message'));
      await tester.pumpAndSettle();
      expect(copied, contains(code));
      expect(find.text('Message copied. Paste it in WhatsApp.'), findsOneWidget);

      // New code asks first, then replaces the old one.
      await tester.tap(find.text('New code'));
      await tester.pumpAndSettle();
      expect(find.text('Make a new code?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'New code'));
      await tester.pumpAndSettle();
      final newCode =
          (await tester.runAsync(() => repo.activeFor('s3')))!.code;
      expect(newCode, isNot(code));
      expect(find.text(newCode), findsOneWidget);

      await tester.tap(find.text('Cancel code'));
      await tester.pumpAndSettle();
      expect(find.text('Invite to app'), findsOneWidget);
    });

    testWidgets('has a login: no invite button', (tester) async {
      await pump(tester, linked: {'s3'});
      expect(find.text('Has an app login.'), findsOneWidget);
      expect(find.text('Invite to app'), findsNothing);
    });

    testWidgets('inactive student cannot be invited (BR-10)', (tester) async {
      await pump(tester, active: false);
      expect(find.text('Make the student active to invite them.'),
          findsOneWidget);
      expect(find.text('Invite to app'), findsNothing);
    });
  });

  group('Join screen (student)', () {
    late _MockAuthService service;
    late AuthProvider auth;

    setUp(() {
      service = _MockAuthService();
      auth = AuthProvider(service);
    });

    Future<void> pump(WidgetTester tester) async {
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: auth,
        child: const MaterialApp(home: JoinScreen()),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> fill(WidgetTester tester,
        {String code = 'tq-7kq2-m9xa',
        String confirm = 'secret1'}) async {
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), code);
      await tester.enterText(fields.at(1), 'aisyah@mail.com');
      await tester.enterText(fields.at(2), 'secret1');
      await tester.enterText(fields.at(3), confirm);
      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();
    }

    testWidgets('checks the form before calling Firebase', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();
      expect(find.text('Enter your invite code'), findsOneWidget);
      expect(find.text('Enter your email'), findsOneWidget);
      expect(find.text('Choose a password'), findsOneWidget);

      await fill(tester, confirm: 'other');
      expect(find.text('Passwords do not match'), findsOneWidget);
      verifyNever(() => service.redeemInvite(
          code: any(named: 'code'),
          email: any(named: 'email'),
          password: any(named: 'password')));
    });

    testWidgets('a refused code shows the message from the service',
        (tester) async {
      when(() => service.redeemInvite(
            code: any(named: 'code'),
            email: any(named: 'email'),
            password: any(named: 'password'),
          )).thenThrow(const AuthException(AuthErrorType.invalidInvite,
          'This invite code is not valid or has expired.'));
      await pump(tester);
      await fill(tester);
      expect(find.text('This invite code is not valid or has expired.'),
          findsOneWidget);
      expect(auth.status, isNot(AuthStatus.authenticated));
    });

    testWidgets('success signs the student in', (tester) async {
      when(() => service.redeemInvite(
            code: any(named: 'code'),
            email: any(named: 'email'),
            password: any(named: 'password'),
          )).thenAnswer((_) async => const AppUser(
          uid: 'new-uid',
          name: 'Aisyah Rahman',
          email: 'aisyah@mail.com',
          role: UserRole.student,
          studentId: 's3'));
      await pump(tester);
      await fill(tester);
      expect(auth.status, AuthStatus.authenticated);
      expect(auth.user!.studentId, 's3');
      verify(() => service.redeemInvite(
          code: 'tq-7kq2-m9xa',
          email: 'aisyah@mail.com',
          password: 'secret1')).called(1);
    });
  });
}
