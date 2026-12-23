import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/empty_state.dart';
import '../../models/study_material.dart';
import '../materials/downloads_provider.dart';
import '../materials/material_tile.dart';
import '../materials/material_viewer.dart';
import 'student_widgets.dart';

/// Student Materials tab (FR-14): only the materials shared with this
/// student, newest first. Tap to open inside the app. Files can be saved on
/// the phone and opened without internet (NFR-SUS-01). Read-only.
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
            _DownloadableTile(material: m),
      ],
    );
  }
}

/// A material with its download button, or the ⋮ menu once it is saved.
/// YouTube videos cannot be saved, so they have neither.
class _DownloadableTile extends StatelessWidget {
  const _DownloadableTile({required this.material});

  final StudyMaterial material;

  Future<void> _download(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await context.read<DownloadsProvider>().download(material);
    _show(
      messenger,
      switch (result) {
        DownloadResult.saved => 'Downloaded "${material.title}"',
        DownloadResult.offline =>
          'No internet connection. Connect to download this file.',
        DownloadResult.storageFull =>
          'Not enough storage. Free some space and try again.',
        DownloadResult.failed => 'Could not download. Please try again.',
      },
    );
  }

  Future<void> _remove(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await context.read<DownloadsProvider>().remove(material);
    _show(
      messenger,
      ok ? 'Download removed' : 'Could not remove. Please try again.',
    );
  }

  static void _show(ScaffoldMessengerState messenger, String message) {
    if (!messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final downloads = context.watch<DownloadsProvider>();
    final saved = material.isFile && downloads.isSaved(material);
    final Widget? trailing;
    if (!material.isFile) {
      trailing = null;
    } else if (downloads.isDownloading(material)) {
      trailing = const SizedBox(
        width: 48,
        height: 48,
        child: Padding(
          padding: EdgeInsets.all(14),
          child: CircularProgressIndicator(
            strokeWidth: 2,
            semanticsLabel: 'Downloading',
          ),
        ),
      );
    } else if (saved) {
      trailing = PopupMenuButton<String>(
        tooltip: 'More',
        onSelected: (_) => _remove(context),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'remove', child: Text('Remove download')),
        ],
      );
    } else {
      trailing = IconButton(
        tooltip: 'Download',
        icon: const Icon(Icons.download_outlined, color: AppColors.primary),
        onPressed: () => _download(context),
      );
    }
    return MaterialTile(
      material: material,
      isDownloaded: saved,
      trailing: trailing,
      onTap: () => MaterialViewerScreen.open(context, material),
    );
  }
}
