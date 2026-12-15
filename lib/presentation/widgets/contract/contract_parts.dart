import '../../../core/constants/glossary.dart';
import '../kit/info_tip.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/app_brand.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';
import '../../../core/constants/app_motion.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/formatting/deadline.dart';
import '../../../data/models/contract_history.dart';
import '../../../data/models/job.dart';
import '../kit/kd_card.dart';
import '../kit/pressable.dart';
import '../kit/status_pill.dart';

/// Pieces shared by the talent's and the client's contract screens, built to
/// match prototypes/stage2-contract-flow.html.

/// Rebuilds its child every [every] so countdowns stay current.
class LiveClock extends StatefulWidget {
  final WidgetBuilder builder;
  final Duration every;
  const LiveClock({super.key, required this.builder, this.every = const Duration(seconds: 30)});

  @override
  State<LiveClock> createState() => _LiveClockState();
}

class _LiveClockState extends State<LiveClock> {
  late final Timer _t = Timer.periodic(widget.every, (_) => setState(() {}));

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

/// The status pill shown in a contract screen's header.
StatusPill contractStatusPill(ContractStatus status) => switch (status) {
  ContractStatus.awaitingPayment => const StatusPill('Waiting for payment', tone: KdTone.warn, pulse: true),
  ContractStatus.funded => const StatusPill('Paid · ready to start', tone: KdTone.ok, icon: Icons.lock_outline_rounded),
  ContractStatus.inProgress => const StatusPill('In progress', tone: KdTone.brand, pulse: true),
  ContractStatus.submitted => const StatusPill('In review', tone: KdTone.warn, pulse: true),
  ContractStatus.changesRequested => const StatusPill('Changes requested', tone: KdTone.warn, pulse: true),
  ContractStatus.disputed => const StatusPill('With an admin', tone: KdTone.bad, icon: Icons.balance_rounded),
  ContractStatus.approved => const StatusPill('Paid', tone: KdTone.ok, icon: Icons.check_rounded),
  ContractStatus.resolved => const StatusPill('Settled', tone: KdTone.plain, icon: Icons.handshake_outlined),
};

/// Screen header: back button + status pill, the job title and one sub line.
class ContractHeader extends StatelessWidget {
  final String title;
  final String sub;
  final StatusPill pill;
  /// Optional control after the pill (the applicants screen's "manage" menu).
  final Widget? action;

  /// A plain-English explanation of the title's term, behind a small "i" beside it.
  final Tip? tip;

  /// A small tag beside the title (a talent profile's Student tag).
  final Widget? titleTag;
  const ContractHeader({super.key, required this.title, required this.sub, required this.pill, this.action, this.tip, this.titleTag});

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (canPop)
              Pressable(
                onTap: () => Navigator.of(context).maybePop(),
                semanticLabel: 'Back',
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: AppColors.surface1, borderRadius: BorderRadius.circular(14)),
                  child: const Icon(Icons.arrow_back_rounded, color: AppColors.text),
                ),
              ),
            const Spacer(),
            pill,
            if (action != null) ...[const SizedBox(width: 8), action!],
          ],
        ),
        const SizedBox(height: 14),
        if (titleTag == null)
          tip == null ? Text(title, style: AppTextStyles.h2) : TitleWithTip(title, tip!, style: AppTextStyles.h2)
        else
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 4, children: [
            tip == null ? Text(title, style: AppTextStyles.h2) : TitleWithTip(title, tip!, style: AppTextStyles.h2),
            titleTag!,
          ]),
        const SizedBox(height: 2),
        Text(sub, style: AppTextStyles.bodySmall.copyWith(fontSize: 13)),
      ],
    );
  }
}

String _bigLeft(Duration d) {
  final a = d.abs();
  final days = a.inDays, h = a.inHours % 24, m = a.inMinutes % 60;
  return days > 0 ? '${days}d ${h}h ${m}m' : '${h}h ${m}m';
}

/// The hero countdown to the delivery date, with a meter of time used.
class DeadlineCard extends StatelessWidget {
  final String eyebrow;
  final DateTime deadline;
  final DateTime? start;
  final String? footRight;
  final String? lateNote;

