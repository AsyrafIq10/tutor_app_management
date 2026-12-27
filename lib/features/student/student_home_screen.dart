import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/initials_avatar.dart';
import '../auth/auth_provider.dart';
import '../notifications/notification_bell.dart';
import '../tutor/progress/progress_notes.dart';
import 'student_shell.dart';
import 'student_widgets.dart';

/// Student Home tab (FR-01 Student role): greeting, next class, this
/// month's fee and the latest progress note. Each links to its own tab.
class StudentHomeScreen extends StatelessWidget {
  const StudentHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return StudentPage(
      title: 'TutorIQ',
      actions: [
        const NotificationBell(),
        IconButton(
          tooltip: 'Sign out',
          icon: const Icon(Icons.logout),
          onPressed: () => context.read<AuthProvider>().signOut(),
        ),
      ],
      children: (context, portal) {
        final student = portal.student!;
        final next = portal.nextClass;
        final latest = portal.notes.isEmpty ? null : portal.notes.first;
        const gap = SizedBox(height: 20);
        return [
          Row(
            children: [
              InitialsAvatar(initials: student.initials, size: 52),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Hi, ${student.name.split(' ').first}',
                      style: text.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textDark,
                      ),
                    ),
                    Text(
                      '${student.level} · ${student.classType.label}',
                      style:
                          text.bodyMedium?.copyWith(color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          gap,
          SectionHeader('Next class',
              onSeeAll: () => goToStudentTab(context, StudentTabs.schedule)),
          if (next == null)
            const EmptyState(
              compact: true,
              icon: Icons.event_available_outlined,
              title: 'No upcoming classes',
            )
          else
            StudentClassTile(
              session: next,
              isPast: false,
              onTap: () => goToStudentTab(context, StudentTabs.schedule),
            ),
          gap,
          if (portal.thisMonth case final fee?) ...[
            SectionHeader('This month',
                onSeeAll: () => goToStudentTab(context, StudentTabs.payment)),
            ThisMonthSummaryCard(
              fee: fee,
              onTap: () => goToStudentTab(context, StudentTabs.payment),
            ),
            gap,
          ],
          SectionHeader('Latest progress note',
              onSeeAll: () => goToStudentTab(context, StudentTabs.progress)),
          if (latest == null)
            const EmptyState(
              compact: true,
              icon: Icons.edit_note,
              title: 'No progress notes yet',
            )
          else
            ProgressNoteCard(entry: latest, isLast: true),
        ];
      },
    );
  }
}
