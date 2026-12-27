import 'dart:io';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tutor_app_management/core/router/app_router.dart';
import 'package:tutor_app_management/models/app_notification.dart';
import 'package:tutor_app_management/models/app_user.dart';

import 'helpers/test_app.dart';

/// SUS-T03 (NFR-SUS-02), the parts a computer can check on the main screens:
/// text contrast, button labels, 48 dp tap targets and 200% text size.
/// TalkBack itself still needs a person with a phone.

/// Tests normally draw every letter as a wide square. Real letters are needed
/// to know if large text fits, so load the Roboto that ships with Flutter.
Future<void> _loadRoboto() async {
  final dir = Directory(
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts');
  final fonts = [
    for (final f in dir.listSync().whereType<File>())
      if (RegExp(r'[/\\]roboto-(regular|medium|bold)\.ttf$',
              caseSensitive: false)
          .hasMatch(f.path))
        f,
  ];
  expect(fonts, hasLength(3), reason: 'Roboto not found in ${dir.path}');
  final loader = FontLoader('Roboto');
  for (final f in fonts) {
    loader.addFont(f.readAsBytes().then(ByteData.sublistView));
  }
  await loader.load();
}

/// Name, who is signed in, and where to go.
const _screens = <(String, AppUser?, String)>[
  ('Login', null, '/login'),
  ('Join with invite code', null, '/join'),
  ('Tutor home', testTutor, TutorRoutes.home),
  ('Students', testTutor, TutorRoutes.students),
  ('Schedule', testTutor, TutorRoutes.schedule),
  ('Payments', testTutor, TutorRoutes.payments),
  ('Chatbot', testTutor, TutorRoutes.chatbot),
  ('Add student', testTutor, TutorRoutes.addStudent),
  ('Student profile', testTutor, '/tutor/student/s1'),
  ('Add class', testTutor, TutorRoutes.addClass),
  ('Attendance', testTutor, '/tutor/class/c1/attendance'),
  ('Record payment', testTutor, '/tutor/payment/new'),
  ('Student home', testStudent, StudentRoutes.home),
  ('Student schedule', testStudent, StudentRoutes.schedule),
  ('Student progress', testStudent, StudentRoutes.progress),
  ('Student materials', testStudent, StudentRoutes.materials),
  ('Student payment', testStudent, StudentRoutes.payment),
  ('Notifications (tutor)', testTutor, notificationsRoute),
  ('Notifications (student)', testStudent, notificationsRoute),
];

/// One unread message for each role.
final _notifications = [
  AppNotification(
    id: 'n1',
    uid: testTutor.uid,
    type: NotificationType.overduePayment,
    title: 'Overdue payment',
    body: 'Aisyah Rahman still owes RM 150 for December 2026',
    createdAt: testNow,
  ),
  AppNotification(
    id: 'n2',
    uid: testStudent.uid,
    type: NotificationType.classReminder,
    title: 'Class at 1:00 PM',
    body: 'HSK 1, Tuesday, 8 December 2026, 1:00 PM to 2:00 PM. '
        'Location: Room 2',
    createdAt: testNow,
  ),
];

const _contrast = 'text contrast';
const _tapSize = 'tap targets are at least 48 dp';
const _largeText = '200% text fits';

/// Defects in docs/LOGD.md that are not fixed. These checks are skipped;
/// after a fix, delete the line here so the check runs again.
const _openDefects = {
  // D-04: green and grey text is too light on the mint background.
  // Decided on 23 Dec 2026 to keep the colours.
  'Login $_contrast',
  'Join with invite code $_contrast',
  'Tutor home $_contrast',
  'Chatbot $_contrast',
  'Attendance $_contrast',
  'Record payment $_contrast',
  'Student home $_contrast',
};

void main() {
  setUpAll(_loadRoboto);

  Future<void> open(WidgetTester tester, AppUser? user, String path) async {
    final app = TestApp(signedInAs: user, notifications: _notifications);
    await app.pump(tester);
    app.router.go(path);
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, path);
  }

  for (final (name, user, path) in _screens) {
    group('SUS-T03 $name', () {
      for (final (check, guideline) in [
        (_contrast, textContrastGuideline),
        ('buttons have labels', labeledTapTargetGuideline),
        (_tapSize, androidTapTargetGuideline),
      ]) {
        testWidgets(check, (tester) async {
          final semantics = tester.ensureSemantics();
          // Tall, so the whole page is checked without scrolling.
          usePhoneScreen(tester, size: const Size(360, 2400));
          await open(tester, user, path);
          await expectLater(tester, meetsGuideline(guideline));
          semantics.dispose();
        }, skip: _openDefects.contains('$name $check'));
      }

      for (final height in [800.0, 2400.0]) {
        testWidgets('$_largeText (360 x ${height.toInt()} dp)',
            (tester) async {
          usePhoneScreen(tester, size: Size(360, height));
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue);
          // Text that does not fit makes Flutter report an overflow,
          // which fails the test.
          await open(tester, user, path);
        }, skip: _openDefects.contains('$name $_largeText'));
      }
    });
  }

  testWidgets('SUS-T03 Schedule day buttons can be pressed with TalkBack',
      (tester) async {
    final semantics = tester.ensureSemantics();
    usePhoneScreen(tester);
    await open(tester, testTutor, TutorRoutes.schedule);
    // Only the button: the page heading shows the chosen date too.
    final day = find.semantics.byPredicate((node) =>
        node.label.startsWith('Wednesday, 9 December') &&
        node.flagsCollection.isButton);
    bool selected() =>
        day.evaluate().single.flagsCollection.isSelected == Tristate.isTrue;
    expect(selected(), isFalse);

    // The same action TalkBack sends on a double tap.
    tester.semantics.tap(day);
    await tester.pumpAndSettle();
    expect(selected(), isTrue);
    semantics.dispose();
  });

  testWidgets('Schedule day buttons keep their 64 dp height at normal text size',
      (tester) async {
    usePhoneScreen(tester);
    await open(tester, testTutor, TutorRoutes.schedule);
    final day = find.ancestor(of: find.text('9'), matching: find.byType(InkWell));
    expect(tester.getSize(day.first).height, 64);
  });
}
