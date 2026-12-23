import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tutor_app_management/data/material_repository.dart';
import 'package:tutor_app_management/models/class_session.dart';
import 'package:tutor_app_management/models/enums.dart';
import 'package:tutor_app_management/models/payment.dart';

import 'helpers/test_app.dart';

/// A 1x1 picture.
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADU'
    'lEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

ClassSession _class(String title, int day, int hour, String place) =>
    ClassSession(
      id: title,
      title: title,
      start: DateTime(2026, 12, day, hour),
      end: DateTime(2026, 12, day, hour + 1),
      type: ClassType.group,
      location: place,
      studentIds: const ['s3'],
    );

void main() {
  testWidgets('TC-06 add a new student: listed, and "<name> added" is shown',
      (tester) async {
    usePhoneScreen(tester);
    final app = TestApp(signedInAs: testTutor);
    await app.pump(tester);
    await openTab(tester, 'Students');
    await tester.tap(find.text('Add student'));
    await tester.pumpAndSettle();

    // "Aaron" sorts first, so it is on screen without scrolling.
    await addStudent(tester,
        name: 'Aaron Chia', phone: '012-777 8899', fee: '180');

    expect(find.text('Aaron Chia added'), findsOneWidget);
    expect(find.text('Student already exists'), findsNothing);
    expect(find.text('Aaron Chia'), findsOneWidget); // in the list
    final saved = (await tester.runAsync(app.students.fetchAll))!
        .singleWhere((s) => s.name == 'Aaron Chia');
    expect(saved.phone, '012-777 8899');
    expect(saved.monthlyFee, 180);
    expect(saved.level, 'HSK 1');
    expect(saved.isActive, isTrue);
  });

  group('TC-16 student sees upcoming classes', () {
    testWidgets('three classes, soonest first, with date, time and place',
        (tester) async {
      usePhoneScreen(tester);
      // Created out of order on purpose.
      await TestApp(signedInAs: testStudent, classes: [
        _class('Speaking', 15, 9, 'Room C'),
        _class('Listening', 10, 16, 'Online'),
        _class('Writing', 10, 9, 'Room A'),
      ]).pump(tester);
      await openTab(tester, 'Schedule');

      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(top('Writing'), lessThan(top('Listening'))); // same day, by time
      expect(top('Listening'), lessThan(top('Speaking'))); // then by date
      for (final (date, time, place) in [
        ('10 Dec', '9:00', 'Room A'),
        ('10 Dec', '4:00', 'Online'),
        ('15 Dec', '9:00', 'Room C'),
      ]) {
        expect(
          find.byWidgetPredicate((w) =>
              w is Text &&
              (w.data ?? '').contains(date) &&
              w.data!.contains(time) &&
              w.data!.contains(place)),
          findsOneWidget,
          reason: '$date $time $place',
        );
      }
      expect(find.text('No upcoming classes'), findsNothing);
    });

    testWidgets('no classes shows "No upcoming classes"', (tester) async {
      usePhoneScreen(tester);
      await TestApp(signedInAs: testStudent, classes: []).pump(tester);
      await openTab(tester, 'Schedule');
      expect(find.text('No upcoming classes'), findsOneWidget);
    });
  });

  testWidgets('TC-19 student sees "Paid" when this month is paid',
      (tester) async {
    usePhoneScreen(tester);
    await TestApp(signedInAs: testStudent, payments: [
      Payment(
        id: 'p1',
        studentId: 's3',
        year: 2026,
        month: 12,
        amount: 150, // Aisyah's full fee
        paidOn: DateTime(2026, 12, 2),
        recordedAt: DateTime(2026, 12, 2, 9),
        method: PaymentMethod.cash,
      ),
    ]).pump(tester);
    await openTab(tester, 'Payment');

    final card = find.ancestor(
        of: find.text('December 2026'), matching: find.byType(Card));
    expect(find.descendant(of: card, matching: find.text('Paid')),
        findsOneWidget);
    expect(find.text('Paid in full. Thank you!'), findsOneWidget);
  });

  testWidgets('TC-23 student opens their own material, read-only',
      (tester) async {
    usePhoneScreen(tester);
    final materials = MockMaterialRepository(
      delay: Duration.zero,
      seed: [],
      clock: () => testNow,
      readFile: (_) async => Uint8List.fromList(_png),
    );
    await tester.runAsync(() async {
      for (final (student, title) in [('s3', 'Radicals'), ('s1', 'Tones')]) {
        await materials.addFile(
          studentId: student,
          title: title,
          fileName: '$title.png',
          filePath: '$title.png',
          sizeBytes: _png.length,
        );
      }
    });
    await TestApp(signedInAs: testStudent, materials: materials).pump(tester);
    await openTab(tester, 'Materials');
    expect(find.text('Tones'), findsNothing); // another student's

    // It can be saved for offline use.
    expect(find.byTooltip('Download'), findsOneWidget);

    await tester.tap(find.text('Radicals'));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.text('Could not open this file'), findsNothing);
    // Nothing to change or delete it.
    expect(find.byType(TextField), findsNothing);
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    expect(find.text('Upload'), findsNothing);
  });
}
