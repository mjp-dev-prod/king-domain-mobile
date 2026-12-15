import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:king_domain/core/theme/app_theme.dart';
import 'package:king_domain/data/models/discovery.dart';
import 'package:king_domain/data/models/job.dart';
import 'package:king_domain/presentation/providers/discovery_provider.dart';
import 'package:king_domain/presentation/providers/seen_provider.dart';
import 'package:king_domain/data/models/contract_history.dart';
import 'package:king_domain/data/models/talent_profile.dart';
import 'package:king_domain/presentation/providers/jobs_provider.dart';
import 'package:king_domain/presentation/providers/talent_profile_provider.dart';
import 'package:king_domain/presentation/screens/contracts/contract_detail_screen.dart';
import 'package:king_domain/presentation/screens/discovery/invite_picker.dart';
import 'package:king_domain/presentation/screens/shell/app_shell.dart';
import 'package:king_domain/presentation/widgets/kit/server_waking.dart';

Job _job(String id, {String client = 'c1', int applicants = 0, String? mine, String? contract, String? skill = 'video_editing', bool closed = false, String title = 'A job'}) => Job.fromJson({
      'id': id,
      'title': title,
      'category': 'design',
      'description': 'x',
      'budget': 20000,
      'createdAt': '2026-12-01T00:00:00Z',
      'client': {'id': client, 'fullName': 'Client'},
      'applicationCount': applicants,
      'myApplicationStatus': ?mine,
      if (contract != null) 'contract': {'status': contract},
      'skillKey': ?skill,
      if (closed) 'closedAt': '2026-12-02T00:00:00Z',
    });

class _Jobs extends JobsNotifier {
  _Jobs(this.jobs);
  final List<Job> jobs;
  @override
  Future<List<Job>> build() async => jobs;
}

/// Storage whose read answers only when the test says, to open a pick before the record is read.
class _SlowStorage extends FlutterSecureStorage {
  _SlowStorage();
  final readDone = Completer<String?>();
  final written = <String, String?>{};
  @override
  Future<String?> read({required String key, IOSOptions? iOptions, AndroidOptions? aOptions, LinuxOptions? lOptions, WebOptions? webOptions, MacOsOptions? mOptions, WindowsOptions? wOptions}) => readDone.future;
  @override
  Future<void> write({required String key, required String? value, IOSOptions? iOptions, AndroidOptions? aOptions, LinuxOptions? lOptions, WebOptions? webOptions, MacOsOptions? mOptions, WindowsOptions? wOptions}) async => written[key] = value;
}

class _Profile extends TalentProfileNotifier {
  @override
  Future<TalentProfile> build() async => const TalentProfile(payoutAccount: PayoutAccount(accountName: 'ADA OBI', accountNumberLast4: '6789'));
}

TalentCard _talent() => TalentCard.fromJson({'id': 't1', 'fullName': 'Tunde Bello'});