  const DeadlineCard({super.key, required this.eyebrow, required this.deadline, this.start, this.footRight, this.lateNote});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final left = deadline.difference(now);
    final late = left.isNegative;
    final total = start == null ? null : deadline.difference(start!);
    final used = total == null || total.inSeconds <= 0 ? null : (1 - left.inSeconds / total.inSeconds).clamp(0.0, 1.0);
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return KdCard(
      hero: true,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text((late ? 'Delivery date passed' : eyebrow).toUpperCase(), style: AppTextStyles.label)),
              StatusPill(formatDeadline(deadline).split(',').first, icon: Icons.event_outlined),
            ],
          ),
          const SizedBox(height: 8),
          Semantics(
            label: late ? 'Late by ${_bigLeft(left)}' : '${timeLeft(deadline)} left',
            child: ExcludeSemantics(
              child: Text(
                late ? 'Late ${_bigLeft(left)}' : _bigLeft(left),
                style: AppTextStyles.figure.copyWith(color: late ? AppColors.bad : AppColors.text),
              ),
            ),
          ),
          if (used != null) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: late ? 1 : used),
                duration: reduce ? Duration.zero : AppMotion.arrive,
                curve: AppMotion.ease,
                builder: (_, v, _) => LinearProgressIndicator(
                  value: v,
                  minHeight: 8,
                  color: late ? AppColors.bad : AppColors.primary,
                  backgroundColor: AppColors.surface3,
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              if (start != null) Text('Paid ${formatDeadline(start!).split(',').first}', style: AppTextStyles.hint),
              const Spacer(),
              Flexible(
                child: Text(
                  late ? (lateNote ?? '') : (footRight ?? (used == null ? '' : '${((1 - used) * 100).round()}% left')),
                  textAlign: TextAlign.right,
                  style: AppTextStyles.hint,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A tinted notice card: icon + title + body, optional quote, waiting line,
/// footnote and actions. Every stage 2 state card is one of these.
class NoticeCard extends StatelessWidget {
  final KdTone tone;
  final IconData icon;
  final String title;
  final String? trailing;
  final String? body;
  final String? quote;
  final String? waiting;
  final String? footnote;
  final Widget? extra;
  final List<Widget> actions;

  /// A plain-English explanation of the term in the title, behind a small "i".
  final Tip? tip;

  const NoticeCard({
    super.key,
    required this.tone,
    required this.icon,
    required this.title,
    this.trailing,
    this.body,
    this.quote,
    this.waiting,
    this.footnote,
    this.extra,
    this.actions = const [],
    this.tip,
  });

  @override
  Widget build(BuildContext context) {
    final ink = toneInk(tone);
    return KdCard(
      tone: tone,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: tone == KdTone.plain ? AppColors.text2 : ink),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: AppTextStyles.title)),
              if (tip != null) InfoTip(tip!),
              if (trailing != null) StatusPill(trailing!, tone: tone),
            ],
          ),
          ?extra,
          if (quote != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: const Color(0x2E000000), borderRadius: BorderRadius.circular(AppDimensions.radiusSm)),
              child: Text('"$quote"', style: AppTextStyles.bodyMedium.copyWith(fontSize: 13.5)),
            ),
          ],
          if (body != null) ...[
            const SizedBox(height: 8),
            Text(body!, style: AppTextStyles.bodySmall.copyWith(fontSize: 13)),
          ],
          if (waiting != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                PulseDot(color: ink),
                const SizedBox(width: 8),
                Expanded(child: Text(waiting!, style: AppTextStyles.bodySmall.copyWith(color: ink, fontWeight: FontWeight.w600))),
              ],
            ),
          ],
          if (footnote != null) ...[
            const SizedBox(height: 8),
            Text(footnote!, style: AppTextStyles.hint),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                for (var i = 0; i < actions.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(child: actions[i]),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Two-segment progress for change rounds (done · current · not yet).
class RoundSteps extends StatelessWidget {
  final int current;
  final int total;
  const RoundSteps({super.key, required this.current, this.total = Job.maxChangeRounds});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          for (var r = 1; r <= total; r++) ...[
            if (r > 1) const SizedBox(width: 6),
            Expanded(
              child: Container(
                height: 5,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: r < current ? AppColors.ok : r == current ? AppColors.warn : AppColors.surface3,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Every delivery version, newest selected; older versions stay viewable.
///
/// Delivered files sit in private storage and are reached through links that
/// expire after 5 minutes. A screen left open longer holds dead links, so
/// [refreshLinks] fetches the versions again with fresh ones: on a tap of
/// "Open the file", and once when an inline image fails to load.
class VersionsCard extends StatefulWidget {
  final List<DeliveryVersion> versions;
  final String title;
  final Future<List<DeliveryVersion>> Function()? refreshLinks;
  const VersionsCard({super.key, required this.versions, required this.title, this.refreshLinks});

  @override
  State<VersionsCard> createState() => _VersionsCardState();
}

class _VersionsCardState extends State<VersionsCard> {
  int? _selected;
  /// Versions whose image already got one automatic refresh, so a file that is
  /// genuinely broken doesn't refresh in a loop.
  final _healed = <int>{};

  Future<List<DeliveryVersion>?> _fresh() async {
    final refresh = widget.refreshLinks;
    if (refresh == null) return null;
    try {
      return await refresh();
    } catch (_) {
      return null; // best effort: fall back to the link we already have
    }
  }

  Future<void> _openFile(DeliveryVersion v) async {
    final fresh = await _fresh();
    final url = fresh?.where((d) => d.version == v.version).firstOrNull?.fileUrl ?? v.fileUrl!;
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  void _healImage(int version) {
    if (!_healed.add(version)) return;
    _fresh();
  }

  @override
  Widget build(BuildContext context) {
    final vs = widget.versions;
    final v = vs.firstWhere((d) => d.version == _selected, orElse: () => vs.last);
    return KdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.description_outlined, size: 20, color: AppColors.text2),
              const SizedBox(width: 8),
              Expanded(child: Text(widget.title, style: AppTextStyles.title)),
              StatusPill('${vs.length} version${vs.length == 1 ? '' : 's'}'),
            ],
          ),
          if (vs.length > 1) ...[
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final d in vs) ...[
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text('Version ${d.version} · ${formatDeadline(d.submittedAt).split(',').first}'),
                        selected: d.version == v.version,
                        onSelected: (_) => setState(() => _selected = d.version),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          AnimatedSwitcher(
            duration: AppMotion.state,
            child: Column(
              key: ValueKey(v.version),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (v.fileUrl != null && isImageUrl(v.fileUrl!)) ...[
                  const SizedBox(height: 12),
                  _ImagePreview(url: v.fileUrl!, onFailed: () => _healImage(v.version)),
                ],
                if ((v.note ?? '').isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(v.note!, style: AppTextStyles.bodyMedium),
                ],
                if (v.fileUrl != null) _LinkRow(icon: Icons.attach_file_rounded, label: 'Open the file', onOpen: () => _openFile(v)),
                if ((v.url ?? '').isNotEmpty)
                  _LinkRow(icon: Icons.link_rounded, label: v.url!, onOpen: () => launchUrl(Uri.parse(v.url!), mode: LaunchMode.externalApplication)),
                const SizedBox(height: 10),
                Text('Delivered ${formatDeadline(v.submittedAt)} · versions are kept, never overwritten', style: AppTextStyles.hint),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final Future<void> Function() onOpen;
  const _LinkRow({required this.icon, required this.label, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Pressable(
        onTap: () { onOpen(); },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(AppDimensions.radiusMd)),
          child: Row(
            children: [
              Icon(icon, size: 18, color: AppColors.primaryText),
              const SizedBox(width: 10),
              Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w600))),
              const Icon(Icons.open_in_new_rounded, size: 16, color: AppColors.text3),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sticky bottom area for a screen's main action(s), with the functional
/// fade the brand allows (content scrolling under the bar).
class ActionBar extends StatelessWidget {
  final List<Widget> children;
  const ActionBar({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          stops: [0, .7, 1],
          colors: [AppColors.ground, AppColors.ground, Color(0x000D0A16)],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppDimensions.gutter, 18, AppDimensions.gutter, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 10), children[i]],
            ],
          ),
        ),
      ),
    );
  }
}

/// A row that opens one of the contract room's extra pages (drafts, receipt, start proof).
class ContractLinkTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String sub;
  final VoidCallback onTap;
  const ContractLinkTile({super.key, required this.icon, required this.title, required this.sub, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      semanticLabel: title,
      child: KdCard(
        child: Row(children: [
          Icon(icon, size: 22, color: AppColors.primaryText),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: AppTextStyles.title),
              Text(sub, style: AppTextStyles.hint),
            ]),
          ),
          const Icon(Icons.chevron_right_rounded, color: AppColors.text3),
        ]),
      ),
    );
  }
}

