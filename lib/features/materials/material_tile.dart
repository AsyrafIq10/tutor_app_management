import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../models/study_material.dart';

/// One material row: icon, title, "PDF · 1.2 MB · Shared 12 Oct" and ›.
class MaterialTile extends StatelessWidget {
  const MaterialTile({
    super.key,
    required this.material,
    required this.onTap,
    this.onDelete,
    this.isDownloaded = false,
    this.trailing,
  });

  final StudyMaterial material;
  final VoidCallback onTap;

  /// Tutor only: long-press or ⋮ to delete.
  final VoidCallback? onDelete;

  /// Student only: shows the "Downloaded" label.
  final bool isDownloaded;

  /// Replaces the › (student: download button or menu).
  final Widget? trailing;

  static IconData iconFor(MaterialKind kind) => switch (kind) {
        MaterialKind.pdf => Icons.description_outlined,
        MaterialKind.image => Icons.image_outlined,
        MaterialKind.audio => Icons.headphones_outlined,
        MaterialKind.youtube => Icons.smart_display_outlined,
      };

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: onTap,
        onLongPress: onDelete,
        contentPadding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: AppColors.mintSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(iconFor(material.kind), color: AppColors.primary),
        ),
        title: Text(
          material.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: AppColors.textDark,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              material.subtitle,
              style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
            if (isDownloaded)
              const Row(
                children: [
                  Icon(Icons.offline_pin, size: 14, color: AppColors.primary),
                  SizedBox(width: 4),
                  Text(
                    'Downloaded',
                    style: TextStyle(
                      color: AppColors.primary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
          ],
        ),
        trailing: trailing ?? (onDelete == null
            ? const Icon(Icons.chevron_right, color: AppColors.textMuted)
            : PopupMenuButton<String>(
                tooltip: 'More',
                onSelected: (_) => onDelete!(),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              )),
      ),
    );
  }
}
