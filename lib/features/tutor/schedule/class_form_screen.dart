import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../models/class_session.dart';
import '../../../models/enums.dart';
import '../../../models/student.dart';
import '../students/students_provider.dart';
import 'schedule_provider.dart';

/// FR-06 / FR-07: add a class ([classId] null) or edit one.
/// Each class is a single date; there are no repeating classes.
class ClassFormScreen extends StatefulWidget {
  const ClassFormScreen({super.key, this.classId, this.initialDate});

  final String? classId;

  /// Date for a new class (the day selected on the Schedule tab).
  final DateTime? initialDate;

  bool get isEdit => classId != null;

  @override
  State<ClassFormScreen> createState() => _ClassFormScreenState();
}

class _ClassFormScreenState extends State<ClassFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _location = TextEditingController();

  late DateTime _date;
  TimeOfDay _start = const TimeOfDay(hour: 10, minute: 0);
  TimeOfDay _end = const TimeOfDay(hour: 11, minute: 0);
  ClassType _type = ClassType.group;
  final Set<String> _studentIds = {};

  ClassSession? _original;
  bool _loadingOriginal = false;
  bool _notFound = false;
  bool _saving = false;
  bool _submitted = false;

  @override
  void initState() {
    super.initState();
    _date = ScheduleProvider.dateOnly(widget.initialDate ?? DateTime.now());
    Future.microtask(context.read<StudentsProvider>().ensureLoaded);
    if (widget.isEdit) {
      _loadingOriginal = true;
      Future.microtask(_loadOriginal);
    }
  }

  Future<void> _loadOriginal() async {
    final session = await context.read<ScheduleProvider>().findById(
      widget.classId!,
    );
    if (!mounted) return;
    setState(() {
      _loadingOriginal = false;
      if (session == null) {
        _notFound = true;
        return;
      }
      _original = session;
      _title.text = session.title;
      _location.text = session.location;
      _date = ScheduleProvider.dateOnly(session.start);
      _start = TimeOfDay.fromDateTime(session.start);
      _end = TimeOfDay.fromDateTime(session.end);
      _type = session.type;
      _studentIds.addAll(session.studentIds);
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    super.dispose();
  }

  DateTime _at(TimeOfDay t) =>
      DateTime(_date.year, _date.month, _date.day, t.hour, t.minute);

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2, 12, 31),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _pickTime({required bool start}) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: start ? _start : _end,
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        // Keep the same class length when the start time moves.
        final length = _at(_end).difference(_at(_start));
        _start = picked;
        if (length > Duration.zero) {
          final newEnd = _at(_start).add(length);
          if (newEnd.day == _date.day) _end = TimeOfDay.fromDateTime(newEnd);
        }
      } else {
        _end = picked;
      }
    });
  }

  ClassSession _draft() => ClassSession(
    id: _original?.id ?? '',
    title: _title.text.trim(),
    start: _at(_start),
    end: _at(_end),
    type: _type,
    location: _location.text.trim(),
    studentIds: _studentIds.toList(),
    isCancelled: _original?.isCancelled ?? false,
  );

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() => _submitted = true);
    if (!_formKey.currentState!.validate()) return;

    final schedule = context.read<ScheduleProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final draft = _draft();

    setState(() => _saving = true);
    try {
      // FR-07: warn about a clash, but let the tutor decide.
      final clashes = await schedule.clashesFor(draft);
      if (!mounted) return;
      if (clashes.isNotEmpty) {
        setState(() => _saving = false);
        final saveAnyway = await _confirmClash(clashes);
        if (!mounted || saveAnyway != true) return;
        setState(() => _saving = true);
      }

      await schedule.save(draft, conflictIds: [for (final c in clashes) c.id]);
      if (!mounted) return;
      router.pop();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(widget.isEdit ? 'Class updated' : 'Class added'),
          ),
        );
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save. Please try again.')),
      );
    }
  }

  Future<bool?> _confirmClash(List<ClassSession> clashes) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded, color: AppColors.warning),
        title: const Text('Time clash'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('This class overlaps with:'),
            const SizedBox(height: 8),
            for (final c in clashes)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '• ${c.title} (${timeRange(c.start, c.end)})',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Change time'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save anyway'),
          ),
        ],
      ),
    );
  }

  Future<void> _cancelClass() async {
    final original = _original;
    if (original == null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel this class?'),
        content: const Text(
          'The class stays in the schedule as cancelled. '
          'No reminder will be sent for it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep class'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 40),
              backgroundColor: AppColors.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancel class'),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true) return;

    final schedule = context.read<ScheduleProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    setState(() => _saving = true);
    try {
      await schedule.cancel(original);
      if (!mounted) return;
      router.pop();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Class cancelled')));
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not cancel. Please try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.isEdit ? 'Edit class' : 'Add class';

    if (_loadingOriginal) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_notFound) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: const EmptyState(
          icon: Icons.event_busy_outlined,
          title: 'Class not found',
          message: 'This class may have been removed.',
        ),
      );
    }

    final cancelled = _original?.isCancelled ?? false;
    const gap = SizedBox(height: 16);

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (widget.isEdit && !cancelled)
            IconButton(
              tooltip: 'Cancel class',
              onPressed: _saving ? null : _cancelClass,
              icon: const Icon(Icons.event_busy_outlined),
            ),
        ],
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          autovalidateMode: _submitted
              ? AutovalidateMode.always
              : AutovalidateMode.disabled,
          // A Column (not a lazy ListView) keeps every field built, so
          // fields scrolled off screen are still validated on save.
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (cancelled) ...[
                  const _Banner('This class is cancelled.'),
                  gap,
                ],
                TextFormField(
                  controller: _title,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Class title',
                    hintText: 'e.g. HSK 1 Group',
                  ),
                  validator: Validators.classTitle,
                ),
                gap,
                _PickerField(
                  label: 'Date',
                  value: longDate(_date),
                  icon: Icons.calendar_today_outlined,
                  onTap: _saving ? null : _pickDate,
                ),
                gap,
                FormField<void>(
                  validator: (_) =>
                      ClassSession.validateTimeRange(_at(_start), _at(_end)),
                  builder: (field) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _PickerField(
                              label: 'Start',
                              value: formatTime(_at(_start)),
                              icon: Icons.schedule,
                              onTap: _saving
                                  ? null
                                  : () async {
                                      await _pickTime(start: true);
                                      if (_submitted) field.validate();
                                    },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _PickerField(
                              label: 'End',
                              value: formatTime(_at(_end)),
                              icon: Icons.schedule,
                              hasError: field.hasError,
                              onTap: _saving
                                  ? null
                                  : () async {
                                      await _pickTime(start: false);
                                      if (_submitted) field.validate();
                                    },
                            ),
                          ),
                        ],
                      ),
                      if (field.hasError) _ErrorText(field.errorText!),
                    ],
                  ),
                ),
                gap,
                DropdownButtonFormField<ClassType>(
                  initialValue: _type,
                  decoration: const InputDecoration(labelText: 'Class type'),
                  items: [
                    for (final t in ClassType.values)
                      DropdownMenuItem(value: t, child: Text(t.label)),
                  ],
                  onChanged: _saving
                      ? null
                      : (v) => setState(() => _type = v ?? _type),
                ),
                gap,
                TextFormField(
                  controller: _location,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: 'Location',
                    hintText: 'e.g. Online (Zoom) or Home studio',
                  ),
                  validator: Validators.location,
                ),
                gap,
                _StudentPicker(
                  type: _type,
                  selected: _studentIds,
                  enabled: !_saving,
                  onChanged: (id, picked) => setState(() {
                    picked ? _studentIds.add(id) : _studentIds.remove(id);
                  }),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        )
                      : Text(widget.isEdit ? 'Save changes' : 'Save class'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Students to choose from: active ones (BR-10), plus any inactive student
/// already in the class so editing does not drop them silently.
class _StudentPicker extends StatelessWidget {
  const _StudentPicker({
    required this.type,
    required this.selected,
    required this.enabled,
    required this.onChanged,
  });

  final ClassType type;
  final Set<String> selected;
  final bool enabled;
  final void Function(String id, bool picked) onChanged;

  @override
  Widget build(BuildContext context) {
    final students = context.watch<StudentsProvider>();
    final text = Theme.of(context).textTheme;

    return FormField<void>(
      // Two or more students: check at once, also when the type changes.
      autovalidateMode: selected.length > 1
          ? AutovalidateMode.always
          : AutovalidateMode.onUserInteraction,
      validator: (_) =>
          ClassSession.validateStudents(type, selected, students.byId),
      builder: (field) {
        Widget body;
        if (!students.loaded) {
          body = const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator()),
          );
        } else {
          final options = <Student>[
            ...students.active,
            for (final id in selected)
              if (students.byId(id) case final s? when !s.isActive) s,
          ];
          body = options.isEmpty
              ? Text(
                  'Add a student first.',
                  style: text.bodyMedium?.copyWith(color: AppColors.textMuted),
                )
              : Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in options)
                      FilterChip(
                        label: Text(s.name),
                        selected: selected.contains(s.id),
                        onSelected: enabled
                            ? (picked) {
                                onChanged(s.id, picked);
                                field.didChange(null);
                              }
                            : null,
                      ),
                  ],
                );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Students (${selected.length} selected)',
              style: text.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: AppColors.textDark,
              ),
            ),
            const SizedBox(height: 8),
            body,
            if (field.hasError) _ErrorText(field.errorText!),
          ],
        );
      },
    );
  }
}

/// A read-only field that opens a picker when tapped.
class _PickerField extends StatelessWidget {
  const _PickerField({
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
    this.hasError = false,
  });

  final String label;
  final String value;
  final IconData icon;
  final VoidCallback? onTap;
  final bool hasError;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: Icon(icon),
          enabled: onTap != null,
          errorText: hasError ? '' : null,
          errorStyle: const TextStyle(height: 0, fontSize: 0),
        ),
        child: Text(value),
      ),
    );
  }
}

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6, left: 12),
    child: Text(
      message,
      style: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: AppColors.error),
    ),
  );
}

class _Banner extends StatelessWidget {
  const _Banner(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.warningSoft,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        const Icon(Icons.event_busy_outlined, color: AppColors.warning),
        const SizedBox(width: 8),
        Expanded(child: Text(message)),
      ],
    ),
  );
}
