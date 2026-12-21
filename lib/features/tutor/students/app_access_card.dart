import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/invite_repository.dart';
import '../../../models/invite.dart';
import '../../../models/student.dart';

/// FR-02 on the student profile: does the student have an app login,
/// and if not, make an invite code the tutor can send them.
class AppAccessCard extends StatefulWidget {
  const AppAccessCard({super.key, required this.student});

  final Student student;

  @override
  State<AppAccessCard> createState() => _AppAccessCardState();
}

class _AppAccessCardState extends State<AppAccessCard> {
  late Future<({bool hasLogin, Invite? invite})> _state;
  bool _busy = false;

  InviteRepository get _repo => context.read<InviteRepository>();

  @override
  void initState() {
    super.initState();
    _state = _load();
  }

  Future<({bool hasLogin, Invite? invite})> _load() async {
    final results = await Future.wait<Object?>([
      _repo.hasLogin(widget.student.id),
      _repo.activeFor(widget.student.id),
    ]);
    return (hasLogin: results[0]! as bool, invite: results[1] as Invite?);
  }

  void _reload() {
    setState(() {
      _state = _load();
    });
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(done)));
      _reload();
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save. Please try again.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _newCode({required bool replacing}) async {
    if (replacing) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Make a new code?'),
          content: const Text(
              'The current code will stop working. Send the new one instead.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('New code'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    await _run(() => _repo.create(widget.student), 'Invite code ready');
  }

  Future<void> _cancel(Invite invite) =>
      _run(() => _repo.cancel(invite.code), 'Invite code cancelled');

  Future<void> _copy(Invite invite) async {
    await Clipboard.setData(ClipboardData(text: inviteMessage(invite)));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
          content: Text('Message copied. Paste it in WhatsApp.')));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: FutureBuilder<({bool hasLogin, Invite? invite})>(
          future: _state,
          builder: (context, snap) {
            final title = Row(
              children: [
                const Icon(Icons.phone_android, color: AppColors.primary),
                const SizedBox(width: 8),
                Text('App access',
                    style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textDark)),
              ],
            );
            if (snap.connectionState != ConnectionState.done) {
              return Column(children: [
                title,
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: CircularProgressIndicator(),
                ),
              ]);
            }
            if (snap.hasError) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title,
                  const SizedBox(height: 8),
                  const Text('Could not check app access.'),
                  TextButton(onPressed: _reload, child: const Text('Try again')),
                ],
              );
            }
            final (:hasLogin, :invite) = snap.data!;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                title,
                const SizedBox(height: 8),
                if (hasLogin)
                  const _Line(
                    icon: Icons.check_circle,
                    color: AppColors.primary,
                    text: 'Has an app login.',
                  )
                else if (!widget.student.isActive)
                  const _Line(
                    icon: Icons.info_outline,
                    color: AppColors.textMuted,
                    text: 'Make the student active to invite them.',
                  )
                else if (invite == null) ...[
                  const _Line(
                    icon: Icons.info_outline,
                    color: AppColors.textMuted,
                    text: 'No app login yet. Send an invite code so they '
                        'can see their classes, attendance and payments.',
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed:
                        _busy ? null : () => _newCode(replacing: false),
                    icon: const Icon(Icons.send_outlined),
                    label: const Text('Invite to app'),
                  ),
                ] else
                  _InviteBox(
                    invite: invite,
                    busy: _busy,
                    onCopy: () => _copy(invite),
                    onNew: () => _newCode(replacing: true),
                    onCancel: () => _cancel(invite),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The text the tutor pastes into WhatsApp.
String inviteMessage(Invite invite) {
  final first = invite.studentName.trim().split(RegExp(r'\s+')).first;
  final until = DateFormat('d MMM yyyy', 'en_US').format(invite.expiresAt);
  return 'Hi $first! You can now use the TutorIQ app.\n'
      '1. Open TutorIQ and tap "New student? Use invite code".\n'
      '2. Enter this code: ${invite.code}\n'
      '3. Enter your email and choose a password.\n'
      'The code works once and expires on $until.';
}

class _InviteBox extends StatelessWidget {
  const _InviteBox({
    required this.invite,
    required this.busy,
    required this.onCopy,
    required this.onNew,
    required this.onCancel,
  });

  final Invite invite;
  final bool busy;
  final VoidCallback onCopy;
  final VoidCallback onNew;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            color: AppColors.mint,
            borderRadius: BorderRadius.circular(16),
          ),
          child: SelectableText(
            invite.code,
            textAlign: TextAlign.center,
            style: text.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
              color: AppColors.textDark,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Works once. Valid until '
          '${DateFormat('EEE, d MMM', 'en_US').format(invite.expiresAt)}.',
          textAlign: TextAlign.center,
          style: text.bodySmall?.copyWith(color: AppColors.textMuted),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: busy ? null : onCopy,
          icon: const Icon(Icons.copy),
          label: const Text('Copy message'),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: TextButton(
                onPressed: busy ? null : onNew,
                child: const Text('New code'),
              ),
            ),
            Expanded(
              child: TextButton(
                onPressed: busy ? null : onCancel,
                style: TextButton.styleFrom(foregroundColor: AppColors.error),
                child: const Text('Cancel code'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: AppColors.textDark)),
        ),
      ],
    );
  }
}
