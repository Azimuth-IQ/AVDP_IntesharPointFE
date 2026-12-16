import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/router.dart';
import 'package:inteshar/core/api/session_invalidation.dart';
import 'package:inteshar/core/auth/jwt_expiry.dart';
import 'package:inteshar/core/storage/session_storage.dart';

/// Shows a single friendly "session ended — sign in again" dialog when the API layer signals
/// an INVOLUNTARY session end (it ticks [sessionInvalidationProvider] on a 401 /
/// SESSION_SUPERSEDED / working-hours 403), instead of the app silently bouncing to `/login`.
/// A user-initiated logout does not tick the provider, so this never fires on a normal sign-out.
///
/// Mounted above the router (in the MaterialApp builder), so it pushes over any page via
/// [rootNavigatorKey].
class SessionExpiryGate extends ConsumerStatefulWidget {
  final Widget child;
  const SessionExpiryGate({super.key, required this.child});

  @override
  ConsumerState<SessionExpiryGate> createState() => _SessionExpiryGateState();
}

class _SessionExpiryGateState extends ConsumerState<SessionExpiryGate> with WidgetsBindingObserver {
  bool _showing = false;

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

  // B-151: a POS or browser tab left open past the token's 24h life ends the session the
  // moment it comes back to the foreground, not on the first failing tap.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _endIfExpired();
  }

  Future<void> _endIfExpired() async {
    final token = await sessionStorage.getToken();
    if (token == null || !isJwtExpired(token)) return;
    await sessionStorage.clear();
    if (mounted) ref.read(sessionInvalidationProvider.notifier).state++;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(sessionInvalidationProvider, (prev, next) {
      if ((prev ?? 0) < next) _prompt();
    });
    return widget.child;
  }

  Future<void> _prompt() async {
    if (_showing) return;
    final ctx = rootNavigatorKey.currentContext;
    if (ctx == null) return;
    _showing = true;
    final ar = Localizations.localeOf(ctx).languageCode == 'ar';
    // PROD-073: a stopped account is told so — it used to read "expired, or signed in on another device".
    final stopped = ref.read(sessionEndReasonProvider) == 'ACCOUNT_STOPPED';
    // PROD-082: closed because the account was signed in on another device («ادخل هنا وأغلقه هناك» there).
    final elsewhere = ref.read(sessionEndReasonProvider) == 'SIGNED_IN_ELSEWHERE';
    await showDialog<void>(
      context: ctx,
      barrierDismissible: false,
      builder: (dialogCtx) => AlertDialog(
        icon: const Icon(Icons.lock_clock_outlined, size: 30),
        title: Text(stopped
            ? (ar ? 'الحساب موقوف' : 'Account stopped')
            : elsewhere
                ? (ar ? 'تم تسجيل الدخول من جهاز آخر' : 'Signed in on another device')
                : (ar ? 'انتهت الجلسة' : 'Session ended')),
        content: Text(
          elsewhere
              ? (ar
                  ? 'سُجّل الدخول إلى هذا الحساب من جهاز آخر، فأُغلق هنا. إذا لم تكن أنت، غيّر كلمة السر.'
                  : 'This account was signed in on another device, so it was closed here. If it was not you, change the password.')
              : stopped
              ? (ar
                  ? 'أُوقف هذا الحساب. راجع الجهة التابع لها لإعادة تفعيله.'
                  : 'This account was stopped. Ask the account above you to turn it back on.')
              : ar
                  // PROD-106: a session ends after 2 hours unused.
                  ? 'انتهت الجلسة لأن الحساب لم يُستعمل لمدة ساعتين، أو أُغلق من جهة أخرى. الرجاء تسجيل الدخول من جديد.'
                  : 'The session ended because the account was not used for 2 hours, or it was closed elsewhere. Please sign in again.',
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          FilledButton.icon(
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              ref.read(routerProvider).go('/login');
            },
            icon: const Icon(Icons.login, size: 18),
            label: Text(ar ? 'تسجيل الدخول' : 'Sign in'),
          ),
        ],
      ),
    );
    _showing = false;
  }
}
