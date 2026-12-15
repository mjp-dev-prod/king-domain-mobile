import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/formatting/deadline.dart';
import '../../../data/models/discovery.dart';
import '../../providers/discovery_provider.dart';
import '../../widgets/contract/contract_parts.dart';
import '../../widgets/kit/kd_button.dart';
import '../../widgets/kit/kd_card.dart';
import '../../widgets/kit/kd_layout.dart';
import '../../widgets/kit/kd_sheet.dart';
import '../../widgets/kit/motion.dart';
import '../shell/shell_tab.dart';
import 'invite_sheet.dart';

/// "Invited to (job) · 2 days 4h left", for a talent the client already invited. Null when there is nothing to say.
String? invitedText(List<InviteOption> options) {
  final invited = options.where((o) => o.invited != null).toList();
  if (invited.isEmpty) return null;
  final first = invited.first;
  final left = timeLeft(first.invited!.expiresAt);
  final more = invited.length > 1 ? ' and ${invited.length - 1} more' : '';
  return 'Invited to ${first.job.title}$more${left == null ? '' : ' · $left left'}';
}

/// Invite a talent from anywhere (the Talents tab, Saved talents, Find someone, a profile): pick which of your open jobs,
/// then the usual invitation sheet. Jobs they were already invited to or applied to are shown but not offered again.
/// With no open job, it says so and leads to Post a job. [why] is a first line when the sheet opened for a reason
/// (Message was refused because there is nothing between them yet).
Future<void> showInvitePicker(BuildContext context, WidgetRef ref, {required TalentCard talent, String? why}) async {
  final first = talent.fullName.split(' ').first;
  await showKdSheet(
    context,
    builder: (sheet) => Consumer(
      builder: (sheet, sref, _) {
        final async = sref.watch(inviteOptionsProvider(talent.id));
        return KdSheetBody(
          title: 'Invite $first to a job',
          lead: [?why, 'Once invited, $first can apply and you can message each other. They have 72 hours to look.'].join(' '),
          children: [
            const SizedBox(height: 14),
            ...async.when(
              loading: () => const [SkeletonCard(), SizedBox(height: 10), SkeletonCard()],
              error: (_, _) => [
                ErrorState(message: "Couldn't load your jobs. Check your connection and try again.", onRetry: () async => sref.invalidate(inviteOptionsProvider(talent.id))),
              ],
              data: (options) {
                if (options.isEmpty) {
                  return [
                    const NoticeCard(
                      tone: KdTone.plain,
                      icon: Icons.post_add_rounded,
                      title: 'Post a job first',
                      body: 'You invite people to a job, so there needs to be one that is open. It takes a few minutes, and you can invite them as soon as it is live.',
                    ),
                    const SizedBox(height: 14),
                    KdButton(
                      label: 'Post a job',
                      onPressed: () async {
                        Navigator.of(sheet).pop();
                        if (context.mounted) openShellTab(context, ref, ShellTab.post);
                      },
                    ),
                  ];
                }
                return [
                  for (final o in options) ...[
                    _OptionRow(
                      option: o,
                      onInvite: () async {
                        Navigator.of(sheet).pop();
                        if (context.mounted) await showInviteSheet(context, ref, job: o.job, talent: talent);
                      },
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (options.every((o) => !o.canInvite))
                    Text('$first is already invited to, or has applied to, every job you have open.', style: AppTextStyles.hint),
                ];
              },
            ),
            const SizedBox(height: 8),
            KdButton.secondary(label: 'Not now', onPressed: () async => Navigator.of(sheet).pop()),
          ],
        );
      },
    ),
  );
}

class _OptionRow extends StatelessWidget {
  final InviteOption option;
  final Future<void> Function() onInvite;
  const _OptionRow({required this.option, required this.onInvite});

  @override
  Widget build(BuildContext context) {
    final o = option;
    final left = o.invited == null ? null : timeLeft(o.invited!.expiresAt);
    final status = o.applied ? 'Already applied' : o.invited != null ? 'Invited${left == null ? '' : ' · $left left'}' : null;
    return KdCard(
      onTap: o.canInvite ? onInvite : null,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(o.job.title, style: AppTextStyles.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(
                  status ?? o.job.skillOrCategory,
                  style: AppTextStyles.bodySmall.copyWith(color: o.invited != null ? AppColors.warn : AppColors.text2),
                ),
              ],
            ),
          ),
          if (o.canInvite) ...[
            const SizedBox(width: 10),
            Text('Invite', style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.w700, color: AppColors.primaryText)),
            const Icon(Icons.chevron_right_rounded, color: AppColors.text3),
          ],
        ],
      ),
    );
  }
}
