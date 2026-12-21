import 'dart:math';

/// FR-02: a one-time code the tutor gives a student so they can create
/// their own login. Stored as invites/{code}.
class Invite {
  const Invite({
    required this.code,
    required this.studentId,
    required this.studentName,
    required this.createdAt,
    required this.expiresAt,
    this.used = false,
    this.usedBy,
  });

  /// e.g. "TQ-7KQ2-M9XA". Also the document id.
  final String code;
  final String studentId;

  /// Shown to the student and used as their account name.
  final String studentName;
  final DateTime createdAt;
  final DateTime expiresAt;
  final bool used;

  /// The uid of the account that used it.
  final String? usedBy;

  /// How long a code works.
  static const validFor = Duration(days: 7);

  /// No 0/O or 1/I/L, so codes are easy to read out and type.
  static const alphabet = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
  static const prefix = 'TQ';

  bool isExpired(DateTime now) => !now.isBefore(expiresAt);

  /// Can still be used to create an account.
  bool isUsable(DateTime now) => !used && !isExpired(now);

  /// A new random code: "TQ-" + 8 characters (31^8, about 850 billion
  /// possibilities), made with a secure random generator.
  static String generateCode([Random? random]) {
    final r = random ?? Random.secure();
    String part() =>
        List.generate(4, (_) => alphabet[r.nextInt(alphabet.length)]).join();
    return '$prefix-${part()}-${part()}';
  }

  /// Accepts what people actually type: lower case, spaces, missing
  /// dashes or a missing "TQ". Returns "TQ-XXXX-XXXX", or null if it
  /// cannot be a code.
  static String? normalize(String input) {
    var chars = input.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (chars.length == 10 && chars.startsWith(prefix)) {
      chars = chars.substring(2);
    }
    if (chars.length != 8) return null;
    if (chars.split('').any((c) => !alphabet.contains(c))) return null;
    return '$prefix-${chars.substring(0, 4)}-${chars.substring(4)}';
  }
}
