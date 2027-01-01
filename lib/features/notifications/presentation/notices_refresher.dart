import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/features/notifications/application/notification_provider.dart';

/// Reads the account's newest notices again while the website stays open (PROD-206).
///
/// HQ and the agents leave it open all day. The notices were read once, when it was opened, so the number in the menu and
/// the red strip never told of anything that came later: a card that runs low at noon would have waited for the next
/// morning. Now they are read every [every], and when another page is opened, if the last look is older than [atLeast].
class NoticesRefresher extends ConsumerStatefulWidget {
  const NoticesRefresher({super.key, required this.location, required this.child});

  /// The page that is open.
  final String location;
  final Widget child;

  static const every = Duration(minutes: 5);
  static const atLeast = Duration(minutes: 1);

  @override
  ConsumerState<NoticesRefresher> createState() => _NoticesRefresherState();
}

class _NoticesRefresherState extends ConsumerState<NoticesRefresher> {
  late final Timer _timer;
  final _sinceLast = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(NoticesRefresher.every, (_) => _readAgain());
  }

  @override
  void didUpdateWidget(NoticesRefresher old) {
    super.didUpdateWidget(old);
    if (widget.location == old.location || _sinceLast.elapsed < NoticesRefresher.atLeast) return;
    // Not while the pages are being built: the menu watches what this changes.
    WidgetsBinding.instance.addPostFrameCallback((_) => _readAgain());
  }

  void _readAgain() {
    if (!mounted) return;
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) return; // nobody is looking
    _sinceLast.reset();
    ref.invalidate(inboxHeadProvider);
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
