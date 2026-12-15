import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/debug_log.dart';
import '../../data/api_client.dart';
import '../../data/models/discovery.dart';
import '../../data/models/job.dart';
import 'auth_provider.dart';
import 'jobs_provider.dart';

String _qs(Map<String, String> q) => q.isEmpty ? '' : '?${q.entries.map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}').join('&')}';

// ── The feed (talent) ────────────────────────────────────

final feedFiltersProvider = StateProvider<FeedFilters>((ref) => const FeedFilters());

class FeedState {
  final List<Job> jobs;
  final String? nextCursor;
  final bool loadingMore;
  final String? moreError;
  const FeedState({required this.jobs, required this.nextCursor, this.loadingMore = false, this.moreError});
  FeedState copyWith({List<Job>? jobs, String? nextCursor, bool? loadingMore, Object? moreError = _keep}) => FeedState(
    jobs: jobs ?? this.jobs,
    nextCursor: nextCursor ?? this.nextCursor,
    loadingMore: loadingMore ?? this.loadingMore,
    moreError: identical(moreError, _keep) ? this.moreError : moreError as String?,
  );
  static const _keep = Object();
}

/// The server-filtered, paged job feed. Rebuilds when the filters change; `loadMore` follows the cursor.
class FeedNotifier extends AsyncNotifier<FeedState> {
  @override
  Future<FeedState> build() async {
    ref.watch(authProvider.select((s) => s.user?.id));
    final filters = ref.watch(feedFiltersProvider);
    return _page(filters, null, const []);
  }

  Future<FeedState> _page(FeedFilters filters, String? cursor, List<Job> before) async {
    final data = await ApiClient.instance.get('/jobs${_qs(filters.toQuery(cursor: cursor))}') as Map<String, dynamic>;
    final jobs = [for (final j in data['jobs'] as List) Job.fromJson(j as Map<String, dynamic>)];
    return FeedState(jobs: [...before, ...jobs], nextCursor: data['nextCursor'] as String?);
  }

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || current.nextCursor == null || current.loadingMore) return;
    state = AsyncData(current.copyWith(loadingMore: true, moreError: null));
    try {
      final next = await _page(ref.read(feedFiltersProvider), current.nextCursor, current.jobs);
      state = AsyncData(next);
    } on ApiException catch (e) {
      state = AsyncData(current.copyWith(loadingMore: false, moreError: e.message));
    }
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }
}

final feedProvider = AsyncNotifierProvider<FeedNotifier, FeedState>(FeedNotifier.new);

final jobDetailProvider = FutureProvider.family<JobDetailData, String>((ref, id) async {
  final data = await ApiClient.instance.get('/jobs/$id') as Map<String, dynamic>;
  return JobDetailData.fromJson(data);
});

// ── Saved searches, invitations, shortlist asks (talent) ──

final savedSearchesProvider = FutureProvider<List<SavedSearch>>((ref) async {
  ref.watch(authProvider.select((s) => s.user?.id));
  final data = await ApiClient.instance.get('/users/me/saved-searches') as Map<String, dynamic>;
  return [for (final s in data['searches'] as List) SavedSearch.fromJson(s as Map<String, dynamic>)];
});

final invitationsProvider = FutureProvider<List<InvitationItem>>((ref) async {
  ref.watch(authProvider.select((s) => s.user?.id));
  final data = await ApiClient.instance.get('/users/me/invitations') as Map<String, dynamic>;
  return [for (final i in data['invitations'] as List) InvitationItem.fromJson(i as Map<String, dynamic>)];
});

final shortlistAsksProvider = FutureProvider<List<ShortlistAsk>>((ref) async {
  ref.watch(authProvider.select((s) => s.user?.id));
  final data = await ApiClient.instance.get('/users/me/shortlist-asks') as Map<String, dynamic>;
  return [for (final a in data['asks'] as List) ShortlistAsk.fromJson(a as Map<String, dynamic>)];
});

/// The talent's Jobs tab badge: open invitations not yet applied to, and shortlist asks waiting for an answer.
/// A failed request is a missing badge, never an error.
final jobsTabBadgeProvider = Provider<int>((ref) {
  final invites = ref.watch(invitationsProvider).valueOrNull?.where((i) => i.waitingOnYou).length ?? 0;
  final asks = ref.watch(shortlistAsksProvider).valueOrNull?.where((a) => a.available == null).length ?? 0;
  return invites + asks;
});

