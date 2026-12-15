import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/formatting/currency.dart';
import '../../../data/models/job.dart';
import '../../../data/models/messaging.dart';
import '../../providers/discovery_provider.dart';
import '../../widgets/kit/pressable.dart';
import '../client/applicants_screen.dart';
import '../client/client_contract_screen.dart';
import '../contracts/contract_detail_screen.dart';
import '../jobs/job_detail_screen.dart';
import '../payments/fund_contract_screen.dart';

Color _toneColor(String tone) => switch (tone) {
      'ok' => AppColors.ok,
      'brand' => AppColors.primaryText,
      'warn' => AppColors.warn,
      _ => AppColors.text2,
    };

/// Where a job in a conversation leads: the contract once someone was picked, else the job (talent) or its applicants (client).
Widget _screenFor(Job j, {required bool client}) {
  if (client) {
    if (j.contractStatus == ContractStatus.awaitingPayment) return FundContractScreen(jobId: j.id);
    if (j.contractStatus != null) return ClientContractScreen(jobId: j.id);
    return ApplicantsScreen(job: j);
  }
  return j.contractStatus != null && j.applicationStatus == JobApplicationStatus.accepted ? ContractDetailScreen(jobId: j.id) : JobDetailScreen(jobId: j.id);
}

/// "About: (job)", for a row in the Messages list. Null while unknown.
String? pairJobLine(List<PairJob>? jobs) {
  if (jobs == null || jobs.isEmpty) return null;
  final first = jobs.first;
  return '${first.job.title}${jobs.length > 1 ? ' and ${jobs.length - 1} more' : ''} · ${first.status}';
}

/// Under a conversation's header: the job (or jobs) between these two people, where each stands, and a way to it.
/// Nothing shows while it loads or if it cannot be read; then the jobs named in the thread's own events are used.
class ConversationJobContext extends ConsumerWidget {
  final ConversationView view;
  const ConversationJobContext({super.key, required this.view});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = view.iAmClient;
    final jobs = ref.watch(pairJobsProvider(view.otherId)).valueOrNull ?? const [];
    final rows = <Widget>[];
    if (jobs.isNotEmpty) {
      for (final p in jobs.take(3)) {
        rows.add(_Row(
          title: p.job.title,
          sub: '${formatMoney(p.job.budget, p.job.currency)} · ${p.status}',
          tone: p.tone,
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _screenFor(p.job, client: client))),
        ));
      }
    } else {
      // Fall back on what the thread itself knows: jobs named in its events.
      final named = <String, String>{for (final e in view.events) e.jobId: e.jobTitle};
      for (final title in named.values.take(3)) {
        rows.add(_Row(title: title, sub: null, tone: 'plain', onTap: null));
      }
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    return Semantics(
      container: true,
      label: 'What this conversation is about',
      child: Container(
        width: double.infinity,
        color: AppColors.surface1,
        padding: const EdgeInsets.fromLTRB(AppDimensions.gutter, 0, AppDimensions.gutter, 8),
        child: Column(children: rows),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String title;
  final String? sub;
  final String tone;
  final VoidCallback? onTap;
  const _Row({required this.title, required this.sub, required this.tone, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final row = Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(AppDimensions.radiusSm)),
      child: Row(
        children: [
          const Icon(Icons.work_outline_rounded, size: 18, color: AppColors.text2),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.w700, color: AppColors.text)),
                if (sub != null) Text(sub!, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.hint.copyWith(color: _toneColor(tone))),
              ],
            ),
          ),
          if (onTap != null) const Icon(Icons.chevron_right_rounded, color: AppColors.text3),
        ],
      ),
    );
    return onTap == null ? row : Pressable(onTap: onTap!, semanticLabel: 'Open $title', child: row);
  }
}
