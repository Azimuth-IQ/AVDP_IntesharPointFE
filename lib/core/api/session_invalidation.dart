import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Ticks whenever the API layer detects the session is no longer valid — a 401,
/// including the backend's `SESSION_SUPERSEDED` (signed in elsewhere / logged out /
/// expired). The auth controller watches this and rebuilds; since the token has
/// already been cleared, it resolves to unauthenticated and the router bounces the
/// user to /login, instead of leaving them on a dead screen firing failing requests.
final sessionInvalidationProvider = StateProvider<int>((ref) => 0);

/// PROD-182: ticks when one of our own calls went out WITHOUT a session and was refused for it (401). Before the sign-in that
/// means nothing (B-151). While the app shows an account as signed in it means that the session was lost unnoticed: the
/// auth controller, which knows that, then ends it properly.
final sessionMissingProvider = StateProvider<int>((ref) => 0);

/// PROD-073: why the session ended, in the server's code (`ACCOUNT_STOPPED`, `SIGNED_IN_ELSEWHERE`, …); null = unknown.
/// The sign-in page says it.
final sessionEndReasonProvider = StateProvider<String?>((ref) => null);

/// Tells the app that its session has ended by itself, once it is erased. The one way to do so, so that the reason of an
/// earlier end never stands beside a new one.
void endSession(ProviderContainer app, [String? why]) {
  app.read(sessionEndReasonProvider.notifier).state = why;
  app.read(sessionInvalidationProvider.notifier).state++;
}