// ── The post-a-job form (client) ─────────────────────────

/// The brief fields for a skill and type, from the server so the form always matches what it will accept.
final briefSpecProvider = FutureProvider.family<BriefSpec, String>((ref, key) async {
  final parts = key.split('|');
  final data = await ApiClient.instance.get('/briefs/spec?skill=${parts[0]}&type=${parts[1]}') as Map<String, dynamic>;
  return BriefSpec.fromJson(data['spec'] as Map<String, dynamic>);
});

// ── Browse talents (client) ──────────────────────────────

final talentFiltersProvider = StateProvider<TalentFilters>((ref) => const TalentFilters());

class TalentsState {
  final List<TalentCard> talents;
  final String? nextCursor;
  final bool loadingMore;
  const TalentsState({required this.talents, required this.nextCursor, this.loadingMore = false});
}

class TalentsNotifier extends AsyncNotifier<TalentsState> {
  @override
  Future<TalentsState> build() async {
    ref.watch(authProvider.select((s) => s.user?.id));
    return _page(ref.watch(talentFiltersProvider), null, const []);
  }

  Future<TalentsState> _page(TalentFilters f, String? cursor, List<TalentCard> before) async {
    final data = await ApiClient.instance.get('/talents${_qs(f.toQuery(cursor: cursor))}') as Map<String, dynamic>;
    return TalentsState(talents: [...before, for (final t in data['talents'] as List) TalentCard.fromJson(t as Map<String, dynamic>)], nextCursor: data['nextCursor'] as String?);
  }

  Future<void> loadMore() async {
    final c = state.valueOrNull;
    if (c == null || c.nextCursor == null || c.loadingMore) return;
    state = AsyncData(TalentsState(talents: c.talents, nextCursor: c.nextCursor, loadingMore: true));
    try {
      state = AsyncData(await _page(ref.read(talentFiltersProvider), c.nextCursor, c.talents));
    } on ApiException {
      state = AsyncData(TalentsState(talents: c.talents, nextCursor: c.nextCursor));
    }
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }
}

final talentsProvider = AsyncNotifierProvider<TalentsNotifier, TalentsState>(TalentsNotifier.new);

/// Whether anyone is verified in a skill yet. The API has no count, so this reads the browse list with limit=1 (as the
/// web app does): an empty answer means nobody could apply to a job in this skill today. Only "none yet" is ever said.
final skillHasTalentsProvider = FutureProvider.family<bool, String>((ref, skillKey) async {
  ref.watch(authProvider.select((s) => s.user?.id));
  final data = await ApiClient.instance.get('/talents?skill=${Uri.encodeQueryComponent(skillKey)}&limit=1') as Map<String, dynamic>;
  final any = (data['talents'] as List).isNotEmpty;
  kdLog('post', 'skill=$skillKey verified talents: ${any ? 'at least one' : 'none'}');
  return any;
});

final talentProfileViewProvider = FutureProvider.family<TalentProfileView, String>((ref, id) async {
  final data = await ApiClient.instance.get('/talents/$id') as Map<String, dynamic>;
  return TalentProfileView.fromJson(data);
});

final savedTalentsProvider = FutureProvider<List<TalentCard>>((ref) async {
  ref.watch(authProvider.select((s) => s.user?.id));
  final data = await ApiClient.instance.get('/users/me/saved-talents') as Map<String, dynamic>;
  return [for (final t in data['talents'] as List) TalentCard.fromJson(t as Map<String, dynamic>)];
});

class ShortlistsData {
  final List<ShortlistRequestView> requests;
  final ShortlistPromise promise;
  const ShortlistsData({required this.requests, required this.promise});
}

final shortlistsProvider = FutureProvider<ShortlistsData>((ref) async {
  ref.watch(authProvider.select((s) => s.user?.id));
  final data = await ApiClient.instance.get('/shortlists') as Map<String, dynamic>;
  return ShortlistsData(
    requests: [for (final r in data['requests'] as List) ShortlistRequestView.fromJson(r as Map<String, dynamic>)],
    promise: ShortlistPromise.fromJson(data['promise'] as Map<String, dynamic>),
  );
});

