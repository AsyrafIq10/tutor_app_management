import 'package:intl/intl.dart';

import '../../../models/class_session.dart';
import '../../../models/student.dart';

/// What the app sends to the `aiProxy` Cloud Function.
/// The Gemini key lives only on the server, never in the app.
class AiRequest {
  const AiRequest({
    required this.systemPrompt,
    required this.question,
    required this.schedule,
  });

  final String systemPrompt;
  final String question;

  /// Only schedule fields (FR-AI-01). No phone numbers, fees or notes.
  final List<Map<String, Object>> schedule;

  Map<String, Object> toJson() => {
        'systemPrompt': systemPrompt,
        'question': question,
        'schedule': schedule,
      };
}

/// Builds [AiRequest]s. Kept free of Flutter so it can be unit tested.
class AiRequestBuilder {
  static const systemPrompt =
      'You are the TutorIQ assistant for an independent Mandarin tutor. '
      'Answer only from the schedule data provided. '
      'If the answer is not in the data, say you do not know. '
      'Keep answers short and friendly.';

  static final _time = DateFormat('yyyy-MM-dd HH:mm');

  /// NFR-AI-04: builds the request with only the fields the AI needs.
  static AiRequest build({
    required String question,
    required Iterable<ClassSession> classes,
    required Iterable<Student> students,
  }) {
    final names = {for (final s in students) s.id: s.name};
    return AiRequest(
      systemPrompt: systemPrompt,
      question: PiiScrubber.scrub(question.trim()),
      schedule: [
        for (final c in classes)
          if (!c.isCancelled)
            {
              'title': c.title,
              'start': _time.format(c.start),
              'end': _time.format(c.end),
              'type': c.type.label,
              'location': c.location,
              'students': [
                for (final id in c.studentIds)
                  if (names[id] != null) names[id]!,
              ],
            },
      ],
    );
  }
}

/// NFR-AI-04: removes phone numbers and Malaysian IC numbers from text
/// before it leaves the phone.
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
