import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/initials_avatar.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../models/attendance.dart';
import '../../../models/class_session.dart';
import '../../../models/enums.dart';
import '../attendance/attendance_provider.dart';
import '../students/students_provider.dart';

/// One class: time, type, title, place and student avatars.
/// Used on the Home tab and the Schedule tab.
class ClassCard extends StatelessWidget {
  const ClassCard({
    super.key,
    required this.session,
    this.onTap,
    this.onAttendance,
  });

  final ClassSession session;
  final VoidCallback? onTap;

  /// Opens the attendance screen (FR-08). Hidden for cancelled classes.
  final VoidCallback? onAttendance;

  @override
  Widget build(BuildContext context) {
    final students = context.watch<StudentsProvider>();
    final initials = [
      for (final id in session.studentIds) students.byId(id)?.initials,
    ].whereType<String>().toList();
    final text = Theme.of(context).textTheme;
    final isGroup = session.type == ClassType.group;
    final cancelled = session.isCancelled;
    final summary = context.watch<AttendanceProvider>().summaryFor(session.id);

    final chip = cancelled
        ? const StatusChip(
            label: 'Cancelled',
            tone: StatusTone.error,
            icon: Icons.event_busy_outlined,
          )
        : StatusChip(
            label: session.type.label,
            tone: isGroup ? StatusTone.mint : StatusTone.neutral,
            icon: isGroup ? Icons.groups_outlined : Icons.person_outline,
          );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Opacity(
          opacity: cancelled ? 0.6 : 1,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        timeRange(session.start, session.end),
                        style: text.labelLarge?.copyWith(
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                    chip,
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  session.title,
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.textDark,
                    decoration: cancelled ? TextDecoration.lineThrough : null,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Icon(
                      Icons.place_outlined,
                      size: 16,
                      color: AppColors.textMuted,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        session.location,
                        style: text.bodySmall?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                    AvatarStack(initials: initials, size: 28),
                  ],
                ),
                if (session.hasConflict && !cancelled) ...[
                  const SizedBox(height: 8),
                  const StatusChip(
                    label: 'Saved with a time clash',
                    tone: StatusTone.warning,
                    icon: Icons.warning_amber_rounded,
                  ),
                ],
                if (!cancelled && (summary != null || onAttendance != null))
                  _AttendanceRow(summary: summary, onPressed: onAttendance),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Attendance taken" (or absent count) plus the Attendance button.
class _AttendanceRow extends StatelessWidget {
  const _AttendanceRow({required this.summary, required this.onPressed});

  final AttendanceSummary? summary;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final Widget status = s == null
        ? const SizedBox.shrink()
        : s.needsFollowUp
        ? StatusChip(
            label: '${s.absent} absent · follow up',
            tone: StatusTone.warning,
            icon: Icons.flag_outlined,
          )
        : const StatusChip(
            label: 'Attendance taken',
            icon: Icons.check_circle_outline,
          );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(
            child: Align(alignment: Alignment.centerLeft, child: status),
          ),
          if (onPressed != null)
            TextButton.icon(
              onPressed: onPressed,
              icon: const Icon(Icons.fact_check_outlined, size: 20),
              label: Text(s == null ? 'Attendance' : 'Edit attendance'),
            ),
        ],
      ),
    );
  }
}