final shortlistPromiseProvider = FutureProvider<ShortlistPromise>((ref) async {
  final data = await ApiClient.instance.get('/shortlists/promise') as Map<String, dynamic>;
  return ShortlistPromise.fromJson(data);
});

// ── Applicants (client) ──────────────────────────────────

class ApplicantsData {
  final List<JobApplication> applications;
  final ApplicantCap? cap;
  const ApplicantsData({required this.applications, required this.cap});
}

final applicantsProvider = FutureProvider.autoDispose.family<ApplicantsData, String>((ref, jobId) async {
  final data = await ApiClient.instance.get('/jobs/$jobId/applications') as Map<String, dynamic>;
  return ApplicantsData(
    applications: [for (final a in data['applications'] as List) JobApplication.fromJson(a as Map<String, dynamic>)],
    cap: data['cap'] == null ? null : ApplicantCap.fromJson(data['cap'] as Map<String, dynamic>),
  );
});

// ── Inviting from anywhere (client) ─────────────────────

/// One invitation a client sent on a job, as GET /jobs/:id/invitations reports it.
class SentInvitation {
  final String talentId;
  final String status;
  final DateTime expiresAt;
  const SentInvitation({required this.talentId, required this.status, required this.expiresAt});

  /// Pending and not run out: the talent can still answer it.
  bool get open => status == 'pending' && expiresAt.isAfter(DateTime.now());
}

/// The invitations a client sent on one of their jobs.
final jobInvitationsProvider = FutureProvider.family<List<SentInvitation>, String>((ref, jobId) async {
  final data = await ApiClient.instance.get('/jobs/$jobId/invitations') as Map<String, dynamic>;
  return [
    for (final i in data['invitations'] as List)
      SentInvitation(
        talentId: ((i as Map<String, dynamic>)['talent'] as Map<String, dynamic>)['id'] as String,
        status: i['status'] as String,
        expiresAt: DateTime.parse(i['expiresAt'] as String),
      ),
  ];
});

/// How many of the client's newest open jobs are checked, as the web app does: a client rarely has more open at once.
const inviteJobsChecked = 8;

/// A client's job a talent could be invited to, and where that talent already stands on it.
class InviteOption {
  final Job job;

  /// A pending invitation to this talent on this job, still open.
  final SentInvitation? invited;

  /// The talent already applied: inviting would say nothing new.
  final bool applied;
  const InviteOption({required this.job, this.invited, this.applied = false});
  bool get canInvite => invited == null && !applied;
}

/// The client's open jobs that take applications (a skill, live, nobody picked), newest first.
List<Job> invitableJobs(List<Job> jobs, String? clientId) => [
      for (final j in jobs)
        if (j.clientId == clientId && !j.closed && j.awardedApplicationId == null && j.isStructured && !j.heldForScreening && !j.needsChange) j,
    ]..sort((a, b) => b.postedAt.compareTo(a.postedAt));

/// For one talent: each of the client's open jobs, and whether this talent was already invited to it or applied.
/// The API has no "invited by me" on a talent, so it is read from each job's invitations and applicants.
final inviteOptionsProvider = FutureProvider.autoDispose.family<List<InviteOption>, String>((ref, talentId) async {
  final clientId = ref.watch(authProvider.select((s) => s.user?.id));
  final jobs = invitableJobs(await ref.watch(jobsProvider.future), clientId).take(inviteJobsChecked).toList();
  final out = <InviteOption>[];
  for (final j in jobs) {
    final invites = await ref.watch(jobInvitationsProvider(j.id).future);
    final apps = await ref.watch(applicantsProvider(j.id).future);
    final invited = invites.where((i) => i.talentId == talentId && i.open).firstOrNull;
    final applied = apps.applications.any((a) => a.talentId == talentId);
    out.add(InviteOption(job: j, invited: invited, applied: applied));
  }
  kdLog('invite', 'options talent=$talentId jobs=${jobs.length} invited=${out.where((o) => o.invited != null).length} applied=${out.where((o) => o.applied).length}');
  return out;
});

// ── Actions ──────────────────────────────────────────────

class DiscoveryActions {
  final Ref _ref;
  DiscoveryActions(this._ref);
  ApiClient get _api => ApiClient.instance;

