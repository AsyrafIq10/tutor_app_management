import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../models/payment.dart';
import '../../../models/student.dart';
import '../students/students_provider.dart';
import 'payments_provider.dart';

/// FR-10: record a payment ([paymentId] null) or edit / delete one.
/// Deposit OFF pays the whole remaining fee; Deposit ON is a part payment
/// and the rest stays owed.
class PaymentFormScreen extends StatefulWidget {
  const PaymentFormScreen({
    super.key,
    this.paymentId,
    this.studentId,
    this.month,
  });

  final String? paymentId;

  /// Pre-selected student and fee month for a new payment.
  final String? studentId;
  final FeeMonth? month;

  bool get isEdit => paymentId != null;

  @override
  State<PaymentFormScreen> createState() => _PaymentFormScreenState();
}

class _PaymentFormScreenState extends State<PaymentFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _note = TextEditingController();

  Student? _student;
  FeeMonth? _month;
  MonthFee? _fee;
  bool _isDeposit = false;
  late DateTime _paidOn;
  PaymentMethod? _method;
  String? _receiptPath;

  Payment? _original;
  bool _loading = true;
  bool _notFound = false;
  bool _loadingFee = false;
  bool _saving = false;
  bool _submitted = false;
  int _feeRequest = 0;

  PaymentsProvider get _payments => context.read<PaymentsProvider>();

  @override
  void initState() {
    super.initState();
    final today = context.read<PaymentsProvider>().today;
    _paidOn = DateTime(today.year, today.month, today.day);
    Future.microtask(_init);
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final students = context.read<StudentsProvider>();
    await students.ensureLoaded();
    if (!mounted) return;

    if (widget.isEdit) {
      final payment = await _payments.findById(widget.paymentId!);
      final student = payment == null ? null : students.byId(payment.studentId);
      if (!mounted) return;
      if (payment == null || student == null) {
        setState(() {
          _loading = false;
          _notFound = true;
        });
        return;
      }
      _original = payment;
      _student = student;
      _month = FeeMonth(payment.year, payment.month);
      _isDeposit = payment.isDeposit;
      _paidOn = payment.paidOn;
      _method = payment.method;
      _receiptPath = payment.receiptPath;
      _note.text = payment.note;
      _amount.text = _plain(payment.amount);
    } else {
      final id = widget.studentId;
      final student = id == null ? null : students.byId(id);
      if (student != null && student.isActive) {
        _student = student;
        _month = _defaultMonth(student);
      }
    }
    setState(() => _loading = false);
    await _loadFee();
  }

  /// The month from the link if it can be paid, else this month.
  FeeMonth _defaultMonth(Student student) {
    final months = FeeMonth.payableFor(student, _payments.today);
    final wanted = widget.month ?? FeeMonth.of(_payments.today);
    if (months.contains(wanted)) return wanted;
    return months.contains(FeeMonth.of(_payments.today))
        ? FeeMonth.of(_payments.today)
        : months.last;
  }

  Future<void> _loadFee() async {
    final student = _student;
    final month = _month;
    if (student == null || month == null) {
      setState(() => _fee = null);
      return;
    }
    final request = ++_feeRequest;
    setState(() => _loadingFee = true);
    try {
      final fee = await _payments.feeFor(student, month);
      if (!mounted || request != _feeRequest) return;
      setState(() {
        _fee = fee;
        _loadingFee = false;
        if (!_isDeposit) _amount.text = _plain(_remaining);
      });
    } catch (_) {
      if (!mounted || request != _feeRequest) return;
      setState(() => _loadingFee = false);
    }
  }

  /// What is still owed, leaving out the payment being edited.
  double get _remaining {
    final fee = _fee;
    if (fee == null) return 0;
    final original = _original;
    return original == null ? fee.remaining : fee.remainingWithout(original);
  }

  bool get _alreadyPaid =>
      _fee != null && !_loadingFee && _remaining <= 0 && !widget.isEdit;

  static String _plain(double v) => v.toStringAsFixed(2);

  void _setDeposit(bool value) {
    setState(() {
      _isDeposit = value;
      // Deposit OFF pays the whole remaining fee. Deposit ON: the tutor
      // types the part amount.
      _amount.text = value ? '' : _plain(_remaining);
    });
  }

  String? _validateAmount(String? value) {
    final basic = Validators.paymentAmount(value);
    if (basic != null) return basic;
    if (_fee == null) return null;
    return Payment.validateAmount(
      amount: double.parse(value!.trim().replaceAll(',', '')),
      remaining: _remaining,
      isDeposit: _isDeposit,
      formatRm: formatRm,
    );
  }

  Future<void> _pickDate() async {
    final today = _payments.today;
    final picked = await showDatePicker(
      context: context,
      initialDate: _paidOn,
      firstDate: DateTime(2020),
      lastDate: DateTime(today.year, today.month, today.day),
      helpText: 'Date paid',
    );
    if (picked != null) setState(() => _paidOn = picked);
  }

  Future<void> _pickReceipt() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take photo'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose image'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        imageQuality: 70,
        maxWidth: 1600,
      );
      if (file != null && mounted) setState(() => _receiptPath = file.path);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the camera or photos.')),
      );
    }
  }

  Future<void> _save() async {
    setState(() => _submitted = true);
    final student = _student;
    final month = _month;
    if (!_formKey.currentState!.validate() ||
        student == null ||
        month == null ||
        _method == null) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final now = _payments.today;
    final draft = Payment(
      id: _original?.id ?? '',
      studentId: student.id,
      year: month.year,
      month: month.month,
      amount: double.parse(_amount.text.trim().replaceAll(',', '')),
      paidOn: _paidOn,
      recordedAt: _original?.recordedAt ?? now,
      method: _method!,
      isDeposit: _isDeposit,
      receiptPath: _receiptPath,
      note: _note.text.trim(),
    );

    setState(() => _saving = true);
    try {
      final (_, fee) = await _payments.save(draft, student);
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(_savedMessage(fee))));
      context.pop();
    } on PaymentException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      await _loadFee();
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save. Please try again.')),
      );
    }
  }

  String _savedMessage(MonthFee fee) {
    final month = monthYear(fee.dueDate);
    final verb = widget.isEdit ? 'updated' : 'saved';
    return switch (fee.status) {
      PaymentStatus.paid =>
        'Payment $verb. ${fee.student.name} is Paid for $month',
      PaymentStatus.deposit =>
        'Deposit $verb. ${formatRm(fee.remaining)} remaining for $month',
      _ => 'Payment $verb. ${formatRm(fee.remaining)} still owed for $month',
    };
  }

  Future<void> _delete() async {
    final original = _original!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete payment?'),
        content: Text(
          'This removes the ${formatRm(original.amount)} payment for '
          '${monthYear(DateTime(original.year, original.month))}. '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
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
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      await _payments.delete(original);
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Payment deleted')));
      context.pop();
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not delete. Please try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.isEdit ? 'Edit payment' : 'Record payment';
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_notFound) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: const EmptyState(
          icon: Icons.search_off,
          title: 'Payment not found',
          message: 'It may have been deleted.',
        ),
      );
    }

    final students = context.watch<StudentsProvider>().active;
    const gap = SizedBox(height: 16);
    final locked = widget.isEdit || _saving;

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (widget.isEdit)
            IconButton(
              tooltip: 'Delete payment',
              onPressed: _saving ? null : _delete,
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: FilledButton(
            onPressed: _saving || _alreadyPaid ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                : Text(widget.isEdit ? 'Save changes' : 'Save'),
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        autovalidateMode:
            _submitted ? AutovalidateMode.always : AutovalidateMode.disabled,
        // A Column (not a lazy ListView) keeps every field built, so
        // fields scrolled off screen are still validated on save.
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                key: ValueKey('student-${_student?.id}'),
                initialValue: _student?.id,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Student'),
                hint: const Text('Choose a student'),
                items: [
                  for (final s in widget.isEdit ? [_student!] : students)
                    DropdownMenuItem(value: s.id, child: Text(s.name)),
                ],
                validator: (v) => v == null ? 'Choose a student' : null,
                onChanged: locked
                    ? null
                    : (id) {
                        final s = students.firstWhere((s) => s.id == id);
                        setState(() {
                          _student = s;
                          _month = _defaultMonth(s);
                        });
                        _loadFee();
                      },
              ),
              gap,
              DropdownButtonFormField<FeeMonth>(
                key: ValueKey('month-${_student?.id}-$_month'),
                initialValue: _month,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Month'),
                hint: const Text('Choose a student first'),
                items: [
                  if (_student != null)
                    for (final m in widget.isEdit
                        ? [_month!]
                        : FeeMonth.payableFor(_student!, _payments.today)
                            .reversed)
                      DropdownMenuItem(
                        value: m,
                        child: Text(monthYear(m.firstDay)),
                      ),
                ],
                validator: (v) => v == null ? 'Choose a month' : null,
                onChanged: locked || _student == null
                    ? null
                    : (m) {
                        setState(() => _month = m);
                        _loadFee();
                      },
              ),
              if (_fee != null) ...[
                const SizedBox(height: 8),
                _FeeSummary(
                  fee: _fee!,
                  remaining: _remaining,
                  loading: _loadingFee,
                ),
              ],
              if (_alreadyPaid) ...[
                gap,
                _Banner(
                  'Already paid. ${_student!.name} has paid the full fee for '
                  '${monthYear(_month!.firstDay)}.',
                ),
              ],
              gap,
              TextFormField(
                controller: _amount,
                readOnly: !_isDeposit,
                enabled: !_saving && !_alreadyPaid,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Amount (RM)',
                  helperText: _isDeposit
                      ? 'Type the deposit amount'
                      : 'Full remaining fee',
                  suffixIcon: const Icon(Icons.attach_money_outlined),
                ),
                validator: _validateAmount,
              ),
              gap,
              Card(
                margin: EdgeInsets.zero,
                child: SwitchListTile(
                  title: const Text('Deposit'),
                  subtitle: const Text(
                      'Part payment. The rest stays owed until paid.'),
                  value: _isDeposit,
                  onChanged:
                      _saving || _alreadyPaid ? null : (v) => _setDeposit(v),
                ),
              ),
              gap,
              _PickerField(
                label: 'Date paid',
                value: longDate(_paidOn),
                icon: Icons.calendar_today_outlined,
                onTap: _saving ? null : _pickDate,
              ),
              gap,
              const _Label('Method'),
              FormField<PaymentMethod>(
                validator: (_) =>
                    _method == null ? 'Choose cash or QR' : null,
                builder: (field) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<PaymentMethod>(
                        emptySelectionAllowed: true,
                        segments: [
                          for (final m in PaymentMethod.values)
                            ButtonSegment(value: m, label: Text(m.label)),
                        ],
                        selected: {?_method},
                        onSelectionChanged: _saving
                            ? null
                            : (s) {
                                setState(() =>
                                    _method = s.isEmpty ? _method : s.first);
                                field.didChange(_method);
                              },
                      ),
                    ),
                    if (field.hasError)
                      Padding(
                        padding: const EdgeInsets.only(left: 12, top: 6),
                        child: Text(
                          field.errorText!,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: AppColors.error),
                        ),
                      ),
                  ],
                ),
              ),
              gap,
              const _Label('Attach receipt (optional)'),
              _ReceiptPicker(
                path: _receiptPath,
                onPick: _saving ? null : _pickReceipt,
                onRemove: _saving
                    ? null
                    : () => setState(() => _receiptPath = null),
              ),
              gap,
              TextFormField(
                controller: _note,
                enabled: !_saving,
                maxLines: 3,
                maxLength: 200,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Note (optional)',
                  hintText: 'e.g. October group class fee',
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Fee RM 180 · Paid RM 100 · Remaining RM 80" under the month.
class _FeeSummary extends StatelessWidget {
  const _FeeSummary({
    required this.fee,
    required this.remaining,
    required this.loading,
  });

  final MonthFee fee;
  final double remaining;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: AppColors.textMuted);
    if (loading) return Text('Checking what is owed…', style: style);
    final paid = fee.fee - remaining;
    return Padding(
      padding: const EdgeInsets.only(left: 12),
      child: Text(
        'Fee ${formatRm(fee.fee)} · Paid ${formatRm(paid < 0 ? 0 : paid)} · '
        'Remaining ${formatRm(remaining)} · due ${shortDate(fee.dueDate)}',
        style: style,
      ),
    );
  }
}

