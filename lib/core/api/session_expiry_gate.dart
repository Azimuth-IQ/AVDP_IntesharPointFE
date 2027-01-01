import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/core/api/session_invalidation.dart';
import 'package:inteshar/core/auth/jwt_expiry.dart';
import 'package:inteshar/core/storage/session_storage.dart';

/// B-151: a POS or browser tab left open past its session's life ends the session the moment it comes back to the
/// foreground, not on the first failing tap. Every other end (a 401, the working hours) is seen by the API layer.
///
/// The sign-in page says why the session ended. A window used to, pushed from here: the router took it away together
/// with the page under it, and nobody ever read it (PROD-182).
class SessionExpiryGate extends ConsumerStatefulWidget {
  final Widget child;
  const SessionExpiryGate({super.key, required this.child});

  @override
  ConsumerState<SessionExpiryGate> createState() => _SessionExpiryGateState();
}

class _SessionExpiryGateState extends ConsumerState<SessionExpiryGate> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _endIfExpired();
  }

  Future<void> _endIfExpired() async {
    // Taken before the first wait (PROD-182). Erasing takes a moment on a slow terminal, and a gate that had been replaced
    // in that moment told nobody: the PIN page stayed, without a session, and every PIN was refused.
    final app = ProviderScope.containerOf(context, listen: false);
    final token = await sessionStorage.getToken();
    if (token == null || !isJwtExpired(token)) return;
    await sessionStorage.clear();
    endSession(app, 'TOKEN_EXPIRED');
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
