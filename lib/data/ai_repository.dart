import 'dart:async';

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

/// TC-AI-07: too many requests (HTTP 429) or the free quota is used up.
class AiRateLimitException extends AiException {
  const AiRateLimitException()
      : super('The assistant is busy. Please wait a minute and try again.');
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
/// will call the `aiProxy` Cloud Function; the key never reaches the app.
abstract class AiRepository {
  Future<AiResponse> ask(AiRequest request);
}

/// Maps a raw HTTP status from `aiProxy` to the right exception.
/// Used by the real repository later and tested now.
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
        'answer': request.schedule.isEmpty
            ? 'You have no classes in the schedule I can see.'
            : 'You have ${request.schedule.length} class(es) in the schedule.',
      };
}
