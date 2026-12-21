import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../data/progress_repository.dart';
import '../../../models/progress_entry.dart';
import '../../../models/student.dart';

/// FR-15: progress notes on the student profile, newest lesson first.
/// The tutor adds notes; notes cannot be edited or deleted afterwards.
/// With [readOnly] (the student's own view) there is no "Add note".
class ProgressNotes extends StatefulWidget {
  const ProgressNotes({
    super.key,
    required this.student,
    this.readOnly = false,
    this.clock,
  });

  final Student student;
  final bool readOnly;

  /// "Now" for tests; the real app uses the phone's clock.
  final DateTime Function()? clock;

  @override
  State<ProgressNotes> createState() => _ProgressNotesState();
}

class _ProgressNotesState extends State<ProgressNotes> {
  late Future<List<ProgressEntry>> _notes;

  ProgressRepository get _repo => context.read<ProgressRepository>();
  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _notes = _load();
  }

  Future<List<ProgressEntry>> _load() async {
    final all = await _repo.fetchForStudent(widget.student.id);
    // FR-16 timeline is oldest first; the profile shows the newest first.
    return ProgressEntry.timeline(all).reversed.toList();
  }

  void _reload() {
    // A block body: setState must not get the Future back.
    setState(() {
      _notes = _load();
    });
  }

  Future<void> _add() async {
    final saved = await showModalBottomSheet<ProgressEntry>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => Provider.value(
        value: _repo,
        child: _AddNoteSheet(student: widget.student, now: _now),
      ),
    );
    if (saved == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Progress entry saved')));
    _reload();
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
              child: Text(
                'Progress',
                style: text.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textDark,
                ),
              ),
            ),
            if (!widget.readOnly)
              FilledButton.tonalIcon(
                style: AppTheme.compactPill,
                onPressed: _add,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add entry'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<ProgressEntry>>(
          future: _notes,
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
                title: 'Could not load progress notes',
                actionLabel: 'Try again',
                onAction: _reload,
              );
            }
            final notes = snap.data!;
            if (notes.isEmpty) {
              return EmptyState(
                compact: true,
                icon: Icons.edit_note,
                title: 'No progress notes yet',
                message: widget.readOnly
                    ? 'Your tutor\'s notes after lessons will show here.'
                    : 'Add a note after each lesson to track progress.',
              );
            }
            return Column(
              children: [
                for (var i = 0; i < notes.length; i++)
                  ProgressNoteCard(
                      entry: notes[i], isLast: i == notes.length - 1),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// One progress note as a timeline item: dot and line on the left, then
/// the lesson date, optional title and note. Also used on the student tabs.
class ProgressNoteCard extends StatelessWidget {
  const ProgressNoteCard({super.key, required this.entry, this.isLast = false});

  final ProgressEntry entry;

  /// The last item has no line going down.
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 24,
            child: Column(
              children: [
                const SizedBox(height: 18),
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.card,
                    border: Border.all(color: AppColors.primary, width: 2),
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(width: 2, color: AppColors.mint),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      DateFormat('d MMM yyyy', 'en_US')
                          .format(entry.lessonDate),
                      style: text.labelMedium?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (entry.title.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        entry.title,
                        style: text.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.textDark,
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(entry.note,
                        style: text.bodyMedium
                            ?.copyWith(color: AppColors.textMuted)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bottom sheet: lesson date + note. Pops with the saved entry.
class _AddNoteSheet extends StatefulWidget {
  const _AddNoteSheet({required this.student, required this.now});

  final Student student;
  final DateTime Function() now;

  @override
  State<_AddNoteSheet> createState() => _AddNoteSheetState();
}

class _AddNoteSheetState extends State<_AddNoteSheet> {
  static const maxLength = 1000;

  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _note = TextEditingController();
  late DateTime _lessonDate;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final now = widget.now();
    _lessonDate = DateTime(now.year, now.month, now.day);
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = widget.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _lessonDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year, now.month, now.day),
      helpText: 'Lesson date',
    );
    if (picked != null) setState(() => _lessonDate = picked);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final saved = await context.read<ProgressRepository>().add(
            ProgressEntry(
              id: '',
              studentId: widget.student.id,
              lessonDate: _lessonDate,
              note: _note.text.trim(),
              title: _title.text.trim(),
              createdAt: widget.now(),
            ),
          );
      navigator.pop(saved);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save. Please try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      // Keep the sheet above the keyboard.
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Progress entry for ${widget.student.name}',
                style: text.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textDark,
                ),
              ),
              const SizedBox(height: 16),
              InkWell(
                onTap: _saving ? null : _pickDate,
                borderRadius: BorderRadius.circular(16),
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Lesson date',
                    suffixIcon: Icon(Icons.calendar_today_outlined,
                        color: AppColors.primary),
                  ),
                  child: Text(DateFormat('EEEE, d MMMM yyyy', 'en_US')
                      .format(_lessonDate)),
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _title,
                enabled: !_saving,
                maxLength: 60,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Title (optional)',
                  hintText: 'e.g. Tones & greetings',
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _note,
                enabled: !_saving,
                minLines: 4,
                maxLines: 8,
                maxLength: maxLength,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Note',
                  hintText: 'e.g. Tones much better. Practise page 12.',
                  alignLabelWithHint: true,
                ),
                validator: Validators.progressNote,
              ),
              Text(
                'Notes cannot be edited or deleted after saving.',
                style: text.bodySmall?.copyWith(color: AppColors.textMuted),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : const Text('Save entry'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
