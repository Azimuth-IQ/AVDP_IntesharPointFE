import 'package:flutter/foundation.dart';
import 'package:inteshar/core/auth/jwt_expiry.dart';
import 'package:inteshar/core/storage/session_storage.dart';

/// PROD-081 (9 Dec): a session renews itself while the app is used.
///
/// A sign-in used to last a fixed 24 hours and was never renewed, so every shop was sent back to the sign-in
/// page each day. The server now issues 7-day sessions and `POST /api/auth/renew` swaps a live session for a
/// fresh one. The API layer calls [maybeRenew] after an answered request: once the token is [every] old it is
/// renewed in the background, so a shop that uses the app never meets the sign-in page; one left unused for 7
/// days signs in again.
///
/// Nothing here can end a session: a refused renewal is the server's 401, handled like any other. A logout, a
/// password change or reset, a newer sign-in on another device and a stopped account still end it at once.
class SessionRenewal {
  SessionRenewal._();

  /// Renew once the token is this old (at most a few renewals a day per device).
  static const every = Duration(hours: 6);

  /// Never try more often than this, whatever the device clock says.
  static const minGap = Duration(minutes: 10);

  static bool _busy = false;
  static DateTime? _lastTry;

  /// Whether [token] is old enough to renew. An unreadable token is never renewed (the server stays the judge).
  static bool due(String token, {DateTime? now}) {
    final issued = jwtIssuedAt(token);
    if (issued == null) return false;
    return (now ?? DateTime.now()).toUtc().difference(issued) >= every;
  }

  /// Renews [token] through [renew] (which returns the fresh token, or null) when it is [due]. The fresh token
  /// is stored only if [token] is still this device's session — a sign-out or a new sign-in meanwhile wins.
  static Future<void> maybeRenew(String token, Future<String?> Function() renew, {DateTime? now}) async {
    if (_busy || !due(token, now: now)) return;
    final at = now ?? DateTime.now();
    final last = _lastTry;
    if (last != null && at.difference(last).abs() < minGap) return;
    _busy = true;
    _lastTry = at;
    try {
      final fresh = await renew();
      if (fresh != null && fresh.isNotEmpty && await sessionStorage.getToken() == token) {
        await sessionStorage.setToken(fresh);
      }
    } catch (_) {
      // Best effort: the current session simply runs on to its own expiry.
    } finally {
      _busy = false;
    }
  }

  @visibleForTesting
  static void reset() {
    _busy = false;
    _lastTry = null;
  }
}
