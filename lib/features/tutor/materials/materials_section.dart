import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../data/material_repository.dart';
import '../../../models/student.dart';
import '../../../models/study_material.dart';
import '../../materials/material_tile.dart';
import '../../materials/material_viewer.dart';

/// A file the tutor picked: name, local path and size in bytes.
typedef PickedFile = ({String name, String path, int size});

/// Opens the phone's file picker for PDF, image and audio files.
/// Returns null when the tutor cancels.
Future<PickedFile?> pickMaterialFile() async {
  final file = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: StudyMaterial.allowedExtensions,
  );
  if (file == null) return null;
  var path = file.path;
  if (path == null) {
    // Some Android pickers give no file path: copy to the app's temp folder.
    final copy = File(
        '${Directory.systemTemp.path}/${DateTime.now().millisecondsSinceEpoch}_${file.name}');
    await copy.writeAsBytes(await file.readAsBytes());
    path = copy.path;
  }
  final size = file.lengthSync() ?? await file.length() ?? 0;
  return (name: file.name, path: path, size: size);
}

/// FR-13 on the student profile: this student's materials, with Upload
/// (file or YouTube link), open and delete.
class MaterialsSection extends StatefulWidget {
  const MaterialsSection({
    super.key,
    required this.student,
    this.pickFile = pickMaterialFile,
  });

  final Student student;

  /// The file picker (tests pass a fake one).
  final Future<PickedFile?> Function() pickFile;

  @override
  State<MaterialsSection> createState() => _MaterialsSectionState();
}

class _MaterialsSectionState extends State<MaterialsSection> {
  late Future<List<StudyMaterial>> _items = _load();

  MaterialRepository get _repo => context.read<MaterialRepository>();

  Future<List<StudyMaterial>> _load() =>
      _repo.fetchForStudent(widget.student.id);

