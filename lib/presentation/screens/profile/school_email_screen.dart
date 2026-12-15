import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../data/api_client.dart';
import '../../../data/models/identity.dart';
import '../../providers/identity_provider.dart';
import '../../widgets/contract/contract_parts.dart';
import '../../widgets/kit/kd_auth.dart';
import '../../widgets/kit/kd_button.dart';
import '../../widgets/kit/kd_card.dart';
import '../../widgets/kit/kd_layout.dart';
import '../../widgets/kit/kd_sheet.dart';
import '../../widgets/kit/kd_toast.dart';
import '../../widgets/kit/motion.dart';
import '../../widgets/kit/status_pill.dart';
import '../identity/region_education_screen.dart';

/// Shown on a talent's own profile when they are not (or no longer) a confirmed student.
const studentNote = "Add your school email to show clients you're a confirmed student.";
const studentAgainNote = 'Your student confirmation has run out. Confirm your school email again to keep the tag.';

String _date(DateTime? d) {
  if (d == null) return '';
  const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  final l = d.toLocal();
  return '${l.day} ${months[l.month - 1]} ${l.year}';
}

/// One line on where the confirmation stands, for the profile row that opens this screen.
String schoolEmailStatus(AboutYou? about) {
  final st = about?.schoolEmail;
  if (st == null) return 'Add your school email';
  if (!st.educationIsStudent) return 'Set your education to Student first';
  if (st.pending != null) return 'Waiting for your code';
  if (st.address != null && st.expired) return 'Run out · confirm again';
  if (about!.studentConfirmed) return 'Confirmed with your school email';
  return 'Not confirmed · add your school email';
}

/// "Confirm you're a student": education must be Student, then the school email, then the 6-digit code. The address
/// stays private (clients only ever see the tag). A confirmation lasts 12 months; after that it is confirmed again.
class SchoolEmailScreen extends ConsumerStatefulWidget {
  const SchoolEmailScreen({super.key});

  @override
  ConsumerState<SchoolEmailScreen> createState() => _SchoolEmailScreenState();
}