  /// A structured post (S3). Returns the job and whether it was held for screening, with the reason.
  Future<({Job job, bool held, String? reason})> postJob(Map<String, dynamic> body) async {
    final data = await _api.post('/jobs', body: body) as Map<String, dynamic>;
    await _ref.read(jobsProvider.notifier).refresh();
    return (job: Job.fromJson(data['job'] as Map<String, dynamic>), held: data['heldForScreening'] as bool? ?? false, reason: data['screeningReason'] as String?);
  }

  /// Edits a post. A turned-down post goes back to screening; `resubmitted` says so.
  Future<({Job job, bool resubmitted})> editJob(String id, Map<String, dynamic> body) async {
    final data = await _api.patch('/jobs/$id', body: body) as Map<String, dynamic>;
    await _ref.read(jobsProvider.notifier).refresh();
    return (job: Job.fromJson(data['job'] as Map<String, dynamic>), resubmitted: data['resubmitted'] as bool? ?? false);
  }

  Future<void> apply(String jobId, {required int revision, required String answer, required List<Map<String, String>> pieces, required List<String> screeningAnswers}) async {
    await _api.post('/jobs/$jobId/apply', body: {'revision': revision, 'answer': answer, 'pieces': pieces, 'screeningAnswers': screeningAnswers});
    _ref.invalidate(jobDetailProvider(jobId));
    _ref.invalidate(invitationsProvider);
    await _ref.read(jobsProvider.notifier).refresh();
  }

  Future<void> saveSearch(String name, FeedFilters filters) async {
    await _api.post('/users/me/saved-searches', body: {'name': name, 'filters': filters.toSavedFilters(), 'alerts': true});
    _ref.invalidate(savedSearchesProvider);
  }

  /// Puts back a search that was just deleted (the Undo on its toast).
  Future<void> restoreSearch(SavedSearch s) async {
    await _api.post('/users/me/saved-searches', body: {'name': s.name, 'filters': s.filters, 'alerts': s.alerts});
    _ref.invalidate(savedSearchesProvider);
  }

  Future<void> setSearchAlerts(String id, bool on) async {
    await _api.patch('/users/me/saved-searches/$id', body: {'alerts': on});
    _ref.invalidate(savedSearchesProvider);
  }

  Future<void> deleteSearch(String id) async {
    await _api.delete('/users/me/saved-searches/$id');
    _ref.invalidate(savedSearchesProvider);
  }

  Future<void> respondInvitation(String id, {required bool accept}) async {
    await _api.post('/users/me/invitations/$id/respond', body: {'accept': accept});
    _ref.invalidate(invitationsProvider);
  }

  Future<void> answerAsk(String itemId, {required bool available}) async {
    await _api.post('/users/me/shortlist-asks/$itemId', body: {'available': available});
    _ref.invalidate(shortlistAsksProvider);
  }

  Future<void> invite(String jobId, String talentId, {String? message}) async {
    await _api.post('/jobs/$jobId/invitations', body: {'talentId': talentId, if (message != null && message.trim().isNotEmpty) 'message': message.trim()});
    // "Invited to <job>" shows at once wherever this talent appears, and the job is not offered again.
    _ref.invalidate(jobInvitationsProvider(jobId));
  }

  Future<void> setSaved(String talentId, {required bool saved}) async {
    if (saved) {
      await _api.post('/talents/$talentId/save');
    } else {
      await _api.delete('/talents/$talentId/save');
    }
    _ref.invalidate(savedTalentsProvider);
    _ref.invalidate(talentProfileViewProvider(talentId));
  }

  Future<void> requestShortlist(Map<String, dynamic> body) async {
    await _api.post('/shortlists', body: body);
    _ref.invalidate(shortlistsProvider);
  }

  Future<void> shortlistApplicant(String jobId, String applicationId, {required bool on}) async {
    await _api.post('/jobs/$jobId/applications/$applicationId/shortlist', body: {'shortlisted': on});
    _ref.invalidate(applicantsProvider(jobId));
  }

  Future<void> declineApplicant(String jobId, String applicationId) async {
    await _api.post('/jobs/$jobId/applications/$applicationId/decline');
    _ref.invalidate(applicantsProvider(jobId));
  }

