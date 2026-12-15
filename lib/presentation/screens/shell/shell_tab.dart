import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The shell's tabs, by what they are rather than where they sit (the order differs by role).
enum ShellTab { jobs, work, myJobs, talents, post, messages, profile }

/// A request from a pushed screen to show a tab (a verified result's "Find jobs", a confirmation's "Browse talents").
/// The shell listens and switches tab. Each request first clears the last one, so asking for the same tab twice still
/// counts as a change.
final shellTabRequestProvider = StateProvider<ShellTab?>((ref) => null);

/// Closes every pushed screen and shows [tab] in the shell underneath.
void openShellTab(BuildContext context, WidgetRef ref, ShellTab tab) {
  ref.read(shellTabRequestProvider.notifier)
    ..state = null
    ..state = tab;
  Navigator.of(context).popUntil((route) => route.isFirst);
}
