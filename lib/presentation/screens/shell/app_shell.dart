import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/debug_log.dart';
import '../../providers/auth_provider.dart';
import '../../providers/discovery_provider.dart';
import '../../providers/jobs_provider.dart';
import '../../providers/push_gateway.dart';
import '../../providers/push_service.dart';
import '../../providers/seen_provider.dart';
import '../../providers/skill_submissions_provider.dart';
import '../../providers/talent_profile_provider.dart';
import '../../widgets/contract/contract_parts.dart';
import '../../widgets/kit/kd_tab_bar.dart';
import '../../widgets/kit/kd_toast.dart';
import '../client/post_job_flow.dart';
import '../discovery/browse_talents_screen.dart';
import '../messages/messages_screen.dart';
import '../../providers/messaging_provider.dart';
import '../jobs/job_feed_screen.dart';
import '../profile/notifications_sheet.dart';
import '../skills/skills_hub_screen.dart';
import 'client_jobs_tab.dart';
import 'profile_tabs.dart';
import 'push_navigation.dart';
import 'shell_tab.dart';
import 'work_tab.dart';

/// Whether going from tab [from] to tab [to] leaves a Post confirmation, so the next visit starts a fresh post: any
/// other tab, or tapping Post again while on it. Never before a post was sent ([confirmed]), so typing is never lost.
bool postTabShouldReset({required bool confirmed, required int from, required int to, required int postIndex}) =>
    confirmed && (to != postIndex || from == postIndex);

