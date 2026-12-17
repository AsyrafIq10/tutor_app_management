import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/initials_avatar.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../models/attendance.dart';
import '../../../models/class_session.dart';
import '../../../models/student.dart';
import '../schedule/schedule_provider.dart';
import '../students/students_provider.dart';
import 'attendance_provider.dart';

/// FR-08: mark Present / Late / Absent for each student of a class.
/// A new list starts with everyone Present, so a normal class needs only
/// two taps: "Attendance" on the card, then "Save" (TC-NF-04).
class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key, required this.classId});

  final String classId;

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  ClassSession? _session;
  final Map<String, AttendanceStatus> _marks = {};
  bool _isNew = true;
  bool _loading = true;
  bool _notFound = false;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    final schedule = context.read<ScheduleProvider>();
    final attendance = context.read<AttendanceProvider>();
    final students = context.read<StudentsProvider>();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        schedule.findById(widget.classId),
        attendance.loadForClass(widget.classId),
        students.ensureLoaded(),
      ]);
      if (!mounted) return;
      final session = results[0] as ClassSession?;
      final records = results[1] as List<AttendanceRecord>;
      setState(() {
        _loading = false;
        if (session == null) {
          _notFound = true;
          return;
        }
        _session = session;
        _isNew = records.isEmpty;
        final saved = {for (final r in records) r.studentId: r.status};
        _marks
          ..clear()
          ..addAll({
            for (final id in session.studentIds)
              id: saved[id] ?? AttendanceStatus.present,
          });
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load attendance. Please try again.';
      });
    }
  }

  Future<void> _save() async {
    final attendance = context.read<AttendanceProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    setState(() => _saving = true);
    try {
      await attendance.save(widget.classId, Map.of(_marks));
      if (!mounted) return;
      router.pop();
      final absent =
          _marks.values.where((s) => s == AttendanceStatus.absent).length;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(absent == 0
              ? 'Attendance saved'
              : 'Attendance saved. $absent absent to follow up'),
        ));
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
    final appBar = AppBar(title: const Text('Attendance'));

    if (_loading) {
      return Scaffold(
        appBar: appBar,
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return Scaffold(
        appBar: appBar,
        body: EmptyState(
          icon: Icons.cloud_off_outlined,
          title: _error!,
          actionLabel: 'Try again',
          onAction: _load,
        ),
      );
    }
    final session = _session;
    if (_notFound || session == null) {
      return Scaffold(
        appBar: appBar,
        body: const EmptyState(
          icon: Icons.event_busy_outlined,
          title: 'Class not found',
          message: 'This class may have been removed.',
        ),
      );
    }

    final students = context.watch<StudentsProvider>();
    final rows = <(String, Student?)>[
      for (final id in session.studentIds) (id, students.byId(id)),
    ];
    final summary = AttendanceSummary.of([
      for (final e in _marks.entries)
        AttendanceRecord(
          classId: session.id,
          studentId: e.key,
          status: e.value,
          markedAt: DateTime(0),
        ),
    ]);
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: appBar,
      body: rows.isEmpty
          ? const EmptyState(
              icon: Icons.group_off_outlined,
              title: 'No students in this class',
              message: 'Edit the class to add students first.',
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                Text(
                  session.title,
                  style: text.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textDark,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${shortDate(session.start)}, '
                  '${timeRange(session.start, session.end)}',
                  style: text.bodyMedium?.copyWith(color: AppColors.textMuted),
                ),
                const SizedBox(height: 12),
                if (session.isCancelled) ...[
                  const _Note(
                    icon: Icons.event_busy_outlined,
                    text: 'This class was cancelled.',
                  ),
                  const SizedBox(height: 12),
                ] else if (_isNew) ...[
                  const _Note(
                    icon: Icons.info_outline,
                    text: 'Everyone starts as Present. '
                        'Change anyone who was late or absent, then save.',
                  ),
                  const SizedBox(height: 12),
                ],
                Text(
                  '${summary.present} present · ${summary.late} late · '
                  '${summary.absent} absent',
                  style: text.labelLarge?.copyWith(color: AppColors.primary),
                ),
                const SizedBox(height: 8),
                for (final (id, student) in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _StudentRow(
                      name: student?.name ?? 'Unknown student',
                      initials: student?.initials ?? '?',
                      inactive: student != null && !student.isActive,
                      status: _marks[id] ?? AttendanceStatus.present,
                      enabled: !_saving,
                      onChanged: (status) =>
                          setState(() => _marks[id] = status),
                    ),
                  ),
              ],
            ),
      bottomNavigationBar: rows.isEmpty
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : Text(_isNew ? 'Save attendance' : 'Update attendance'),
              ),
            ),
    );
  }
}

class _StudentRow extends StatelessWidget {
  const _StudentRow({
    required this.name,
    required this.initials,
    required this.inactive,
    required this.status,
    required this.enabled,
    required this.onChanged,
  });

  final String name;
  final String initials;
  final bool inactive;
  final AttendanceStatus status;
  final bool enabled;
  final ValueChanged<AttendanceStatus> onChanged;

  static const _icons = {
    AttendanceStatus.present: Icons.check_circle_outline,
    AttendanceStatus.late: Icons.schedule,
    AttendanceStatus.absent: Icons.cancel_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final absent = status == AttendanceStatus.absent;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                InitialsAvatar(initials: initials, size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    inactive ? '$name (inactive)' : name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textDark,
                    ),
                  ),
                ),
                if (absent)
                  const StatusChip(
                    label: 'Follow up',
                    tone: StatusTone.warning,
                    icon: Icons.flag_outlined,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            SegmentedButton<AttendanceStatus>(
              showSelectedIcon: false,
              segments: [
                for (final s in [
                  AttendanceStatus.present,
                  AttendanceStatus.late,
                  AttendanceStatus.absent,
                ])
                  ButtonSegment(
                    value: s,
                    label: Text(s.label),
                    icon: Icon(_icons[s]),
                  ),
              ],
              selected: {status},
              onSelectionChanged:
                  enabled ? (set) => onChanged(set.first) : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.mintSoft,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(icon, color: AppColors.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(text)),
          ],
        ),
      );
}
