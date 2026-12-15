import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../core/debug_log.dart';
import '../../data/models/job.dart';
import 'auth_provider.dart';

/// What this person has already looked at, so the tab bar can count what is NEW: a talent's fresh "you were picked",
/// a client's new applicants. The API has no "seen" state for either, so it is kept on this phone (the web app keeps
/// the same record in the browser); another device starts from its own baseline.
///   picks       job ids whose "you were picked, waiting for the client to pay" the talent has opened
///   applicants  per job, how many applicants the client had when they last opened it
///   baselined   true once the first load recorded what was already there, so an existing account is not flooded
class Seen {
  final Set<String> picks;
  final Map<String, int> applicants;
  final bool baselined;

  /// False until the stored record has been read: nothing is baselined or counted before then.
  final bool loaded;
  const Seen({this.picks = const {}, this.applicants = const {}, this.baselined = false, this.loaded = false});

  Seen copyWith({Set<String>? picks, Map<String, int>? applicants, bool? baselined}) =>
      Seen(picks: picks ?? this.picks, applicants: applicants ?? this.applicants, baselined: baselined ?? this.baselined, loaded: loaded);

  Map<String, dynamic> toJson() => {'picks': picks.toList(), 'applicants': applicants, 'baselined': baselined};

  factory Seen.fromJson(Map<String, dynamic> j) => Seen(
        picks: {for (final p in (j['picks'] as List? ?? const [])) p as String},
        applicants: {for (final e in (j['applicants'] as Map? ?? const {}).entries) e.key as String: (e.value as num).toInt()},
        baselined: j['baselined'] == true,
        loaded: true,
      );
}

/// A talent's pick that is news: chosen, and the client has not paid yet.
bool isFreshPick(Job j) => j.applicationStatus == JobApplicationStatus.accepted && j.contractStatus == ContractStatus.awaitingPayment;

/// Applicants a client can still act on: their own job, open, nobody picked.
bool _collectsApplicants(Job j, String? ownerId) => j.clientId == ownerId && !j.closed && j.awardedApplicationId == null;

/// New applicants on one job since the client last opened it. A job missing from the record after the baseline is
/// newer than it, so all its applicants are new.
int newApplicants(Job j, Seen seen) => seen.baselined ? (j.applicationCount - (seen.applicants[j.id] ?? 0)).clamp(0, 1 << 30) : 0;

/// New since last opened: picks waiting for payment (talent), applicants on open jobs (client).
int countNews(List<Job> jobs, {required bool client, required String? ownerId, required Seen seen}) {
  if (!seen.baselined) return 0;
  var n = 0;
  for (final j in jobs) {
    if (client) {
      if (_collectsApplicants(j, ownerId)) n += newApplicants(j, seen);
    } else if (isFreshPick(j) && !seen.picks.contains(j.id)) {
      n++;
    }
  }
  return n;
}

class SeenNotifier extends StateNotifier<Seen> {
  SeenNotifier(this._owner, {FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage(), super(const Seen()) {
    unawaited(_load());
  }
  final String? _owner;
  final FlutterSecureStorage _storage;
  String get _key => 'kd_seen_v1_$_owner';

  Future<void> _load() async {
    Seen next = const Seen(loaded: true);
    try {
      final raw = _owner == null ? null : await _storage.read(key: _key);
      if (raw != null) next = Seen.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (e) {
      // No storage (a test) or a broken value: start again from a fresh baseline.
      kdLog('badges', 'seen record not read ($e), starting fresh');
    }
    // A pick opened before the record was read (a push that launched the app) is not lost.
    if (_openedEarly.isNotEmpty) next = next.copyWith(picks: {...next.picks, ..._openedEarly});
    if (!mounted) return;
    if (_openedEarly.isNotEmpty) {
      _write(next);
    } else {
      state = next;
    }
    kdLog('badges', 'seen loaded owner=$_owner baselined=${next.baselined} picks=${next.picks.length} applicantJobs=${next.applicants.length}');
  }

  void _write(Seen next) {
    state = next;
    if (_owner == null) return;
    // Lives for this session if the phone cannot save it.
    unawaited(_storage.write(key: _key, value: jsonEncode(next.toJson())).catchError((Object e) => kdLog('badges', 'seen record not saved: $e')));
  }

  /// First load on this phone: what is already there is not news. Recorded once; then only real arrivals count.
  void baseline(List<Job> jobs, {required bool client}) {
    if (!state.loaded || state.baselined) return;
    final applicants = <String, int>{};
    final picks = <String>{};
    for (final j in jobs) {
      if (client && j.clientId == _owner) applicants[j.id] = j.applicationCount;
      if (!client && j.applicationStatus == JobApplicationStatus.accepted) picks.add(j.id);
    }
    kdLog('badges', 'baseline client=$client jobs=${jobs.length} picks=${picks.length} applicantJobs=${applicants.length}');
    _write(state.copyWith(picks: {...state.picks, ...picks}, applicants: {...applicants, ...state.applicants}, baselined: true));
  }

  final _openedEarly = <String>{};

  /// The talent opened a job they were picked for: its "picked" news has been seen.
  void markPickSeen(String jobId) {
    if (state.picks.contains(jobId)) return;
    if (!state.loaded) _openedEarly.add(jobId);
    kdLog('badges', 'pick seen job=$jobId');
    _write(state.copyWith(picks: {...state.picks, jobId}));
  }

  /// The client opened a job: every applicant it has now has been seen.
  void markApplicantsSeen(String jobId, int count) {
    final before = state.applicants[jobId];
    if (before == count) return;
    kdLog('badges', 'applicants seen job=$jobId before=${before ?? 'none'} now=$count');
    _write(state.copyWith(applicants: {...state.applicants, jobId: count}));
  }
}

/// The one place that decides a pick has been seen: the screens that show it call this when they load (the contract
/// screen, and the job page that says "You were selected"), so it clears however they were reached: the Work tab, a
/// push, Messages, a job link.
void notePickOpened(WidgetRef ref, Job job) {
  if (job.applicationStatus != JobApplicationStatus.accepted || ref.read(seenProvider).picks.contains(job.id)) return;
  final seen = ref.read(seenProvider.notifier);
  // After this frame: a provider must not change while a screen is being built.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (seen.mounted) seen.markPickSeen(job.id);
  });
}

final seenProvider = StateNotifierProvider<SeenNotifier, Seen>((ref) => SeenNotifier(ref.watch(authProvider.select((s) => s.user?.id))));
