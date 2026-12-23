import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/empty_state.dart';
import '../attendance/attendance_provider.dart';
import '../students/students_provider.dart';
import 'class_card.dart';
import 'schedule_provider.dart';

/// FR-06: the Schedule tab. A week strip on top, the selected day's
/// classes below.
class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key});

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  @override
  void initState() {
    super.initState();
    // Start loading after this build, not during it.
    Future.microtask(context.read<ScheduleProvider>().ensureLoaded);
    Future.microtask(context.read<StudentsProvider>().ensureLoaded);
  }

  void _addClass(DateTime day) => context.push(TutorRoutes.addClassOn(day));

  @override
  Widget build(BuildContext context) {
    final schedule = context.watch<ScheduleProvider>();
    final day = schedule.selectedDay;
    final isToday = day == schedule.today;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Schedule'),
        actions: [
          if (!isToday)
            TextButton(
              onPressed: schedule.goToToday,
              child: const Text('Today'),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addClass(day),
        icon: const Icon(Icons.add),
        label: const Text('Add class'),
      ),
      body: Column(
        children: [
          _WeekStrip(schedule: schedule),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                isToday ? 'Today, ${shortDate(day)}' : longDate(day),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textDark,
                    ),
              ),
            ),
          ),
          Expanded(child: _buildList(schedule)),
        ],
      ),
    );
  }

  Widget _buildList(ScheduleProvider schedule) {
    if (!schedule.weekLoaded && schedule.error == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (schedule.error != null && !schedule.weekLoaded) {
      return EmptyState(
        icon: Icons.cloud_off_outlined,
        title: schedule.error!,
        actionLabel: 'Try again',
        onAction: schedule.load,
      );
    }
    final classes = schedule.classesOn(schedule.selectedDay);
    // Summaries for "Attendance taken" on the cards. Skips classes it
    // already asked for, so calling it on every build is cheap.
    final attendance = context.read<AttendanceProvider>();
    final ids = [for (final c in classes) c.id];
    Future.microtask(() => attendance.loadForClasses(ids));
    if (classes.isEmpty) {
      return EmptyState(
        icon: Icons.event_available_outlined,
        title: 'No classes on ${shortDate(schedule.selectedDay)}',
        message: 'Tap "Add class" to schedule one.',
        actionLabel: 'Add class',
        onAction: () => _addClass(schedule.selectedDay),
      );
    }
    return RefreshIndicator(
      onRefresh: schedule.load,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        itemCount: classes.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, i) => ClassCard(
          session: classes[i],
          onTap: () => context.push(TutorRoutes.editClass(classes[i].id)),
          onAttendance: () =>
              context.push(TutorRoutes.attendance(classes[i].id)),
        ),
      ),
    );
  }
}

class _WeekStrip extends StatelessWidget {
  const _WeekStrip({required this.schedule});

  final ScheduleProvider schedule;

  static const _dayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final days = schedule.weekDays;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Previous week',
                onPressed: schedule.previousWeek,
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  monthYear(schedule.selectedDay),
                  textAlign: TextAlign.center,
                  style: text.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.textDark,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Next week',
                onPressed: schedule.nextWeek,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          Row(
            children: [
              for (var i = 0; i < days.length; i++)
                Expanded(
                  child: _DayPill(
                    letter: _dayLetters[i],
                    day: days[i],
                    selected: days[i] == schedule.selectedDay,
                    isToday: days[i] == schedule.today,
                    hasClasses: schedule.hasClassesOn(days[i]),
                    onTap: () => schedule.selectDay(days[i]),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DayPill extends StatelessWidget {
  const _DayPill({
    required this.letter,
    required this.day,
    required this.selected,
    required this.isToday,
    required this.hasClasses,
    required this.onTap,
  });

  final String letter;
  final DateTime day;
  final bool selected;
  final bool isToday;
  final bool hasClasses;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final foreground = selected ? Colors.white : AppColors.textDark;
    return Semantics(
      button: true,
      selected: selected,
      label: '${longDate(day)}${hasClasses ? ', has classes' : ''}',
      excludeSemantics: true,
      // excludeSemantics also hides the InkWell's tap from TalkBack (D-07).
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Material(
          color: selected
              ? AppColors.primary
              : isToday
                  ? AppColors.mintSoft
                  : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            // Grows when the phone uses large text (D-06).
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    letter,
                    style: TextStyle(
                      fontSize: 12,
                      color: selected ? Colors.white70 : AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${day.day}',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: foreground,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: hasClasses
                          ? (selected ? Colors.white : AppColors.primary)
                          : Colors.transparent,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
