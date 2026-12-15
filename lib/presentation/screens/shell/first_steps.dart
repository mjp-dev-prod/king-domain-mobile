import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_brand.dart';
import '../../../core/constants/job_lifecycles.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/debug_log.dart';
import '../../../data/models/job.dart';
import '../../../data/models/skill_submission.dart';
import '../../../data/models/talent_profile.dart';
import '../../providers/skill_submissions_provider.dart';
import '../../providers/talent_profile_provider.dart';
import '../../widgets/kit/kd_button.dart';
import '../../widgets/kit/kd_card.dart';
import '../../widgets/kit/pressable.dart';
import '../payments/payout_account_screen.dart';
import '../profile/profile_builder_screen.dart';
import '../skills/skills_hub_screen.dart';
import '../skills/submission_screen.dart';

/// Done, waiting on someone else (a skill being read, a first post being read), or the person's own to do.
enum SetupState { done, waiting, todo }

/// One of the first things a new person needs, with where it stands and the screen that moves it on.
class SetupStep {
  final String key;
  final SetupState state;
  final String title;
  final String body;
  final String action;
  final IconData icon;
  final Widget Function()? screen;
  const SetupStep({required this.key, required this.state, required this.title, required this.body, required this.action, required this.icon, this.screen});
}

/// What getting verified costs, said before anyone starts: the pieces, the video and the usual wait.
const verifyCost = 'Two or three pieces of real work and a 2 to 3 minute video of you explaining them. You usually hear back in about $replyDays days.';

/// The three things a new talent needs before they can apply, in the order that saves the most time: the skill first,
/// because its review takes days, then the payout account and the profile, which can be done while it is read. A draft
/// is continued, not restarted; a skill being read is waiting, not a to-do. The one source for the Jobs card, the
/// Profile tab's next step, the Work tab's empty states and the skill result screens.
List<SetupStep> talentSetupSteps({required TalentProfile profile, required SkillHub hub}) {
  final skills = hub.skills;
  SkillHubEntry? first(SkillState s, {bool needsId = false}) =>
      skills.where((e) => e.state == s && (!needsId || e.currentSubmissionId != null)).firstOrNull;
  final verified = first(SkillState.verified);
  final inReview = first(SkillState.inReview);
  final draft = first(SkillState.draft, needsId: true);
  final notYet = first(SkillState.notYet, needsId: true);

  final SetupStep skill;
  if (verified != null) {
    skill = SetupStep(key: 'skill', state: SetupState.done, icon: Icons.verified_outlined, title: 'Get verified in a skill', body: 'Verified in ${verified.label}.', action: 'Your skills', screen: () => const SkillsHubScreen());
  } else if (inReview != null) {
    skill = SetupStep(
      key: 'skill',
      state: SetupState.waiting,
      icon: Icons.verified_outlined,
      title: 'Your ${inReview.label} work is being checked',
      body: 'Nothing to do on it for now. You usually hear back within $replyDays days of sending, by notification and email.',
      action: 'See where it is',
      screen: inReview.currentSubmissionId == null ? () => const SkillsHubScreen() : () => SubmissionScreen(submissionId: inReview.currentSubmissionId!),
    );
  } else if (draft != null) {
    skill = SetupStep(key: 'skill', state: SetupState.todo, icon: Icons.verified_outlined, title: 'Finish your ${draft.label} draft', body: 'Nothing is sent until you tap Send. $verifyCost', action: 'Continue your draft', screen: () => SubmissionScreen(submissionId: draft.currentSubmissionId!));
  } else if (notYet != null) {
    skill = SetupStep(key: 'skill', state: SetupState.todo, icon: Icons.verified_outlined, title: 'Send ${notYet.label} again', body: 'Read what fell short, change the work, and send it again.', action: 'Read the result', screen: () => SubmissionScreen(submissionId: notYet.currentSubmissionId!));
  } else {
    skill = SetupStep(key: 'skill', state: SetupState.todo, icon: Icons.verified_outlined, title: 'Get verified in a skill', body: 'It is what lets you apply to its jobs. $verifyCost', action: 'Verify a skill', screen: () => const SkillsHubScreen());
  }

  final bank = profile.payoutAccount;
  final payout = bank != null
      ? SetupStep(key: 'payout', state: SetupState.done, icon: Icons.account_balance_outlined, title: 'Add a payout account', body: '${bank.bankName ?? 'Bank'} ••${bank.accountNumberLast4}.', action: 'See it', screen: () => const PayoutAccountScreen())
      : SetupStep(key: 'payout', state: SetupState.todo, icon: Icons.account_balance_outlined, title: 'Add a payout account', body: 'You need one before you can apply. It is where you are paid when a client approves your work.', action: 'Add an account', screen: () => const PayoutAccountScreen());

  final about = profile.isProfileComplete
      ? SetupStep(key: 'profile', state: SetupState.done, icon: Icons.badge_outlined, title: 'Finish your profile', body: 'Headline, bio and kinds of work are there.', action: 'See it', screen: () => const ProfileBuilderScreen())
      : SetupStep(key: 'profile', state: SetupState.todo, icon: Icons.badge_outlined, title: 'Finish your profile', body: 'A headline, a few words about you and the kinds of work you do. Clients read it first.', action: 'Finish it', screen: () => const ProfileBuilderScreen());

  return [skill, payout, about];
}