/// One line saying what happens next on a contract, for list rows. The tone
/// keeps each colour's one job (amber = waiting, red = missed, green = done).
({String text, KdTone tone}) contractNextStep(Job job, {required bool forClient}) {
  String left(DateTime? t, String unknown) => t == null ? unknown : (timeLeft(t) ?? 'now');
  return switch (job.contractStatus) {
    ContractStatus.awaitingPayment => forClient
        ? (text: 'Pay within ${left(job.payByAt, '24 hours')} to start the work', tone: KdTone.warn)
        : (text: 'Waiting for ${job.clientName} to pay', tone: KdTone.warn),
    ContractStatus.funded => forClient
        ? (text: 'Paid · waiting for the talent to start', tone: KdTone.plain)
        : (text: 'Paid · start when you\'re ready', tone: KdTone.brand),
    ContractStatus.inProgress => job.overdue
        ? (text: '3 days past the delivery date', tone: KdTone.bad)
        : (text: 'Due in ${left(job.deliverByAt, 'time')}', tone: KdTone.plain),
    ContractStatus.submitted => forClient
        ? (text: 'Delivered · review it now', tone: KdTone.brand)
        : (text: 'Delivered · waiting for ${job.clientName}', tone: KdTone.warn),
    ContractStatus.changesRequested => forClient
        ? (text: 'Waiting for the revised version', tone: KdTone.warn)
        : (text: 'Changes requested · resubmit within ${left(job.changeDueAt, '3 days')}', tone: KdTone.warn),
    ContractStatus.disputed => (text: 'With a ${AppBrand.name} admin', tone: KdTone.bad),
    // The Paid pill already says it; no second line.
    ContractStatus.approved => (text: '', tone: KdTone.ok),
    ContractStatus.resolved => (text: forClient ? 'Settled · see how it ended' : 'Settled · see how it ended', tone: KdTone.plain),
    null => (text: '', tone: KdTone.plain),
  };
}

