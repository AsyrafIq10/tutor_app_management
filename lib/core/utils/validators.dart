import '../../models/invite.dart';
import '../../models/study_material.dart';

class Validators {
  static final _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static final _letterRegex = RegExp(r'[A-Za-zÀ-ɏ一-鿿]');
  static final _feeRegex = RegExp(r'^\d+(\.\d{1,2})?$');

  static String? email(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return 'Enter your email';
    if (!_emailRegex.hasMatch(text)) return 'Enter a valid email address';
    return null;
  }

  /// Optional email: empty is fine, otherwise it must look like one.
  static String? optionalEmail(String? value) =>
      (value ?? '').trim().isEmpty ? null : email(value);

  static String? password(String? value) {
    if ((value ?? '').isEmpty) return 'Enter your password';
    return null;
  }

  /// FR-02: a new password (Firebase needs at least 6 characters).
  static String? newPassword(String? value) {
    final text = value ?? '';
    if (text.isEmpty) return 'Choose a password';
    if (text.length < 6) return 'Use at least 6 characters';
    return null;
  }

  /// FR-02: "TQ-7KQ2-M9XA"; spaces, dashes and lower case are fine.
  static String? inviteCode(String? value) {
    if ((value ?? '').trim().isEmpty) return 'Enter your invite code';
    if (Invite.normalize(value!) == null) {
      return 'Check the code, e.g. TQ-7KQ2-M9XA';
    }
    return null;
  }

  /// FR-13: a material title.
  static String? materialTitle(String? value) {
    if ((value ?? '').trim().isEmpty) return 'Enter a title';
    return null;
  }

  /// FR-13: only YouTube video links.
  static String? youtubeUrl(String? value) {
    if ((value ?? '').trim().isEmpty) return 'Paste the YouTube link';
    if (StudyMaterial.youtubeIdFrom(value!) == null) {
      return 'Use a YouTube video link, e.g. https://youtu.be/...';
    }
    return null;
  }

  /// Required, with at least 2 letters.
  static String? fullName(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return 'Enter the full name';
    if (_letterRegex.allMatches(text).length < 2) {
      return 'Name is too short';
    }
    return null;
  }

  /// 9 to 12 digits after removing spaces, "-" and "+".
  static String? phone(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return 'Enter a contact number';
    final cleaned = text.replaceAll(RegExp(r'[\s\-+]'), '');
    if (!RegExp(r'^\d{9,12}$').hasMatch(cleaned)) {
      return 'Enter a valid phone number';
    }
    return null;
  }

  /// A number above 0 with at most 2 decimal places.
  static String? fee(String? value) =>
      _money(value, empty: 'Enter the monthly fee', name: 'Fee');

  /// FR-10: payment amount must be more than 0 (RM 0.01 is the smallest).
  static String? paymentAmount(String? value) =>
      _money(value, empty: 'Enter the amount', name: 'Amount');

  /// FR-06: a class needs a title, e.g. "HSK 1 Group".
  static String? classTitle(String? value) {
    if ((value ?? '').trim().isEmpty) return 'Enter a class title';
    return null;
  }

  /// FR-06: where the class takes place, e.g. "Online (Zoom)".
  static String? location(String? value) {
    if ((value ?? '').trim().isEmpty) return 'Enter a location';
    return null;
  }

  /// FR-15: a progress note cannot be empty.
  static String? progressNote(String? value) {
    if ((value ?? '').trim().isEmpty) return 'Write a progress note';
    return null;
  }

  static String? _money(String? value,
      {required String empty, required String name}) {
    final text = (value ?? '').trim().replaceAll(',', '');
    if (text.isEmpty) return empty;
    if (!_feeRegex.hasMatch(text)) return 'Enter a valid amount, e.g. 150';
    if (double.parse(text) <= 0) return '$name must be more than 0';
    return null;
  }
}
