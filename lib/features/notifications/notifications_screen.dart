import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/empty_state.dart';
import '../../models/app_notification.dart';
import '../auth/auth_provider.dart';
import 'notifications_provider.dart';

/// Notifications (UI-12, FR-17, FR-18), for both roles.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  @override
  void initState() {
    super.initState();
    // Start loading after this build, not during it.
    Future.microtask(context.read<NotificationsProvider>().load);
  }

  void _open(AppNotification n) {
    context.read<NotificationsProvider>().markRead(n);
    switch (n.type) {
      case NotificationType.classReminder:
        context.go(StudentRoutes.schedule);
      case NotificationType.overduePayment:
        final isTutor =
            context.read<AuthProvider>().user?.isTutor ?? false;
        if (isTutor) context.push(TutorRoutes.student(n.refId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<NotificationsProvider>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          if (p.unread > 0)
            IconButton(
              tooltip: 'Mark all as read',
              icon: const Icon(Icons.done_all),
              onPressed: p.markAllRead,
            ),
        ],
      ),
      body: _body(p),
    );
  }

  Widget _body(NotificationsProvider p) {
    if (!p.loaded) {
      if (p.error == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return EmptyState(
        icon: Icons.cloud_off_outlined,
        title: p.error!,
        actionLabel: 'Try again',
        onAction: p.load,
      );
    }
    if (p.items.isEmpty) {
      final isTutor = context.read<AuthProvider>().user?.isTutor ?? false;
      return EmptyState(
        icon: Icons.notifications_none,
        title: 'No notifications yet',
        message: isTutor
            ? 'You will get an alert here when a payment is overdue.'
            : 'You will get a reminder here 1 hour before each class.',
        actionLabel: 'Refresh',
        onAction: p.load,
      );
    }
    return RefreshIndicator(
      onRefresh: p.load,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        itemCount: p.items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (_, i) => _NotificationCard(
          notification: p.items[i],
          onTap: () => _open(p.items[i]),
        ),
      ),
    );
  }
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({required this.notification, required this.onTap});

  final AppNotification notification;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final n = notification;
    final text = Theme.of(context).textTheme;
    final overdue = n.type == NotificationType.overduePayment;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                backgroundColor:
                    overdue ? AppColors.errorSoft : AppColors.mintSoft,
                child: Icon(
                  overdue ? Icons.payments_outlined : Icons.event_outlined,
                  color: overdue ? AppColors.error : AppColors.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      n.title,
                      style: text.titleSmall?.copyWith(
                        color: AppColors.textDark,
                        fontWeight: n.read ? FontWeight.w500 : FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      n.body,
                      style: text.bodyMedium
                          ?.copyWith(color: AppColors.textDark),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${shortDate(n.createdAt)}, ${formatTime(n.createdAt)}',
                      style: text.bodySmall
                          ?.copyWith(color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              if (!n.read) ...[
                const SizedBox(width: 8),
                // Read out by TalkBack, so unread is not shown by colour only.
                Semantics(
                  label: 'Unread',
                  child: const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Badge(smallSize: 10),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