  void _reload() {
    setState(() {
      _items = _load();
    });
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _add() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.upload_file, color: AppColors.primary),
              title: const Text('Upload a file'),
              subtitle: const Text('PDF, image or audio, up to 20 MB'),
              onTap: () => Navigator.pop(context, 'file'),
            ),
            ListTile(
              leading: const Icon(Icons.smart_display_outlined,
                  color: AppColors.primary),
              title: const Text('Add a YouTube link'),
              onTap: () => Navigator.pop(context, 'youtube'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'file') {
      await _uploadFile();
    } else {
      await _addYoutube();
    }
  }

  Future<void> _uploadFile() async {
    final PickedFile? file;
    try {
      file = await widget.pickFile();
    } catch (_) {
      _toast('Could not open the file. Please try again.');
      return;
    }
    if (file == null || !mounted) return;
    if (StudyMaterial.kindForFile(file.name) == null) {
      _toast('Choose a PDF, image or audio file.');
      return;
    }
    if (file.size > StudyMaterial.maxBytes) {
      _toast('This file is ${StudyMaterial.sizeLabel(file.size)}. '
          'The limit is 20 MB.');
      return;
    }
    final saved = await _sheet<StudyMaterial>(
        _UploadSheet(student: widget.student, file: file));
    if (saved != null && mounted) {
      _toast('Uploaded "${saved.title}"');
      _reload();
    }
  }

  Future<void> _addYoutube() async {
    final saved =
        await _sheet<StudyMaterial>(_YoutubeSheet(student: widget.student));
    if (saved != null && mounted) {
      _toast('Added "${saved.title}"');
      _reload();
    }
  }

  Future<T?> _sheet<T>(Widget child) => showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        isDismissible: false,
        builder: (_) => Provider.value(value: _repo, child: child),
      );

  Future<void> _delete(StudyMaterial m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete "${m.title}"?'),
        content: Text(
            '${widget.student.name} will no longer see it. This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _repo.delete(m);
      _toast('Material deleted');
      _reload();
    } catch (_) {
      _toast('Could not delete. Please try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Files',
                  style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textDark)),
            ),
            FilledButton.tonalIcon(
              style: AppTheme.compactPill,
              onPressed: _add,
              icon: const Icon(Icons.upload_outlined, size: 18),
              label: const Text('Upload'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        FutureBuilder<List<StudyMaterial>>(
          future: _items,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snap.hasError) {
              return EmptyState(
                compact: true,
                icon: Icons.cloud_off_outlined,
                title: 'Could not load materials',
                actionLabel: 'Try again',
                onAction: _reload,
              );
            }
            final items = snap.data!;
            if (items.isEmpty) {
              return const EmptyState(
                compact: true,
                icon: Icons.folder_open_outlined,
                title: 'No materials yet',
                message: 'Upload notes, worksheets, audio or a YouTube link.',
              );
            }
            return Column(
              children: [
                for (final m in items)
                  MaterialTile(
                    material: m,
                    onTap: () => MaterialViewerScreen.open(context, m),
                    onDelete: () => _delete(m),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Title + Upload with a progress bar. Pops with the saved material.
class _UploadSheet extends StatefulWidget {
  const _UploadSheet({required this.student, required this.file});

  final Student student;
  final PickedFile file;

  @override
  State<_UploadSheet> createState() => _UploadSheetState();
}

class _UploadSheetState extends State<_UploadSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _title = TextEditingController(text: _defaultTitle());
  double? _progress;
  String? _error;

  String _defaultTitle() {
    final name = widget.file.name;
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _upload() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _progress = 0;
      _error = null;
    });
    final navigator = Navigator.of(context);
    try {
      final saved = await context.read<MaterialRepository>().addFile(
            studentId: widget.student.id,
            title: _title.text.trim(),
            fileName: widget.file.name,
            filePath: widget.file.path,
            sizeBytes: widget.file.size,
            onProgress: (p) {
              if (mounted) setState(() => _progress = p);
            },
          );
      navigator.pop(saved);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _progress = null;
        _error = 'Upload failed. Check your internet and try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = _progress != null;
    final kind = StudyMaterial.kindForFile(widget.file.name)!;
    return _SheetFrame(
      formKey: _formKey,
      title: 'Upload for ${widget.student.name}',
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(MaterialTile.iconFor(kind), color: AppColors.primary),
          title: Text(widget.file.name,
              maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
              '${kind.label} · ${StudyMaterial.sizeLabel(widget.file.size)}'),
        ),
        TextFormField(
          controller: _title,
          enabled: !busy,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Title'),
          validator: Validators.materialTitle,
        ),
        if (busy) ...[
          const SizedBox(height: 16),
          LinearProgressIndicator(value: _progress),
          const SizedBox(height: 4),
          Text('Uploading… ${((_progress ?? 0) * 100).round()}%',
              style: const TextStyle(color: AppColors.textMuted)),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: AppColors.error)),
        ],
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: busy ? null : () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: busy ? null : _upload,
                child: const Text('Upload'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Title + YouTube link. Pops with the saved material.
class _YoutubeSheet extends StatefulWidget {
  const _YoutubeSheet({required this.student});
  final Student student;

  @override
  State<_YoutubeSheet> createState() => _YoutubeSheetState();
}

class _YoutubeSheetState extends State<_YoutubeSheet> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _url = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _url.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    try {
      final saved = await context.read<MaterialRepository>().addYoutube(
            studentId: widget.student.id,
            title: _title.text.trim(),
            url: _url.text.trim(),
          );
      navigator.pop(saved);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return _SheetFrame(
      formKey: _formKey,
      title: 'YouTube video for ${widget.student.name}',
      children: [
        TextFormField(
          controller: _title,
          enabled: !_saving,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'Title'),
          validator: Validators.materialTitle,
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _url,
          enabled: !_saving,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'YouTube link',
            hintText: 'https://youtu.be/...',
          ),
          validator: Validators.youtubeUrl,
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: AppColors.error)),
        ],
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _saving ? null : () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: const Text('Save'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({
    required this.formKey,
    required this.title,
    required this.children,
  });

  final GlobalKey<FormState> formKey;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Form(
        key: formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textDark)),
              const SizedBox(height: 12),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}
