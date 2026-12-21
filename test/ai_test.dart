import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tutor_app_management/data/ai_repository.dart';
import 'package:tutor_app_management/features/tutor/chatbot/ai_request.dart';
import 'package:tutor_app_management/features/tutor/chatbot/chatbot_provider.dart';
import 'package:tutor_app_management/models/enums.dart';
import 'package:tutor_app_management/models/payment.dart';
import 'package:tutor_app_management/models/student.dart';

Student _student(String id, String name, String phone,
        {double fee = 150, int dueDay = 10, bool active = true}) =>
    Student(
      id: id,
      name: name,
      phone: phone,
      ageGroup: AgeGroup.adult,
      level: 'HSK 1',
      classType: ClassType.group,
      monthlyFee: fee,
      dueDay: dueDay,
      createdAt: DateTime(2026, 1, 1),
      notes: 'Mother: 012-777 8899',
      isActive: active,
    );

final _students = [
  _student('s1', 'Aisyah Rahman', '017-889 1023'),
  _student('s2', 'Daniel Lim', '012-345 6789', fee: 240, dueDay: 5),
  _student('s3', 'Kevin Wong', '013-222 4410', fee: 180, dueDay: 15),
  _student('s4', 'Mei Ling Tan', '016-404 7788', fee: 200, dueDay: 20),
  _student('s5', 'Brandon Lee', '012-998 1200', active: false),
];

Payment _pay(Student student) => Payment(
      id: 'p-${student.id}',
      studentId: student.id,
      year: 2026,
      month: 12,
      amount: student.monthlyFee,
      paidOn: DateTime(2026, 12, 3),
      recordedAt: DateTime(2026, 12, 3, 18),
      method: PaymentMethod.cash,
    );

