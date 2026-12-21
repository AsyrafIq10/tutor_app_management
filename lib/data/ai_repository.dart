import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';

import '../features/tutor/chatbot/ai_request.dart';

/// Why an AI call failed. Each one has a message the chat can show.
sealed class AiException implements Exception {
  const AiException(this.message);
  final String message;
}

/// TC-AI-04: no answer in time.
class AiTimeoutException extends AiException {
  const AiTimeoutException()
      : super('The assistant took too long to answer. Please try again.');
}

/// TC-AI-04: the server or the AI service failed.
class AiServerException extends AiException {
  const AiServerException()
      : super('The assistant is not available right now. Please try again.');
}

/// TC-AI-07: too many requests (HTTP 429) or the daily limit is reached.
class AiRateLimitException extends AiException {
  const AiRateLimitException([String? message])
      : super(message ??
            'The assistant is busy. Please wait a minute and try again.');
}

/// BR-12: not logged in, or not the tutor.
class AiNotAllowedException extends AiException {
  const AiNotAllowedException()
      : super('Only the tutor can use the chatbot. Please log in again.');
}

/// The server refused the question (empty or too long).
class AiBadQuestionException extends AiException {
  const AiBadQuestionException(super.message);
}

/// TC-AI-02: the reply could not be read.
class AiFormatException extends AiException {
  const AiFormatException()
      : super('The assistant sent an answer the app could not read.');
}

/// Reads the JSON reply from `aiProxy`: `{"answer": "..."}`.
class AiResponse {
  const AiResponse(this.answer);
  final String answer;

  factory AiResponse.fromJson(Object? json) {
    if (json is Map && json['answer'] is String) {
      final answer = (json['answer'] as String).trim();
      if (answer.isNotEmpty) return AiResponse(answer);
    }
    throw const AiFormatException();
  }
}

/// Screens and providers depend only on this interface. The real version
/// calls the `aiProxy` Cloud Function; the key never reaches the app.
abstract class AiRepository {
  Future<AiResponse> ask(AiRequest request);
}

/// Maps a raw HTTP status to the right exception.
AiException aiExceptionForStatus(int statusCode) => switch (statusCode) {
      429 => const AiRateLimitException(),
      408 || 504 => const AiTimeoutException(),
      _ => const AiServerException(),
    };

/// In-memory stand-in for development and tests.
class MockAiRepository implements AiRepository {
  MockAiRepository({
    this.delay = const Duration(milliseconds: 600),
    this.timeout = const Duration(seconds: 15),
    Future<Object?> Function(AiRequest request)? handler,
  }) : _handler = handler ?? _defaultHandler;

  final Duration delay;
  final Duration timeout;
  final Future<Object?> Function(AiRequest request) _handler;

  /// Every request sent, so tests can check what would leave the phone.
  final List<AiRequest> sent = [];

  @override
  Future<AiResponse> ask(AiRequest request) async {
    sent.add(request);
    try {
      await Future<void>.delayed(delay);
      final json = await _handler(request).timeout(timeout);
      return AiResponse.fromJson(json);
    } on TimeoutException {
      throw const AiTimeoutException();
    }
  }

  static Future<Object?> _defaultHandler(AiRequest request) async => {
        'answer': 'This is a demo answer (mock data). The real assistant '
            'answers about class schedules and unpaid fees.',
      };
}

/// Calls the `aiProxy` Cloud Function (Singapore region).
class FunctionsAiRepository implements AiRepository {
  FunctionsAiRepository(FirebaseFunctions functions)
      : _call = ((data) async {
          final callable = functions.httpsCallable(
            'aiProxy',
            options: HttpsCallableOptions(timeout: timeout),
          );
          return (await callable.call<Object?>(data)).data;
        });

  /// For tests: [call] stands in for the Cloud Function.
  FunctionsAiRepository.withCaller(this._call);

  /// The app waits up to 10 s for an answer (agreed instead of 5 s, because
  /// a function's first call after a quiet period is slower). NFR-AI-02's
  /// "90% of answers under 5 s" is still measured in testing.
  static const timeout = Duration(seconds: 10);

  final Future<Object?> Function(Map<String, Object> data) _call;

  @override
  Future<AiResponse> ask(AiRequest request) async {
    try {
      final data = await _call(request.toJson())
          .timeout(timeout + const Duration(seconds: 1));
      return AiResponse.fromJson(data);
    } on TimeoutException {
      throw const AiTimeoutException();
    } on FirebaseFunctionsException catch (e) {
      throw aiExceptionFor(e.code, e.message);
    }
  }
}

/// Maps an `aiProxy` error code to the message the chat shows.
AiException aiExceptionFor(String code, String? serverMessage) {
  final c = code.toLowerCase().replaceAll('_', '-');
  return switch (c) {
    'deadline-exceeded' => const AiTimeoutException(),
    'resource-exhausted' =>
      (serverMessage ?? '').startsWith('Daily limit')
          ? AiRateLimitException(serverMessage)
          : const AiRateLimitException(),
    'permission-denied' || 'unauthenticated' => const AiNotAllowedException(),
    'invalid-argument' =>
      AiBadQuestionException(serverMessage ?? 'Please check your question.'),
    _ => const AiServerException(),
  };
}
