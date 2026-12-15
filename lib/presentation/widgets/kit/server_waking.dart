import 'dart:async';

import 'package:flutter/material.dart';
import '../../../core/constants/app_dimensions.dart';
import '../contract/contract_parts.dart';
import 'kd_button.dart';
import 'kd_card.dart';

/// After this long without an answer, the person is told the server may be waking up.
const wakingNoteAfter = Duration(seconds: 4);

/// The calm note while a request waits on a sleeping server. Shows nothing until [active] has lasted [wakingNoteAfter],
/// and goes as soon as it stops, so a quick answer never flashes it.
class WakingNote extends StatefulWidget {
  final bool active;

  /// Space above the note when it shows, so the screen does not carry an empty gap while it is hidden.
  final double top;
  const WakingNote({super.key, required this.active, this.top = 12});

  @override
  State<WakingNote> createState() => _WakingNoteState();
}

class _WakingNoteState extends State<WakingNote> {
  Timer? _timer;
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void didUpdateWidget(WakingNote old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _arm();
  }

  void _arm() {
    _timer?.cancel();
    _slow = false;
    if (widget.active) _timer = Timer(wakingNoteAfter, () => mounted ? setState(() => _slow = true) : null);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_slow || !widget.active) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: widget.top),
      child: Semantics(
        liveRegion: true,
        child: const NoticeCard(
          tone: KdTone.plain,
          icon: Icons.hourglass_top_rounded,
          title: 'Getting things ready',
          body: 'When the app hasn\'t been used for a while, it can take up to a minute to answer. Keep this screen open.',
        ),
      ),
    );
  }
}

/// No answer at all: said without blaming anyone, everything typed is kept, and the same thing can be sent again.
class UnreachableNote extends StatelessWidget {
  final String title;
  final String body;
  final Future<void> Function() onRetry;
  const UnreachableNote({
    super.key,
    required this.title,
    required this.onRetry,
    this.body = 'We didn\'t get an answer. The service may still be starting up, or your connection dropped. Everything you typed is kept.',
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: NoticeCard(
        tone: KdTone.bad,
        icon: Icons.wifi_off_rounded,
        title: title,
        body: body,
        actions: [KdButton(label: 'Try again', busyLabel: 'Trying', variant: KdButtonVariant.soft, height: AppDimensions.buttonHeightSm, onPressed: onRetry)],
      ),
    );
  }
}