void main() {
  group('FR-AI-01 request building', () {
    test('TC-AI-01 only the question is sent; the server adds the data',
        () {
      final request =
          AiRequestBuilder.build(question: "  What is Aisyah's schedule? ");
      expect(request.toJson(), {'question': "What is Aisyah's schedule?"});
    });

    test('TC-AI-06 phone and IC numbers typed in the question are removed', () {
      final request = AiRequestBuilder.build(
        question: 'Is 012-345 6789 or IC 900101-13-5678 free at 10:30 on 2026?',
      );
      final sent = jsonEncode(request.toJson());
      expect(sent, isNot(contains('012-345 6789')));
      expect(sent, isNot(contains('900101-13-5678')));
      expect(PiiScrubber.containsPii(request.question), isFalse);
      // Times and years are kept.
      expect(request.question, contains('10:30'));
      expect(request.question, contains('2026'));
    });
  });

  group('aiProxy repository', () {
    test('sends the question and reads the answer', () async {
      Map<String, Object>? sent;
      final repo = FunctionsAiRepository.withCaller((data) async {
        sent = data;
        return {'answer': ' Daniel Lim still owes RM 240. '};
      });
      final res =
          await repo.ask(AiRequestBuilder.build(question: 'Has Daniel paid?'));
      expect(sent, {'question': 'Has Daniel paid?'});
      expect(res.answer, 'Daniel Lim still owes RM 240.');
    });

    test('server error codes become clear messages', () async {
      Future<AiException> errorFor(String code, [String? message]) async {
        final repo = FunctionsAiRepository.withCaller((_) async =>
            throw FirebaseFunctionsException(code: code, message: message ?? ''));
        try {
          await repo.ask(const AiRequest(question: 'x'));
        } on AiException catch (e) {
          return e;
        }
        throw TestFailure('no exception for $code');
      }

      expect(await errorFor('deadline-exceeded'), isA<AiTimeoutException>());
      expect(await errorFor('DEADLINE_EXCEEDED'), isA<AiTimeoutException>());
      expect((await errorFor('resource-exhausted', 'The assistant is busy.')).message,
          contains('wait a minute'));
      expect(
          (await errorFor('resource-exhausted',
                  'Daily limit of 50 questions reached. Try again tomorrow.'))
              .message,
          contains('Daily limit of 50'));
      expect(await errorFor('permission-denied'), isA<AiNotAllowedException>());
      expect(await errorFor('unauthenticated'), isA<AiNotAllowedException>());
      expect((await errorFor('invalid-argument', 'Type a question first.')).message,
          'Type a question first.');
      expect(await errorFor('unavailable'), isA<AiServerException>());
      expect(await errorFor('internal'), isA<AiServerException>());
    });

    test('a reply in the wrong shape is a format error', () async {
      final repo = FunctionsAiRepository.withCaller((_) async => 'oops');
      expect(() => repo.ask(const AiRequest(question: 'x')),
          throwsA(isA<AiFormatException>()));
    });

    test('the app waits 10 seconds (agreed instead of 5)', () {
      expect(FunctionsAiRepository.timeout, const Duration(seconds: 10));
    });
  });

  group('FR-AI-01 chat thread', () {
    Future<ChatbotProvider> ask(MockAiRepository ai) async {
      final chat = ChatbotProvider(ai);
      await chat.send('When is my next class?');
      return chat;
    }

    test('TC-AI-02 a valid response is shown in the chat thread', () async {
      final chat = await ask(MockAiRepository(
        delay: Duration.zero,
        handler: (_) async => {'answer': 'Tomorrow at 10:00 am, online.'},
      ));
      expect(chat.messages.map((m) => m.role),
          [ChatRole.user, ChatRole.assistant]);
      expect(chat.messages.last.text, 'Tomorrow at 10:00 am, online.');
      expect(chat.error, isNull);
    });

    test('a reply the app cannot read shows an error, not a crash', () async {
      final chat = await ask(MockAiRepository(
        delay: Duration.zero,
        handler: (_) async => {'text': 'wrong shape'},
      ));
      expect(chat.error, isA<AiFormatException>());
      expect(chat.messages, hasLength(1));
    });

    test('TC-AI-04 timeout shows an error with Retry; Retry works', () async {
      var calls = 0;
      final ai = MockAiRepository(
        delay: Duration.zero,
        timeout: const Duration(milliseconds: 20),
        handler: (_) async {
          calls++;
          if (calls == 1) {
            await Future<void>.delayed(const Duration(milliseconds: 200));
          }
          return {'answer': 'Tomorrow at 10:00 am.'};
        },
      );
      final chat = await ask(ai);
      expect(chat.error, isA<AiTimeoutException>());
      expect(chat.canRetry, isTrue);
      expect(chat.sending, isFalse);

      await chat.retry();
      expect(chat.error, isNull);
      expect(chat.messages.last.text, 'Tomorrow at 10:00 am.');
      expect(ai.sent, hasLength(2));
    });

    test('TC-AI-04 server error shows an error message, no crash', () async {
      final chat = await ask(MockAiRepository(
        delay: Duration.zero,
        handler: (_) async => throw aiExceptionForStatus(500),
      ));
      expect(chat.error, isA<AiServerException>());
      expect(chat.canRetry, isTrue);
    });

    test('TC-AI-07 rate limit (429) shows a back-off message, no crash',
        () async {
      final chat = await ask(MockAiRepository(
        delay: Duration.zero,
        handler: (_) async => throw aiExceptionForStatus(429),
      ));
      expect(chat.error, isA<AiRateLimitException>());
      expect(chat.error!.message, contains('wait'));
    });

    test('an empty question is not sent', () async {
      final ai = MockAiRepository(delay: Duration.zero);
      final chat = ChatbotProvider(ai);
      await chat.send('   ');
      expect(ai.sent, isEmpty);
      expect(chat.messages, isEmpty);
    });
  });

  group('FR-AI-02 unpaid list', () {
    test('TC-AI-03 four unpaid students: correct list and total', () {
      final text = unpaidSummaryText(
        students: _students,
        payments: const [],
        year: 2026,
        month: 12,
        today: DateTime(2026, 12, 16),
      );
      // 150 + 240 + 180 + 200 = 770. Brandon is inactive and skipped.
      expect(text, startsWith('4 unpaid for December 2026 (total RM 770)'));
      expect(text, contains('Daniel Lim: RM 240, due 5 Dec (overdue)'));
      expect(text, contains('Mei Ling Tan: RM 200, due 20 Dec'));
      expect(text, isNot(contains('Brandon')));
      // Sorted by due date.
      expect(text.indexOf('Daniel'), lessThan(text.indexOf('Aisyah')));
    });

    test('TC-AI-03 everyone paid shows "All paid for <month>"', () {
      final text = unpaidSummaryText(
        students: _students,
        payments: [for (final s in _students.take(4)) _pay(s)],
        year: 2026,
        month: 12,
        today: DateTime(2026, 12, 16),
      );
      expect(text, 'All paid for December 2026');
    });

    test('a deposit lists only what is still owed', () {
      final text = unpaidSummaryText(
        students: [_students[1]],
        payments: [
          _pay(_students[1]).copyWith(amount: 100, isDeposit: true),
        ],
        year: 2026,
        month: 12,
        today: DateTime(2026, 12, 16),
      );
      expect(text, contains('Daniel Lim: RM 140, due 5 Dec (overdue)'));
    });
  });
}