class _SchoolEmailScreenState extends ConsumerState<SchoolEmailScreen> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  String? _error;

  /// The talent chose to use a different address while one is confirmed or waiting for its code.
  bool _changing = false;
  bool _prefilled = false;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() work) async {
    setState(() => _error = null);
    try {
      await work();
    } on ApiException catch (e) {
      setState(() => _error = e.message);
      throw const ShownError();
    }
  }

  Future<void> _send([String? address]) async {
    final email = (address ?? _email.text).trim();
    if (!email.contains('@')) {
      setState(() => _error = 'Enter your school email address.');
      throw const ShownError();
    }
    await _run(() => ref.read(identityActionsProvider).sendSchoolEmailCode(email));
    if (!mounted) return;
    _code.clear();
    setState(() => _changing = false);
    KdToast.show(context, 'Code sent to $email');
  }

  Future<void> _confirm() async {
    if (!RegExp(r'^\d{6}$').hasMatch(_code.text.trim())) {
      setState(() => _error = 'Enter the 6-digit code from the email.');
      throw const ShownError();
    }
    await _run(() => ref.read(identityActionsProvider).confirmSchoolEmail(_code.text));
    if (!mounted) return;
    KdToast.show(context, "You're a confirmed student");
  }

  void _remove() {
    showKdSheet(
      context,
      builder: (sheet) => KdSheetBody(
        title: 'Remove your school email?',
        lead: 'The Confirmed student tag leaves your profile at once. You can add a school email again later with a new code.',
        children: [
          const SizedBox(height: 16),
          KdButton(
            label: 'Remove',
            busyLabel: 'Removing',
            variant: KdButtonVariant.danger,
            onPressed: () async {
              try {
                await ref.read(identityActionsProvider).removeSchoolEmail();
              } on ApiException catch (e) {
                if (sheet.mounted) KdToast.show(sheet, e.message, kind: ToastKind.error);
                throw const ShownError();
              }
              if (sheet.mounted) Navigator.of(sheet).pop();
              if (mounted) KdToast.show(context, 'School email removed');
            },
          ),
          const SizedBox(height: 8),
          KdButton.secondary(label: 'Keep it', onPressed: () => Navigator.of(sheet).pop()),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final about = ref.watch(aboutYouProvider);
    return Scaffold(
      body: about.when(
        loading: () => ListView(padding: const EdgeInsets.all(AppDimensions.gutter), children: const [SizedBox(height: 40), Skeleton(height: 26, width: 220, radius: 8), SizedBox(height: 20), SkeletonCard()]),
        error: (_, _) => Center(child: ErrorState(message: "Couldn't load this. Check your connection and try again.", onRetry: () async => ref.invalidate(aboutYouProvider))),
        data: (data) {
          final st = data.schoolEmail ?? const SchoolEmailState();
          if (!_prefilled && st.address != null && st.expired) {
            _prefilled = true;
            _email.text = st.address!;
          }
          return ListView(
            padding: EdgeInsets.fromLTRB(AppDimensions.gutter, MediaQuery.paddingOf(context).top + 8, AppDimensions.gutter, 40),
            children: [
              ContractHeader(
                title: "Confirm you're a student",
                sub: 'Clients see a Confirmed student tag on your profile. Your school email stays private: clients never see it, and it is not used to sign in.',
                pill: data.studentConfirmed ? const StatusPill('Confirmed', tone: KdTone.ok) : st.pending != null ? const StatusPill('Waiting for your code', tone: KdTone.warn) : const StatusPill('Not confirmed'),
              ),
              const SizedBox(height: 16),
              ..._body(data, st),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: AppTextStyles.bodySmall.copyWith(color: AppColors.bad)),
              ],
            ],
          );
        },
      ),
    );
  }

  List<Widget> _body(AboutYou data, SchoolEmailState st) {
    if (!st.educationIsStudent) {
      return [
        KdCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('First set your education to Student', style: AppTextStyles.h3),
            const SizedBox(height: 6),
            Text(
              'Only students can be confirmed. If you are studying now, change your education to Student, then come back here.'
              '${st.address != null ? ' Your school email is kept, but the tag only shows while your education is Student.' : ''}',
              style: AppTextStyles.bodySmall,
            ),
          ]),
        ),
        const SizedBox(height: 16),
        KdButton(label: 'Change your education', onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RegionEducationScreen()))),
        if (st.address != null) ...[const SizedBox(height: 8), KdButton.secondary(label: 'Remove school email', onPressed: _remove)],
      ];
    }

    if (st.pending != null && !_changing) {
      return [
        KdCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Enter the code', style: AppTextStyles.h3),
            const SizedBox(height: 6),
            Text('We sent a 6-digit code to ${st.pending}. It works for 10 minutes. Check spam if it is not there.', style: AppTextStyles.bodySmall),
          ]),
        ),
        const SizedBox(height: 14),
        _CodeField(controller: _code),
        const SizedBox(height: 16),
        KdButton(label: 'Confirm', busyLabel: 'Checking', onPressed: _confirm),
        const SizedBox(height: 8),
        KdButton.secondary(label: 'Send a new code', busyLabel: 'Sending', onPressed: () => _send(st.pending)),
        const SizedBox(height: 8),
        KdButton.secondary(label: 'Use a different email', onPressed: () => setState(() { _changing = true; _error = null; })),
      ];
    }

    if (st.address != null && !_changing) {
      if (st.expired) {
        return [
          KdCard(
            tone: KdTone.warn,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Your confirmation has run out', style: AppTextStyles.h3),
              const SizedBox(height: 6),
              Text('It lasts 12 months and ran out on ${_date(st.expiresAt)}. Confirm again with a fresh code to bring back the Confirmed student tag.', style: AppTextStyles.bodySmall),
            ]),
          ),
          const SizedBox(height: 14),
          ..._emailForm('Send a new code'),
          const SizedBox(height: 8),
          KdButton.secondary(label: 'Remove school email', onPressed: _remove),
        ];
      }
      return [
        KdCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('Your school email', style: AppTextStyles.h3)),
              const StatusPill('Confirmed', tone: KdTone.ok),
            ]),
            const SizedBox(height: 6),
            Row(children: [
              const Icon(Icons.lock_outline, size: 14, color: AppColors.text3),
              const SizedBox(width: 6),
              Expanded(child: Text('${st.address} · only you see this', style: AppTextStyles.bodySmall)),
            ]),
            const SizedBox(height: 6),
            Text('Confirmed on ${_date(st.confirmedAt)}. Clients see Confirmed student until ${_date(st.expiresAt)}. After that, you confirm again with a fresh code.', style: AppTextStyles.bodySmall),
          ]),
        ),
        const SizedBox(height: 16),
        KdButton.secondary(label: 'Use a different school email', onPressed: () => setState(() { _changing = true; _error = null; })),
        const SizedBox(height: 8),
        KdButton.secondary(label: 'Remove school email', onPressed: _remove),
      ];
    }

    return [
      if (_changing && st.address != null && !st.expired) ...[
        Text('Your current school email stays confirmed until the new one is.', style: AppTextStyles.hint),
        const SizedBox(height: 12),
      ],
      ..._emailForm('Send the code'),
      if (_changing) ...[const SizedBox(height: 8), KdButton.secondary(label: 'Cancel', onPressed: () => setState(() { _changing = false; _error = null; }))],
    ];
  }

  List<Widget> _emailForm(String label) => [
    KdTextField(
      controller: _email,
      label: 'School email',
      keyboardType: TextInputType.emailAddress,
      autofillHints: const [AutofillHints.email],
      helperText: 'The address your school gave you, for example one ending in .edu.ng. We email it a 6-digit code.',
    ),
    const SizedBox(height: 16),
    KdButton(label: label, busyLabel: 'Sending', onPressed: () => _send()),
  ];
}

class _CodeField extends StatelessWidget {
  final TextEditingController controller;
  const _CodeField({required this.controller});

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    keyboardType: TextInputType.number,
    autofillHints: const [AutofillHints.oneTimeCode],
    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
    style: AppTextStyles.h2.copyWith(letterSpacing: 6, fontFeatures: const [FontFeature.tabularFigures()]),
    decoration: const InputDecoration(labelText: 'Code', hintText: '6 digits'),
  );
}
