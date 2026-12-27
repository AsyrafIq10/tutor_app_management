/// What a notification is about.
enum NotificationType {
  /// FR-18: a student's class starts in an hour.
  classReminder,

  /// FR-17: a student's fee is overdue (for the tutor).
  overduePayment,
}

/// One message in the user's notification list (UI-12). The Cloud
/// Functions create them; the app can only mark them as read.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.uid,
    required this.type,
    required this.title,
    required this.body,
    required this.createdAt,
    this.refId = '',
    this.read = false,
  });

  final String id;

  /// The user it is for.
  final String uid;
  final NotificationType type;
  final String title;
  final String body;
  final DateTime createdAt;

  /// The class (reminder) or the student (overdue payment) it is about.
  final String refId;
  final bool read;

  AppNotification asRead() => AppNotification(
        id: id,
        uid: uid,
        type: type,
        title: title,
        body: body,
        createdAt: createdAt,
        refId: refId,
        read: true,
      );
}