/// The step to put forward: the first one that is the person's to do. Null when nothing is left for them.
SetupStep? currentSetupStep(List<SetupStep> steps) => steps.where((s) => s.state == SetupState.todo).firstOrNull;

bool setupAllDone(List<SetupStep> steps) => steps.every((s) => s.state == SetupState.done);

/// The talent's setup from what the app already loads (profile + skills). Loading or failed while either is.
final talentSetupProvider = Provider<AsyncValue<List<SetupStep>>>((ref) {
  final profile = ref.watch(talentProfileProvider);
  final hub = ref.watch(skillHubProvider);
  final p = profile.valueOrNull;
  final h = hub.valueOrNull;
  if (p != null && h != null) {
    final steps = talentSetupSteps(profile: p, hub: h);
    kdLog('setup', 'steps ${steps.map((s) => '${s.key}=${s.state.name}').join(' ')} -> current=${currentSetupStep(steps)?.key ?? 'none'}');
    return AsyncValue.data(steps);
  }
  if (profile.hasError) return AsyncValue.error(profile.error!, profile.stackTrace ?? StackTrace.empty);
  if (hub.hasError) return AsyncValue.error(hub.error!, hub.stackTrace ?? StackTrace.empty);
  return const AsyncValue.loading();
});

void _open(BuildContext context, Widget Function()? screen) {
  if (screen != null) Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen()));
}

/// "First steps" at the top of the talent's Jobs feed: real progress on the three things that unlock applying, until all
/// three are done. Shows nothing while it loads (most people are set up, and a card that flashes and goes is noise) and
/// a quiet Try again if it can't load.
class TalentFirstSteps extends ConsumerWidget {
  const TalentFirstSteps({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setup = ref.watch(talentSetupProvider);
    final steps = setup.valueOrNull;
    if (steps == null) {
      if (!setup.hasError) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: KdCard(
          child: Row(children: [
            Expanded(child: Text('Your first steps did not load.', style: AppTextStyles.bodySmall)),
            Pressable(
              onTap: () {
                ref.invalidate(talentProfileProvider);
                ref.invalidate(skillHubProvider);
              },
              semanticLabel: 'Try loading your first steps again',
              child: Padding(padding: const EdgeInsets.all(6), child: Text('Try again', style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.w700, color: AppColors.primaryText))),
            ),
          ]),
        ),
      );
    }
    if (setupAllDone(steps)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: StepsCard(eyebrow: 'First steps', title: 'Before you can apply to jobs', steps: steps),
    );
  }
}