void main() {
  group('what is new on the tab bar', () {
    test('nothing counts until the first load is recorded as already seen', () {
      final jobs = [_job('j1', applicants: 3)];
      expect(countNews(jobs, client: true, ownerId: 'c1', seen: const Seen(loaded: true)), 0);
    });

    test('a client sees applicants that arrived since they last opened the job, on open jobs only', () {
      final seen = const Seen(loaded: true, baselined: true, applicants: {'j1': 2, 'j2': 1});
      final jobs = [_job('j1', applicants: 5), _job('j2', applicants: 4, closed: true), _job('j3', applicants: 2)];
      // j1: 3 new; j2 is closed; j3 is newer than the record, so both its applicants are new.
      expect(countNews(jobs, client: true, ownerId: 'c1', seen: seen), 5);
      expect(newApplicants(jobs.first, seen), 3);
    });

    test('a talent sees a fresh pick until they open it', () {
      final picked = _job('j1', mine: 'selected', contract: 'awaitingPayment');
      final paid = _job('j2', mine: 'selected', contract: 'funded');
      expect(isFreshPick(picked), isTrue);
      expect(isFreshPick(paid), isFalse);
      expect(countNews([picked, paid], client: false, ownerId: 't1', seen: const Seen(loaded: true, baselined: true)), 1);
      expect(countNews([picked, paid], client: false, ownerId: 't1', seen: const Seen(loaded: true, baselined: true, picks: {'j1'})), 0);
    });

    test('an invitation already applied to no longer waits on the talent', () {
      final at = DateTime.now().add(const Duration(hours: 10)).toIso8601String();
      InvitationItem inv(String? mine) => InvitationItem.fromJson({'id': 'i1', 'status': 'pending', 'expiresAt': at, 'job': {..._jobJson(), 'myApplicationStatus': ?mine}});
      expect(inv(null).waitingOnYou, isTrue);
      expect(inv('pending').waitingOnYou, isFalse);
    });
  });

  group('a pick is seen wherever it is opened', () {
    testWidgets('the contract screen marks a fresh pick seen when it loads, however it was reached', (tester) async {
      final pick = _job('j1', mine: 'selected', contract: 'awaitingPayment');
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          seenProvider.overrideWith((ref) => SeenNotifier('t1', storage: _SlowStorage()..readDone.complete(null))),
          jobsProvider.overrideWith(() => _Jobs([pick])),
          talentProfileProvider.overrideWith(_Profile.new),
          contractHistoryProvider('j1').overrideWith((ref) async => const ContractHistory()),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
          home: const ContractDetailScreen(jobId: 'j1'),
        ),
      ));
      final container = ProviderScope.containerOf(tester.element(find.byType(ContractDetailScreen)));
      expect(container.read(seenProvider).picks, isEmpty);
      await tester.pumpAndSettle();
      expect(container.read(seenProvider).picks, contains('j1'));
      expect(countNews([pick], client: false, ownerId: null, seen: container.read(seenProvider).copyWith(baselined: true)), 0);
    });

    test('a pick opened before the stored record was read (a push that launched the app) is kept and saved', () async {
      final storage = _SlowStorage();
      final seen = SeenNotifier('t1', storage: storage);
      seen.markPickSeen('j1');
      storage.readDone.complete('{"picks":["j0"],"applicants":{},"baselined":true}');
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(seen.state.loaded, isTrue);
      expect(seen.state.picks, {'j0', 'j1'});
      expect(storage.written['kd_seen_v1_t1'], contains('j1'));
      seen.dispose();
    });
  });

  group('the Post tab after a post was sent', () {
    test('leaving the confirmation, or tapping Post again, starts a fresh post; a form being typed is never reset', () {
      expect(postTabShouldReset(confirmed: true, from: 2, to: 0, postIndex: 2), isTrue, reason: 'See my jobs, or another tab');
      expect(postTabShouldReset(confirmed: true, from: 2, to: 2, postIndex: 2), isTrue, reason: 'Post tapped again');
      expect(postTabShouldReset(confirmed: false, from: 2, to: 0, postIndex: 2), isFalse, reason: 'nothing sent: keep what is typed');
      expect(postTabShouldReset(confirmed: false, from: 2, to: 2, postIndex: 2), isFalse);
    });
  });

  group('inviting from anywhere', () {
    test('only open jobs that take applications are offered', () {
      final jobs = [_job('a'), _job('b', closed: true), _job('c', skill: null), _job('d', client: 'other'), _job('e', contract: 'funded')];
      expect(invitableJobs(jobs, 'c1').map((j) => j.id), ['a', 'e']);
    });

    test('says which job they were invited to and how long is left', () {
      final until = DateTime.now().add(const Duration(hours: 30));
      final text = invitedText([InviteOption(job: _job('a', title: 'Reel edit'), invited: SentInvitation(talentId: 't1', status: 'pending', expiresAt: until))]);
      expect(text, startsWith('Invited to Reel edit · 1 day'));
      expect(invitedText([InviteOption(job: _job('a'))]), isNull);
    });

    Future<void> openPicker(WidgetTester tester, List<InviteOption> options) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [inviteOptionsProvider.overrideWith((ref, id) async => options)],
        child: MaterialApp(
          theme: AppTheme.theme,
          home: Consumer(builder: (context, ref, _) => Scaffold(body: Center(child: TextButton(onPressed: () => showInvitePicker(context, ref, talent: _talent()), child: const Text('open'))))),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('with no open job, the client is led to post one', (tester) async {
      await openPicker(tester, const []);
      expect(find.text('Post a job first'), findsOneWidget);
      expect(find.text('Post a job'), findsOneWidget);
    });

    testWidgets('a job they were already invited to or applied to is shown but not offered again', (tester) async {
      final until = DateTime.now().add(const Duration(hours: 5));
      await openPicker(tester, [
        InviteOption(job: _job('a', title: 'Reel edit')),
        InviteOption(job: _job('b', title: 'Logo'), invited: SentInvitation(talentId: 't1', status: 'pending', expiresAt: until)),
        InviteOption(job: _job('c', title: 'Poster'), applied: true),
      ]);
      expect(find.text('Invite'), findsOneWidget);
      expect(find.textContaining('Invited · 4h'), findsOneWidget);
      expect(find.text('Already applied'), findsOneWidget);
    });
  });

  group('a sleeping server', () {
    testWidgets('the waking note appears only after a few seconds, and goes when the answer comes', (tester) async {
      Widget app(bool active) => MaterialApp(theme: AppTheme.theme, home: Scaffold(body: WakingNote(active: active)));
      await tester.pumpWidget(app(true));
      expect(find.text('Getting things ready'), findsNothing);
      await tester.pump(wakingNoteAfter + const Duration(milliseconds: 100));
      expect(find.text('Getting things ready'), findsOneWidget);
      await tester.pumpWidget(app(false));
      expect(find.text('Getting things ready'), findsNothing);
    });

    testWidgets('no answer at all says so calmly and offers Try again', (tester) async {
      var tries = 0;
      await tester.pumpWidget(MaterialApp(theme: AppTheme.theme, home: Scaffold(body: UnreachableNote(title: "Couldn't sign in", onRetry: () async => tries++))));
      expect(find.textContaining('Everything you typed is kept'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(tries, 1);
    });
  });
}

Map<String, dynamic> _jobJson() => {'id': 'j9', 'title': 'Invited job', 'category': 'design', 'description': 'x', 'budget': 1000, 'createdAt': '2026-12-01T00:00:00Z', 'client': {'id': 'c1'}};
