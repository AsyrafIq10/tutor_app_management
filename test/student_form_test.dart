import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:tutor_app_management/core/utils/validators.dart';
import 'package:tutor_app_management/data/student_repository.dart';
import 'package:tutor_app_management/features/tutor/students/students_provider.dart';
import 'package:tutor_app_management/features/tutor/students/students_screen.dart';

void main() {
  group('Add student form validation', () {
    // The STD expects "Enter the student's name". The app currently says
    // "Enter the full name". Make the two match before M3.
    test('TC-34 empty name is rejected', () {
      expect(Validators.fullName(''), isNotNull);
      expect(Validators.fullName('   '), isNotNull);
    });

    test('TC-35 phone number with 8 digits is too short', () {
      expect(Validators.phone('0123 4567'), 'Enter a valid phone number');
    });

    test('TC-36 phone number with 9 digits is accepted', () {
      expect(Validators.phone('012-345 678'), isNull);
    });

    test('phone number with 13 digits is too long', () {
      expect(Validators.phone('0123456789012'), isNotNull);
    });
  });

  testWidgets('TC-39 search with no match shows "No students found" and Add',
      (tester) async {
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => StudentsProvider(MockStudentRepository(delay: Duration.zero)),
      child: const MaterialApp(home: StudentsScreen()),
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();

    expect(find.text('No students found'), findsOneWidget);
    // One in the empty state, one on the floating button.
    expect(find.text('Add student'), findsNWidgets(2));
  });
}
