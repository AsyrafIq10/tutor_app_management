import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:tutor_app_management/core/theme/app_theme.dart';
import 'package:tutor_app_management/data/ai_repository.dart';
import 'package:tutor_app_management/features/tutor/chatbot/chatbot_screen.dart';

Future<MockAiRepository> _pump(WidgetTester tester,
    Future<Object?> Function(String question) answer) async {
  final ai = MockAiRepository(
    delay: Duration.zero,
    handler: (r) => answer(r.question),
  );
  await tester.pumpWidget(Provider<AiRepository>.value(
    value: ai,
    child: MaterialApp(theme: AppTheme.light, home: const ChatbotScreen()),
  ));
  return ai;
}

void main() {
  testWidgets('UI-11 empty chat shows starter questions; a chip asks it',
      (tester) async {
    final ai = await _pump(tester, (_) async => {
          'answer': '2 unpaid for December 2026:\n- Daniel Lim: RM 240',
        });
    expect(find.text('Ask about your classes and fees'), findsOneWidget);
    expect(find.textContaining('Student names are hidden'), findsOneWidget);

    await tester.tap(find.text("Who hasn't paid this month?"));
    await tester.pumpAndSettle();
    expect(ai.sent.single.question, "Who hasn't paid this month?");
    expect(find.text("Who hasn't paid this month?"), findsOneWidget); // bubble
    expect(find.textContaining('Daniel Lim: RM 240'), findsOneWidget);
    expect(find.text('Ask about your classes and fees'), findsNothing);
  });

  testWidgets('typing a question and sending it; phone numbers removed',
      (tester) async {
    final ai = await _pump(tester, (_) async => {'answer': 'Tomorrow 10:00 AM.'});
    await tester.enterText(find.byType(TextField), 'Is 012-345 6789 free?');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(ai.sent.single.question, 'Is [phone removed] free?');
    expect(find.text('Tomorrow 10:00 AM.'), findsOneWidget);
    // The box is cleared after sending.
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty);
  });

  testWidgets('TC-AI-04 an error shows "Try again", which asks again',
      (tester) async {
    var calls = 0;
    await _pump(tester, (_) async {
      if (++calls == 1) throw const AiServerException();
      return {'answer': 'Back online.'};
    });
    await tester.tap(find.text('Who has class this week?'));
    await tester.pumpAndSettle();
    expect(find.textContaining('not available right now'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Back online.'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('"Thinking…" shows while waiting; New chat clears the thread',
      (tester) async {
    await _pump(tester, (_) async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      return {'answer': 'Done.'};
    });
    await tester.tap(find.text('Who has class this week?'));
    await tester.pump();
    expect(find.text('Thinking…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(find.text('Done.'), findsOneWidget);

    await tester.tap(find.byTooltip('New chat'));
    await tester.pumpAndSettle();
    expect(find.text('Done.'), findsNothing);
    expect(find.text('Ask about your classes and fees'), findsOneWidget);
  });
}
