import 'package:flutter/material.dart';

import '../../core/widgets/empty_state.dart';
import '../tutor/progress/progress_notes.dart';
import 'student_widgets.dart';

/// Student Progress tab (FR-16): the tutor's notes, newest lesson first.
/// Read-only.
class StudentProgressScreen extends StatelessWidget {
  const StudentProgressScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return StudentPage(
      title: 'My progress',
      children: (context, portal) => [
        if (portal.notes.isEmpty)
          const EmptyState(
            icon: Icons.edit_note,
            title: 'No progress notes yet',
            message: 'Your tutor\'s notes after lessons will show here.',
          )
        else
          for (var i = 0; i < portal.notes.length; i++)
            ProgressNoteCard(
                entry: portal.notes[i],
                isLast: i == portal.notes.length - 1),
      ],
    );
  }
}