/// A list of first steps with real progress. Done is green (its one job), waiting is amber, and the step to do now is
/// violet with its button; the others to do carry a plain link.
class StepsCard extends StatelessWidget {
  final String eyebrow;
  final String? title;
  final List<SetupStep> steps;
  final List<Widget> actions;
  const StepsCard({super.key, required this.eyebrow, required this.steps, this.title, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    final done = steps.where((s) => s.state == SetupState.done).length;
    final current = currentSetupStep(steps);
    return KdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text(eyebrow.toUpperCase(), style: AppTextStyles.label)),
            Text('$done of ${steps.length} done', style: AppTextStyles.hint.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
          ]),
          if (title != null) ...[const SizedBox(height: 6), Text(title!, style: AppTextStyles.h3)],
          const SizedBox(height: 10),
          Semantics(
            label: 'Setup progress',
            value: '$done of ${steps.length} done',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppDimensions.radiusPill),
              child: LinearProgressIndicator(value: done / steps.length, minHeight: 6, backgroundColor: AppColors.surface3, color: AppColors.primary),
            ),
          ),
          for (final s in steps) _StepRow(step: s, current: identical(s, current)),
          if (actions.isNotEmpty) ...[const SizedBox(height: 14), ...actions],
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  final SetupStep step;
  final bool current;
  const _StepRow({required this.step, required this.current});

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color color, String status) = switch (step.state) {
      SetupState.done => (Icons.check_circle_rounded, AppColors.ok, 'Done'),
      SetupState.waiting => (Icons.schedule_rounded, AppColors.warn, 'Waiting'),
      SetupState.todo => (Icons.radio_button_unchecked_rounded, current ? AppColors.primaryText : AppColors.text3, 'To do'),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color, semanticLabel: status),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(step.title, style: AppTextStyles.title.copyWith(color: step.state == SetupState.done ? AppColors.text2 : AppColors.text)),
                const SizedBox(height: 2),
                Text(step.body, style: AppTextStyles.bodySmall),
                if (step.state != SetupState.done && step.screen != null) ...[
                  const SizedBox(height: 8),
                  if (current)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 160, maxWidth: 260),
                        child: KdButton(label: step.action, variant: KdButtonVariant.soft, height: AppDimensions.buttonHeightSm, onPressed: () => _open(context, step.screen)),
                      ),
                    )
                  else
                    Pressable(
                      onTap: () => _open(context, step.screen),
                      semanticLabel: step.action,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(step.action, style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.w700, color: AppColors.primaryText)),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A new client's first steps, from their own jobs: post a job, the first-post read, applicants or invitations, then
/// pick someone and pay. Null once someone has been picked for any job: by then it has done its work.
List<SetupStep>? clientSetupSteps(List<Job> mine) {
  if (mine.any((j) => j.awardedApplicationId != null || j.contractStatus != null)) return null;
  final posted = mine.isNotEmpty;
  final live = mine.any((j) => !j.heldForScreening && !j.needsChange);
  final reading = mine.any((j) => j.heldForScreening);
  final sentBack = mine.any((j) => j.needsChange);
  final applicants = mine.fold<int>(0, (n, j) => n + j.applicationCount);
  return [
    SetupStep(key: 'post', state: posted ? SetupState.done : SetupState.todo, icon: Icons.add_circle_outline_rounded, title: 'Post your first job', body: 'The skill, the brief and your price. You pay nothing now.', action: 'Post a job'),
    SetupStep(
      key: 'check',
      state: live ? SetupState.done : reading ? SetupState.waiting : SetupState.todo,
      icon: Icons.fact_check_outlined,
      title: 'A person reads your first post',
      body: live
          ? 'Your job is live. Verified talents can see it.'
          : sentBack
              ? 'It was sent back with what to change. Change it and it goes for another look.'
              : reading
                  ? 'Nobody sees it until someone on the team has read it, $firstPostReadTime. We tell you here and by email.'
                  : 'To keep scams off the app, a new client\'s first post is read before it goes live, $firstPostReadTime.',
      action: '',
    ),
    SetupStep(
      key: 'apply',
      state: applicants > 0 ? SetupState.done : SetupState.todo,
      icon: Icons.groups_outlined,
      title: 'Talents apply, or you invite them',
      body: applicants > 0
          ? '$applicants ${applicants == 1 ? 'person has' : 'people have'} applied. Open the job to read them.'
          : 'Only people verified in the skill can apply. Browse talents and invite the ones whose work you like.',
      action: '',
    ),
    const SetupStep(key: 'pick', state: SetupState.todo, icon: Icons.lock_outline_rounded, title: 'Pick someone and pay', body: 'Your money is held by ${AppBrand.name} until you approve the work. The talent starts once you have paid.', action: ''),
  ];
}
