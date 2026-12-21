import 'package:flutter/material.dart';

import '../../core/widgets/empty_state.dart';
import 'student_widgets.dart';

/// Student Schedule tab: upcoming classes, then past classes with their
/// attendance (FR-08, read-only).
class StudentScheduleScreen extends StatelessWidget {
  const StudentScheduleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return StudentPage(
      title: 'My schedule',
      children: (context, portal) => [
        const SectionHeader('Upcoming classes'),
        if (portal.upcoming.isEmpty)
          const EmptyState(
            compact: true,
            icon: Icons.event_available_outlined,
            title: 'No upcoming classes',
          )
        else
          for (final c in portal.upcoming)
            StudentClassTile(session: c, isPast: false),
        const SizedBox(height: 20),
        const SectionHeader('Attendance'),
        if (portal.past.isEmpty)
          const EmptyState(
            compact: true,
            icon: Icons.fact_check_outlined,
            title: 'No past classes yet',
          )
        else ...[
          AttendanceSummaryRow(summary: portal.attendanceSummary),
          const SizedBox(height: 8),
          for (final c in portal.past)
            StudentClassTile(
              session: c,
              isPast: true,
              attendance: portal.attendanceFor(c.id),
            ),
        ],
      ],
    );
  }
}