  Future<void> reopen(String jobId) async {
    await _api.post('/jobs/$jobId/reopen');
    _ref.invalidate(applicantsProvider(jobId));
    _ref.invalidate(jobDetailProvider(jobId));
  }
}

final discoveryActionsProvider = Provider<DiscoveryActions>((ref) => DiscoveryActions(ref));

// ── What a conversation is about ─────────────────────────

/// One job between the two people in a conversation, with where it stands for the viewer.
class PairJob {
  final Job job;
  final String status;

  /// 'ok' picked, 'brand' something for the viewer to read, 'warn' waiting on the other person, 'plain' over.
  final String tone;
  const PairJob({required this.job, required this.status, required this.tone});
}

/// The talent's side: jobs from this client they applied to, were picked for, or are invited to.
List<PairJob> talentPairJobs(String clientId, List<Job> mine, List<InvitationItem> invites) {
  final out = <String, PairJob>{};
  for (final j in mine) {
    if (j.clientId != clientId || j.applicationStatus == JobApplicationStatus.notApplied) continue;
    out[j.id] = switch (j.applicationStatus) {
      JobApplicationStatus.accepted => PairJob(job: j, status: 'You were picked', tone: 'ok'),
      JobApplicationStatus.rejected => PairJob(job: j, status: 'Not picked this time', tone: 'plain'),
      _ => PairJob(job: j, status: 'You applied', tone: 'warn'),
    };
  }
  for (final i in invites) {
    if (i.job.clientId != clientId || out.containsKey(i.job.id)) continue;
    final left = i.open ? _left(i.expiresAt) : null;
    out[i.job.id] = left != null
        ? PairJob(job: i.job, status: 'Invited you · open for $left', tone: 'brand')
        : PairJob(job: i.job, status: i.status == 'declined' ? 'You said no to the invitation' : 'The invitation ran out', tone: 'plain');
  }
  return out.values.toList();
}

String? _left(DateTime until) {
  final d = until.difference(DateTime.now());
  if (d.isNegative) return null;
  if (d.inHours >= 24) return '${d.inDays} day${d.inDays == 1 ? '' : 's'}';
  if (d.inHours >= 1) return '${d.inHours}h';
  return '${d.inMinutes.clamp(1, 59)} min';
}

/// For a conversation: the jobs between the viewer and [otherId]. The conversations API does not name a job, so it is
/// read from the lists the app already has: the talent's own jobs and invitations, or the client's newest jobs with
/// their applicants and invitations. Empty while loading or when it cannot be read; the thread works without it.
final pairJobsProvider = FutureProvider.autoDispose.family<List<PairJob>, String>((ref, otherId) async {
  final me = ref.watch(authProvider.select((s) => s.user));
  final jobs = await ref.watch(jobsProvider.future);
  if (me?.role == 'talent') {
    final invites = await ref.watch(invitationsProvider.future).catchError((Object _) => <InvitationItem>[]);
    return talentPairJobs(otherId, jobs, invites);
  }
  final mine = [for (final j in jobs) if (j.clientId == me?.id && j.isStructured) j]..sort((a, b) => b.postedAt.compareTo(a.postedAt));
  final out = <PairJob>[];
  for (final j in mine.take(inviteJobsChecked)) {
    final apps = await ref.watch(applicantsProvider(j.id).future);
    final app = apps.applications.where((a) => a.talentId == otherId).firstOrNull;
    if (app != null) {
      out.add(switch (app.status) {
        'selected' => PairJob(job: j, status: 'You picked them', tone: 'ok'),
        'notSelected' || 'declined' => PairJob(job: j, status: 'Not picked', tone: 'plain'),
        _ => PairJob(job: j, status: 'They applied', tone: 'brand'),
      });
      continue;
    }
    final invites = await ref.watch(jobInvitationsProvider(j.id).future);
    final inv = invites.where((i) => i.talentId == otherId).firstOrNull;
    if (inv == null) continue;
    final left = inv.open ? _left(inv.expiresAt) : null;
    out.add(PairJob(job: j, status: left != null ? 'Invited · open for $left' : inv.status == 'declined' ? 'They said no' : 'The invitation ran out', tone: left != null ? 'warn' : 'plain'));
  }
  return out;
});