/// List order: needs you first, then active, then finished.
int contractSortRank(Job job, {required bool forClient}) {
  if (contractNeedsYou(job, forClient: forClient)) return 0;
  return switch (job.contractStatus) {
    ContractStatus.approved || ContractStatus.disputed || ContractStatus.resolved => 2,
    _ => 1,
  };
}

/// Contracts where the person looking needs to do something.
bool contractNeedsYou(Job job, {required bool forClient}) => switch (job.contractStatus) {
  ContractStatus.awaitingPayment => forClient,
  ContractStatus.funded => !forClient,
  ContractStatus.submitted => forClient,
  ContractStatus.changesRequested => !forClient,
  _ => false,
};

/// True when a (signed) file URL points at an image we can preview inline.
bool isImageUrl(String url) => RegExp(r'\.(png|jpe?g|webp|gif)$', caseSensitive: false).hasMatch(Uri.tryParse(url)?.path ?? '');

/// Delivered work shown inline (imagery surface 3): fades in over a surface
/// colour; a failed load falls back to the "Open the file" link below it.
class _ImagePreview extends StatelessWidget {
  final String url;
  /// Called when the image can't be loaded (typically an expired link).
  final VoidCallback? onFailed;
  const _ImagePreview({required this.url, this.onFailed});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
      child: AspectRatio(
        aspectRatio: 4 / 3,
        child: Container(
          color: AppColors.surface2,
          child: Image.network(
            url,
            fit: BoxFit.cover,
            cacheWidth: 900,
            frameBuilder: (_, child, frame, sync) =>
                sync ? child : AnimatedOpacity(opacity: frame == null ? 0 : 1, duration: AppMotion.layout, child: child),
            errorBuilder: (_, _, _) {
              if (onFailed != null) WidgetsBinding.instance.addPostFrameCallback((_) => onFailed!());
              return const Center(child: Icon(Icons.image_not_supported_outlined, color: AppColors.text3));
            },
          ),
        ),
      ),
    );
  }
}
