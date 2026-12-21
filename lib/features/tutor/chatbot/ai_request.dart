/// What the app sends to the `aiProxy` Cloud Function: only the question.
/// The function reads the schedule and payments itself, checks that the
/// caller is the tutor, and hides student names from Gemini. The Gemini
/// key lives only on the server, never in the app (NFR-AI-01).
class AiRequest {
  const AiRequest({required this.question});

  final String question;

  Map<String, Object> toJson() => {'question': question};
}

/// Builds [AiRequest]s. Kept free of Flutter so it can be unit tested.
class AiRequestBuilder {
  /// Same limit as the server (NFR-AI-03).
  static const maxQuestionLength = 300;

  /// NFR-AI-04: phone and IC numbers never leave the phone.
  static AiRequest build({required String question}) =>
      AiRequest(question: PiiScrubber.scrub(question.trim()));
}

/// NFR-AI-04: removes phone numbers and Malaysian IC numbers from text
/// before it leaves the phone. The server does the same again.
class PiiScrubber {
  static const phoneMask = '[phone removed]';
  static const icMask = '[IC removed]';

  /// 900101-13-5678 or 900101135678.
  static final _ic = RegExp(r'\b\d{6}-?\d{2}-?\d{4}\b');

  /// Any run of digits, spaces and dashes (optionally starting with +).
  static final _digitRun = RegExp(r'\+?\d[\d\s-]*\d');

  static String scrub(String text) {
    final noIc = text.replaceAll(_ic, icMask);
    return noIc.replaceAllMapped(_digitRun, (m) {
      final digits = m[0]!.replaceAll(RegExp(r'\D'), '');
      // Malaysian phone numbers have 9 to 12 digits. Shorter runs are
      // times, amounts or years and are kept.
      return digits.length >= 9 ? phoneMask : m[0]!;
    });
  }

  /// True when [text] still holds something that looks like a phone or IC.
  static bool containsPii(String text) => scrub(text) != text;
}
