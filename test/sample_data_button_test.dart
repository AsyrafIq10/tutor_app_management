import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:tutor_app_management/data/class_repository.dart';
import 'package:tutor_app_management/data/payment_repository.dart';
import 'package:tutor_app_management/data/sample_data.dart';
import 'package:tutor_app_management/data/student_repository.dart';
import 'package:tutor_app_management/features/tutor/payments/payments_provider.dart';
import 'package:tutor_app_management/features/tutor/schedule/schedule_provider.dart';
import 'package:tutor_app_management/features/tutor/students/students_provider.dart';
import 'package:tutor_app_management/features/tutor/students/students_screen.dart';

/// Pretends to load: puts the sample students into the empty repository.
class _FakeSample implements SampleDataService {
  _FakeSample(this.target);
  final MockStudentRepository target;
  int calls = 0;

  @override
  Future<void> load() async {
    calls++;
    for (final s in sampleStudents()) {
      await target.add(s);
    }
  }
}

Future<_FakeSample?> _pump(WidgetTester tester, {required bool withSample}) async {
  final students = MockStudentRepository(delay: Duration.zero, seed: []);
  final sample = withSample ? _FakeSample(students) : null;
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => StudentsProvider(students)),
      ChangeNotifierProvider(
        create: (_) => ScheduleProvider(
            MockClassRepository(delay: Duration.zero, seed: [])),
      ),
      ChangeNotifierProvider(
        create: (_) => PaymentsProvider(
            MockPaymentRepository(delay: Duration.zero, seed: []), students),
      ),
      if (withSample) Provider<SampleDataService?>.value(value: sample),
    ],
    child: const MaterialApp(home: StudentsScreen()),
  ));
  await tester.pumpAndSettle();
  return sample;
}

void main() {
  testWidgets('empty Students tab offers "Load sample data" and loads it',
      (tester) async {
    final sample = await _pump(tester, withSample: true);
    expect(find.text('No students yet'), findsOneWidget);

    await tester.tap(find.text('Load sample data'));
    await tester.pumpAndSettle();
    expect(find.text('Load sample data?'), findsOneWidget);
    await tester.tap(find.text('Load'));
    await tester.pumpAndSettle();

    expect(sample!.calls, 1);
    expect(find.text('Sample data loaded'), findsOneWidget);
    expect(find.text('Daniel Lim'), findsOneWidget);
    expect(find.text('Load sample data'), findsNothing);
  });

  testWidgets('cancelling the dialog loads nothing', (tester) async {
    final sample = await _pump(tester, withSample: true);
    await tester.tap(find.text('Load sample data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(sample!.calls, 0);
    expect(find.text('No students yet'), findsOneWidget);
  });

  testWidgets('the mock app (no sample service) shows no button',
      (tester) async {
    await _pump(tester, withSample: false);
    expect(find.text('No students yet'), findsOneWidget);
    expect(find.text('Load sample data'), findsNothing);
  });
}
