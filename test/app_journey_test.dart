import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tutor_app_management/core/router/app_router.dart';

import 'helpers/test_app.dart';

/// Whole-app journeys on in-memory data: real screens and router, fake login.
void main() {
  Future<void> logIn(WidgetTester tester, String email, String password) async {
    await tester.enterText(find.byType(TextFormField).at(0), email);
    await tester.enterText(find.byType(TextFormField).at(1), password);
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
  }

  testWidgets('tutor logs in, adds a student and opens the new profile',
      (tester) async {
    usePhoneScreen(tester);
    await TestApp().pump(tester);
    expect(find.text('Welcome back'), findsOneWidget);

    // A wrong password stays on the login screen.
    await logIn(tester, testTutor.email, 'wrong');
    expect(find.text('Invalid email or password.'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    await logIn(tester, testTutor.email, testPassword);
    expect(find.text('Welcome back'), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);

    await openTab(tester, 'Students');
    await tester.tap(find.text('Add student'));
    await tester.pumpAndSettle();
    await addStudent(tester,
        name: 'Aaron Chia', phone: '012-777 8899', fee: '180');
    expect(find.text('Aaron Chia added'), findsOneWidget);

    await tester.tap(find.text('View'));
    await tester.pumpAndSettle();
    expect(find.text('Aaron Chia'), findsWidgets);
    expect(find.text('012-777 8899'), findsOneWidget);
    expect(find.text('HSK 1'), findsOneWidget);
  });

  testWidgets('student logs in and cannot reach the tutor screens',
      (tester) async {
    usePhoneScreen(tester);
    final app = TestApp();
    await app.pump(tester);
    await logIn(tester, testStudent.email, testPassword);
    expect(find.text('Hi, Aisyah'), findsOneWidget);

    app.router.go(TutorRoutes.addStudent);
    await tester.pumpAndSettle();
    expect(find.text('Hi, Aisyah'), findsOneWidget);
    expect(find.text('Save student'), findsNothing);
  });
}
