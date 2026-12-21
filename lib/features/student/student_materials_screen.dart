import 'package:flutter/material.dart';

import '../../core/widgets/empty_state.dart';
import '../materials/material_tile.dart';
import '../materials/material_viewer.dart';
import 'student_widgets.dart';

/// Student Materials tab (FR-14): only the materials shared with this
/// student, newest first. Tap to open inside the app. Read-only.
class StudentMaterialsScreen extends StatelessWidget {
  const StudentMaterialsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return StudentPage(
      title: 'Materials',
      children: (context, portal) => [
        if (portal.materials.isEmpty)
          const EmptyState(
            icon: Icons.folder_open_outlined,
            title: 'No materials yet',
            message: 'Notes, worksheets, audio and videos from your tutor '
                'will show here.',
          )
        else
          for (final m in portal.materials)
            MaterialTile(
              material: m,
              onTap: () => MaterialViewerScreen.open(context, m),
            ),
      ],
    );
  }
}
