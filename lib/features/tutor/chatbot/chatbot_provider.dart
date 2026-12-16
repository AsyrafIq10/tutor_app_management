import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../../../core/utils/formatters.dart';
import '../../../data/ai_repository.dart';
import '../../../models/class_session.dart';
import '../../../models/payment.dart';
import '../../../models/student.dart';
import 'ai_request.dart';

enum ChatRole { user, assistant }

class ChatMessage {
  const ChatMessage(this.role, this.text);
  final ChatRole role;
  final String text;
}

/// FR-AI-01: the chat thread. The screen only shows [messages], [sending]
/// and [error], and calls [send] / [retry].
class ChatbotProvider extends ChangeNotifier {
  ChatbotProvider(this._ai);

  final AiRepository _ai;

  final List<ChatMessage> _messages = [];
  bool _sending = false;
  AiException? _error;
  AiRequest? _lastRequest;

  List<ChatMessage> get messages => List.unmodifiable(_messages);
  bool get sending => _sending;

  /// Shown under the thread with a Retry button (TC-AI-04, TC-AI-07).
  AiException? get error => _error;
  bool get canRetry => _error != null && _lastRequest != null && !_sending;

  Future<void> send(
    String question, {
    required Iterable<ClassSession> classes,
    required Iterable<Student> students,
  }) async {
    if (question.trim().isEmpty || _sending) return;
    final request = AiRequestBuilder.build(
      question: question,
      classes: classes,
      students: students,
    );
    _messages.add(ChatMessage(ChatRole.user, question.trim()));
    await _ask(request);
  }

  /// Sends the last question again after an error.
  Future<void> retry() async {
    final request = _lastRequest;
    if (request == null || _sending) return;
    await _ask(request);
  }

  Future<void> _ask(AiRequest request) async {
    _lastRequest = request;
    _sending = true;
    _error = null;
    notifyListeners();
    try {
      final response = await _ai.ask(request);
      _messages.add(ChatMessage(ChatRole.assistant, response.answer));
      _lastRequest = null;
    } on AiException catch (e) {
      _error = e;
    } finally {
      _sending = false;
      notifyListeners();
    }
  }
}

/// FR-AI-02: the reply for "who has not paid this month?". Worked out in
/// the app from real payment data, so the numbers are always correct.
String unpaidSummaryText({
  required Iterable<Student> students,
  required Iterable<Payment> payments,
  required int year,
  required int month,
  required DateTime today,
}) {
  final monthName = DateFormat('MMMM yyyy', 'en_US').format(DateTime(year, month));
  final unpaid = unpaidFees(
    students: students,
    payments: payments,
    year: year,
    month: month,
    today: today,
  );
  if (unpaid.isEmpty) return 'All paid for $monthName';

  final total = unpaid.fold<double>(0, (sum, u) => sum + u.amount);
  final due = DateFormat('d MMM', 'en_US');
  final lines = [
    for (final u in unpaid)
      '- ${u.student.name}: ${formatRm(u.amount)}, due ${due.format(u.dueDate)}'
          '${u.status == PaymentStatus.overdue ? ' (overdue)' : ''}',
  ];
  return '${unpaid.length} unpaid for $monthName '
      '(total ${formatRm(total)}):\n${lines.join('\n')}';
}