class _ReceiptPicker extends StatelessWidget {
  const _ReceiptPicker({required this.path, this.onPick, this.onRemove});

  final String? path;
  final VoidCallback? onPick;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final file = path == null ? null : File(path!);
    return Material(
      color: AppColors.mintSoft,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPick,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              if (file != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.file(
                    file,
                    width: 48,
                    height: 48,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.receipt_long_outlined, size: 32),
                  ),
                )
              else
                const Icon(Icons.photo_camera_outlined,
                    color: AppColors.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      file == null ? 'Attach receipt' : 'Receipt attached',
                      style: text.titleSmall?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      file == null
                          ? 'Take photo or choose image'
                          : 'Tap to change',
                      style:
                          text.bodySmall?.copyWith(color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              if (file != null)
                IconButton(
                  tooltip: 'Remove receipt',
                  onPressed: onRemove,
                  icon: const Icon(Icons.close),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PickerField extends StatelessWidget {
  const _PickerField({
    required this.label,
    required this.value,
    required this.icon,
    this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: Icon(icon, color: AppColors.primary),
        ),
        child: Text(value),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(
          text,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: AppColors.textMuted,
              ),
        ),
      );
}

class _Banner extends StatelessWidget {
  const _Banner(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.mintSoft,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            const Icon(Icons.check_circle_outline, color: AppColors.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(text)),
          ],
        ),
      );
}
