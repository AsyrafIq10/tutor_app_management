import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/initials_avatar.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../models/enums.dart';
import '../../../models/student.dart';
import '../materials/materials_section.dart';
import '../payments/payment_history.dart';
import '../progress/progress_notes.dart';
import 'app_access_card.dart';
import 'students_provider.dart';

/// The four tabs of the student profile.
enum ProfileTab {
  info('Info'),
  progress('Progress'),
  payments('Payments'),
  materials('Materials');

  const ProfileTab(this.label);
  final String label;
}

/// Student profile: header card, then Info, Progress (FR-15), Payments
/// (FR-11) and Materials (FR-13) tabs.
class StudentProfileScreen extends StatefulWidget {
  const StudentProfileScreen({
    super.key,
    required this.studentId,
    this.initialTab = ProfileTab.info,
    this.pickFile = pickMaterialFile,
  });

  final String studentId;
  final ProfileTab initialTab;

  /// The file picker for Materials (tests pass a fake one).
  final Future<PickedFile?> Function() pickFile;

  @override
  State<StudentProfileScreen> createState() => _StudentProfileScreenState();
}

class _StudentProfileScreenState extends State<StudentProfileScreen> {
  late ProfileTab _tab = widget.initialTab;

  @override
  void initState() {
    super.initState();
    // Start loading after this build, not during it.
    Future.microtask(context.read<StudentsProvider>().ensureLoaded);
  }

  Future<void> _call(Student student) async {
    final digits = student.phone.replaceAll(RegExp(r'[^0-9+]'), '');
    final ok = digits.isNotEmpty &&
        await launchUrl(Uri(scheme: 'tel', path: digits))
            .catchError((_) => false);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the phone app')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final students = context.watch<StudentsProvider>();
    final student = students.byId(widget.studentId);

    if (student == null) {
      return Scaffold(
        appBar: AppBar(),
        body: !students.loaded && students.error == null
            ? const Center(child: CircularProgressIndicator())
            : const EmptyState(
                icon: Icons.person_off_outlined,
                title: 'Student not found',
                message: 'This student may have been removed.',
              ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Student profile'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'More',
            onSelected: (_) =>
                context.push(TutorRoutes.editStudent(student.id)),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'edit',
                child: ListTile(
                  leading: Icon(Icons.edit_outlined),
                  title: Text('Edit student'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _HeaderCard(student: student, onCall: () => _call(student)),
          const SizedBox(height: 16),
          _TabPills(
            selected: _tab,
            onSelected: (t) => setState(() => _tab = t),
          ),
          const SizedBox(height: 16),
          switch (_tab) {
            ProfileTab.info => _InfoTab(student: student),
            ProfileTab.progress => ProgressNotes(student: student),
            ProfileTab.payments =>
              PaymentHistory(student: student, showYearTotal: true),
            ProfileTab.materials =>
              MaterialsSection(student: student, pickFile: widget.pickFile),
          },
        ],
      ),
    );
  }
}

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({required this.student, required this.onCall});

  final Student student;
  final VoidCallback onCall;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final first = student.name.trim().split(RegExp(r'\s+')).first;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                InitialsAvatar(initials: student.initials, size: 64),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        student.name,
                        style: text.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.textDark,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          StatusChip(
                            label: student.isActive ? 'Active' : 'Inactive',
                            tone: student.isActive
                                ? StatusTone.mint
                                : StatusTone.neutral,
                          ),
                          _OutlineChip(
                            icon: student.classType == ClassType.oneToOne
                                ? Icons.person_outline
                                : Icons.groups_outlined,
                            label: student.classType.label,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            FilledButton.tonalIcon(
              onPressed: onCall,
              icon: const Icon(Icons.phone_outlined),
              label: Text('Call $first'),
            ),
          ],
        ),
      ),
    );
  }
}

class _OutlineChip extends StatelessWidget {
  const _OutlineChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.neutralSoft),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.textMuted),
          const SizedBox(width: 4),
          Text(label,
              style: const TextStyle(fontSize: 12, color: AppColors.textDark)),
        ],
      ),
    );
  }
}

/// The pill tab bar: Info · Progress · Payments · Materials.
class _TabPills extends StatelessWidget {
  const _TabPills({required this.selected, required this.onSelected});

  final ProfileTab selected;
  final ValueChanged<ProfileTab> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppColors.neutralSoft),
      ),
      child: Row(
        children: [
          for (final t in ProfileTab.values)
            Expanded(
              child: Semantics(
                selected: t == selected,
                button: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(24),
                  onTap: () => onSelected(t),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    // At least 48 dp high, so it is easy to tap (D-05).
                    constraints: const BoxConstraints(minHeight: 48),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: t == selected ? AppColors.mint : null,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (t == selected) ...[
                            const Icon(Icons.check,
                                size: 16, color: AppColors.textDark),
                            const SizedBox(width: 4),
                          ],
                          Text(
                            t.label,
                            style: TextStyle(
                              color: AppColors.textDark,
                              fontWeight: t == selected
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _InfoTab extends StatelessWidget {
  const _InfoTab({required this.student});
  final Student student;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final rows = <(String, String)>[
      ('Contact number', student.phone),
      if (student.email.trim().isNotEmpty) ('Email', student.email),
      ('Age group', student.ageGroup.label),
      ('Level', student.level),
      ('Class type', student.classType.label),
      ('Joined', DateFormat('d MMM yyyy', 'en_US').format(student.createdAt)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Row(
                      children: [
                        Text(rows[i].$1,
                            style: text.bodyMedium
                                ?.copyWith(color: AppColors.textMuted)),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Text(
                            rows[i].$2,
                            textAlign: TextAlign.right,
                            style: text.bodyMedium?.copyWith(
                              color: AppColors.textDark,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (student.notes.trim().isNotEmpty) ...[
          const SizedBox(height: 20),
          Text('Notes',
              style: text.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700, color: AppColors.textDark)),
          const SizedBox(height: 8),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(student.notes,
                  style:
                      text.bodyMedium?.copyWith(color: AppColors.textMuted)),
            ),
          ),
        ],
        const SizedBox(height: 20),
        AppAccessCard(student: student),
      ],
    );
  }
}
