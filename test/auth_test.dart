import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:tutor_app_management/core/router/app_router.dart';
import 'package:tutor_app_management/core/utils/validators.dart';
import 'package:tutor_app_management/features/auth/auth_provider.dart';
import 'package:tutor_app_management/features/auth/login_screen.dart';
import 'package:tutor_app_management/models/app_user.dart';
import 'package:tutor_app_management/services/auth_service.dart';

class MockFirebaseAuth extends Mock implements FirebaseAuth {}

class MockFirestore extends Mock implements FirebaseFirestore {}

class MockAuthService extends Mock implements AuthService {}

void main() {
  group('AuthService error mapping', () {
    late MockFirebaseAuth firebaseAuth;
    late AuthService service;

    setUp(() {
      firebaseAuth = MockFirebaseAuth();
      service = AuthService(auth: firebaseAuth, firestore: MockFirestore());
    });

    void signInThrows(String code) {
      when(() => firebaseAuth.signInWithEmailAndPassword(
            email: any(named: 'email'),
            password: any(named: 'password'),
          )).thenThrow(FirebaseAuthException(code: code));
    }

    test('TC-02 wrong password shows "Invalid email or password."', () async {
      signInThrows('invalid-credential');
      await expectLater(
        service.signIn('cath@example.com', 'wrong-pass'),
        throwsA(isA<AuthException>()
            .having((e) => e.type, 'type', AuthErrorType.invalidCredentials)
            .having((e) => e.message, 'message', 'Invalid email or password.')),
      );
    });

    test('TC-33 no network gives the offline error', () async {
      signInThrows('network-request-failed');
      await expectLater(
        service.signIn('cath@example.com', 'Tones-2026'),
        throwsA(isA<AuthException>()
            .having((e) => e.type, 'type', AuthErrorType.offline)),
      );
    });

    test('TC-NF-07 a sign in that hangs stops with the offline error',
        () async {
      // Firebase never answers (e.g. the network silently hangs).
      when(() => firebaseAuth.signInWithEmailAndPassword(
            email: any(named: 'email'),
            password: any(named: 'password'),
          )).thenAnswer((_) => Completer<UserCredential>().future);
      final quick = AuthService(
        auth: firebaseAuth,
        firestore: MockFirestore(),
        timeout: const Duration(milliseconds: 50),
      );
      await expectLater(
        quick.signIn('cath@example.com', 'Tones-2026'),
        throwsA(isA<AuthException>()
            .having((e) => e.type, 'type', AuthErrorType.offline)
            .having((e) => e.message, 'message',
                'No internet connection. Check your connection and try again.')),
      );
    });

    test('the default time limit is 20 seconds', () {
      expect(service.timeout, const Duration(seconds: 20));
    });

    test('email is trimmed before sign in', () async {
      signInThrows('invalid-credential');
      await expectLater(
        service.signIn('  cath@example.com ', 'x'),
        throwsA(isA<AuthException>()),
      );
      verify(() => firebaseAuth.signInWithEmailAndPassword(
            email: 'cath@example.com',
            password: 'x',
          )).called(1);
    });
  });

  group('Login form validation', () {
    test('TC-30 empty email', () {
      expect(Validators.email(''), 'Enter your email');
    });
    test('TC-31 badly formatted email', () {
      expect(Validators.email('abc@'), 'Enter a valid email address');
    });
    test('TC-32 empty password', () {
      expect(Validators.password(''), 'Enter your password');
    });
  });

  group('TC-03 role-based routing', () {
    const student = AppUser(
        uid: 's', name: 'Aisyah', email: 'a@x.com', role: UserRole.student);
    const tutor =
        AppUser(uid: 't', name: 'Cath', email: 'c@x.com', role: UserRole.tutor);

    test('a student opening a tutor screen is sent to the student home', () {
      for (final path in [
        TutorRoutes.home,
        TutorRoutes.students,
        TutorRoutes.payments,
        TutorRoutes.addStudent,
        TutorRoutes.student('s1'),
      ]) {
        expect(redirectFor(AuthStatus.authenticated, student, path), '/student',
            reason: path);
      }
    });

    test('a tutor opening the student area is sent to the tutor home', () {
      expect(redirectFor(AuthStatus.authenticated, tutor, '/student'),
          TutorRoutes.home);
      expect(redirectFor(AuthStatus.authenticated, tutor, TutorRoutes.students),
          isNull);
    });

    test('signed-out users always go to login', () {
      expect(redirectFor(AuthStatus.unauthenticated, null, TutorRoutes.home),
          '/login');
      expect(redirectFor(AuthStatus.unauthenticated, null, '/login'), isNull);
    });
  });

  testWidgets('TC-33 login with no network shows the offline banner, no crash',
      (tester) async {
    final service = MockAuthService();
    when(() => service.signIn(any(), any())).thenThrow(const AuthException(
      AuthErrorType.offline,
      'No internet connection. Check your connection and try again.',
    ));

    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => AuthProvider(service),
      child: const MaterialApp(home: LoginScreen()),
    ));

    await tester.enterText(find.byType(TextFormField).at(0), 'cath@example.com');
    await tester.enterText(find.byType(TextFormField).at(1), 'Tones-2026');
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(find.textContaining('No internet connection'), findsOneWidget);
    expect(find.byIcon(Icons.wifi_off_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