/// Post-sign-in shell with the floating tab bar (prototypes/palette-explorer.html).
/// One app for both roles, branching on AuthUser.role (decision in
/// docs/research/BACKEND_SPRINT_PLAN.md). Tabs keep their scroll position
/// (IndexedStack); the Work / My jobs tab shows how many contracts need you.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> with WidgetsBindingObserver {
  int _index = 0;
  final _pushSubscriptions = <StreamSubscription<PushMessage>>[];

  /// The client's Post tab is showing its confirmation. Leaving it (another tab, or tapping Post again) starts a fresh
  /// post: a new [_postRound] gives PostJobFlow a new key, so nothing of the sent job is left in the form. Only set
  /// after a post was sent, so a half-typed form is never thrown away.
  bool _postConfirmed = false;
  int _postRound = 0;
  static const _postIndex = 2;

  void _go(int i) => setState(() {
        if (postTabShouldReset(confirmed: _postConfirmed, from: _index, to: i, postIndex: _postIndex)) {
          kdLog('post', 'confirmation left (to tab $i from $_index): fresh post, round ${_postRound + 1}');
          _postConfirmed = false;
          _postRound++;
        }
        _index = i;
      });

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _startPush());
  }

  /// Coming back to the app after it sat in the background: what the team decided meanwhile must show without a manual
  /// refresh (a skill that was verified while the phone was in a pocket used to need one).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    _refreshActivity();
    _refreshSkills();
  }

  /// What other people change while this person is away: their jobs and contracts, messages, and (for a talent)
  /// invitations and shortlist asks. The tab badges read from these, so they move without a manual refresh.
  void _refreshActivity() {
    kdLog('badges', 'refresh jobs, conversations${ref.read(authProvider).user?.role == 'talent' ? ', invitations, asks' : ''}');
    unawaited(ref.read(jobsProvider.notifier).refresh());
    ref.invalidate(conversationsProvider);
    if (ref.read(authProvider).user?.role != 'talent') return;
    ref.invalidate(invitationsProvider);
    ref.invalidate(shortlistAsksProvider);
  }

  /// Everything a skill result changes: the skills list, each submission and its history, and the profile's badges.
  void _refreshSkills() {
    if (ref.read(authProvider).user?.role != 'talent') return;
    ref.invalidate(skillHubProvider);
    ref.invalidate(submissionProvider);
    ref.invalidate(skillHistoryProvider);
    ref.invalidate(talentProfileProvider);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final s in _pushSubscriptions) {
      s.cancel();
    }
    super.dispose();
  }

  /// Push notifications (docs/features/push-notifications.md): listen for pushes, register this phone
  /// when allowed, open the job a launching push was about, and offer the one-time explanation.
  Future<void> _startPush() async {
    if (!mounted) return;
    final gateway = ref.read(pushGatewayProvider);
    final service = ref.read(pushServiceProvider);
    _pushSubscriptions
      ..add(gateway.foreground.listen(_showForeground))
      ..add(gateway.opened.listen(_openFromPush));
    await service.registerIfAllowed();
    final launch = await gateway.launchMessage();
    if (launch != null) unawaited(_openFromPush(launch));
    if (mounted && await service.shouldPrompt() && mounted) showPushPrompt(context, service);
  }

  /// Android shows nothing itself while the app is open, so the push appears as a toast.
  void _showForeground(PushMessage m) {
    // A skill result changes screens that may already be open, so they are refreshed as the toast appears.
    if (m.isSkill) {
      _refreshSkills();
    } else {
      _refreshActivity();
    }
    if (mounted) KdToast.show(context, '${m.title}. ${m.body}');
  }

  Future<void> _openFromPush(PushMessage m) async {
    if (m.isSkill) {
      _refreshSkills();
      if (mounted) unawaited(Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SkillsHubScreen())));
      return;
    }
    final jobId = m.jobId;
    if (jobId == null) return;
    // Refresh first: the push is about something that just changed, and the list may be older than that.
    await ref.read(jobsProvider.notifier).refresh();
    if (!mounted) return;
    final jobs = ref.read(jobsProvider).valueOrNull ?? const [];
    final job = jobs.where((j) => j.id == jobId).firstOrNull;
    final screen = screenForPush(role: ref.read(authProvider).user?.role, job: job);
    if (screen != null) unawaited(Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen)));
  }

  /// Where each tab sits for this role. A tab the role does not have is null.
  static int? _indexOf(ShellTab tab, {required bool client}) => client
      ? switch (tab) { ShellTab.myJobs => 0, ShellTab.talents => 1, ShellTab.post => 2, ShellTab.messages => 3, ShellTab.profile => 4, _ => null }
      : switch (tab) { ShellTab.jobs => 0, ShellTab.work => 1, ShellTab.messages => 2, ShellTab.profile => 3, _ => null };

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;
    final isClient = user?.role == 'client';
    // A pushed screen asked for a tab (openShellTab): show it.
    ref.listen<ShellTab?>(shellTabRequestProvider, (_, tab) {
      final i = tab == null ? null : _indexOf(tab, client: isClient);
      if (i != null) _go(i);
    });
    final jobs = ref.watch(jobsProvider).valueOrNull ?? const [];
    final unread = ref.watch(unreadMessagesProvider);
    // "New" needs a record of what was already seen; the first load on this phone is the baseline, not news.
    final seen = ref.watch(seenProvider);
    final loadedJobs = ref.watch(jobsProvider).valueOrNull;
    if (seen.loaded && !seen.baselined && loadedJobs != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? ref.read(seenProvider.notifier).baseline(loadedJobs, client: isClient) : null);
    }
    final news = countNews(jobs, client: isClient, ownerId: user?.id, seen: seen);

    final List<Widget> screens;
    final List<KdTab> tabs;
    if (isClient) {
      // Contracts that need the client, plus applicants that arrived since the client last opened the job.
      final needs = ClientJobsTab.mine(jobs, user?.id).where((j) => contractNeedsYou(j, forClient: true)).length + news;
      screens = [ClientJobsTab(onPostJob: () => _go(2), onBrowseTalents: () => _go(1)), const BrowseTalentsScreen(), PostJobFlow(
          key: ValueKey('post-$_postRound'),
          onPosted: () => _go(0),
          onBrowseTalents: () => _go(1),
          onConfirmation: () => setState(() => _postConfirmed = true),
        ), const MessagesScreen(), const ClientProfileTab()];
      tabs = [
        KdTab(icon: Icons.work_outline_rounded, activeIcon: Icons.work_rounded, label: 'My jobs', badge: needs),
        const KdTab(icon: Icons.groups_outlined, activeIcon: Icons.groups_rounded, label: 'Talents'),
        const KdTab(icon: Icons.add_circle_outline_rounded, activeIcon: Icons.add_circle_rounded, label: 'Post'),
        KdTab(icon: Icons.chat_bubble_outline_rounded, activeIcon: Icons.chat_bubble_rounded, label: 'Messages', badge: unread),
        const KdTab(icon: Icons.person_outline_rounded, activeIcon: Icons.person_rounded, label: 'Profile'),
      ];
    } else {
      // Contracts that need the talent, plus a fresh "you were picked" not yet opened.
      final needs = WorkTab.mine(jobs).where((j) => contractNeedsYou(j, forClient: false)).length + news;
      final invited = ref.watch(jobsTabBadgeProvider);
      screens = [const JobFeedScreen(), WorkTab(onBrowseJobs: () => _go(0)), const MessagesScreen(), const TalentProfileTab()];
      tabs = [
        KdTab(icon: Icons.search_rounded, activeIcon: Icons.search_rounded, label: 'Jobs', badge: invited),
        KdTab(icon: Icons.assignment_outlined, activeIcon: Icons.assignment_rounded, label: 'Work', badge: needs),
        KdTab(icon: Icons.chat_bubble_outline_rounded, activeIcon: Icons.chat_bubble_rounded, label: 'Messages', badge: unread),
        const KdTab(icon: Icons.person_outline_rounded, activeIcon: Icons.person_rounded, label: 'Profile'),
      ];
    }

    return Scaffold(
      extendBody: true, // content scrolls under the floating tab bar
      body: SafeArea(bottom: false, child: IndexedStack(index: _index, children: screens)),
      bottomNavigationBar: KdTabBar(tabs: tabs, index: _index, onChanged: _go),
    );
  }
}
