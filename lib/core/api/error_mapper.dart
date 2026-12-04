import 'package:flutter/widgets.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/l10n/app_localizations.dart';

/// Maps ANY thrown error to a friendly, localized message — never raw JSON, a
/// `DioException` string, or `"ApiException(401): ..."`. Use this at every catch site
/// instead of `e.toString()`:
///
/// ```dart
/// } catch (e) {
///   setState(() => _error = friendlyError(e, context));
/// }
/// ```
///
/// The backend's enveloped `{status,message,data}` carries genuinely useful messages for
/// 400/402/409 (e.g. "Insufficient withdrawal limit"), so those are shown as-is; empty-body
/// auth/permission/server failures fall back to a localized message keyed by status code.
String friendlyError(Object? e, BuildContext context) =>
    friendlyErrorL(e, AppLocalizations.of(context)!);

/// The backend's own message when it is genuinely user-facing, else null.
///
/// Exposed (B-108) because the login screen needs the same judgement: a 403
/// carrying "Closed now — working hours are 09:00–21:00" must reach the user,
/// while a DioException string never should.
/// PROD-073: server messages written for end users often carry both languages, "عربي · English" (sometimes more
/// than two parts). Show only the parts in the user's language; a message in one language is returned as it is.
String inUserLanguage(String msg, bool ar) {
  if (!msg.contains(' · ')) return msg;
  final arabic = RegExp(r'[\u0600-\u06FF]');
  final parts = msg.split(' · ').map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
  final mine = parts.where((p) => arabic.hasMatch(p) == ar).toList();
  return mine.isEmpty ? msg : mine.join(' · ');
}

String? backendMessage(String? raw) {
  final msg = raw?.trim() ?? '';
  final lower = msg.toLowerCase();
  final technical = msg.isEmpty ||
      msg.contains('DioException') ||
      msg.contains('ApiException') ||
      lower.startsWith('http status') ||
      lower.contains('status code') ||
      lower == 'unknown error' ||
      lower == 'network error' ||
      _isTransportWording(lower);
  return technical ? null : msg;
}

/// PROD-016: the network library's own wording when no server answered — Dio's
/// `DioException.message` for connection errors and timeouts, and the socket /
/// TLS / browser errors underneath it. A Sunmi V2 with no internet showed
/// "The connection errored: Failed host lookup: 'inteshar.azimuth-iraq.com' This
/// indicates an error which most likely cannot be solved by the library" because
/// none of the markers above matched it.
bool _isTransportWording(String lower) =>
    lower.startsWith('the connection errored') ||
    lower.startsWith('the request connection took longer') ||
    lower.startsWith('the request took longer') ||
    lower.contains('failed host lookup') ||
    lower.contains('socketexception') ||
    lower.contains('handshakeexception') ||
    lower.contains('connection refused') ||
    lower.contains('connection reset') ||
    lower.contains('network is unreachable') ||
    lower.contains('xmlhttprequest') ||
    lower.contains('cannot be solved by the library');

/// The sign-in screen's error text (B-108, PROD-016).
///
/// * No HTTP status = the server never answered (offline, DNS, timeout): always
///   the plain network message, whatever text the network library produced.
/// * A 429 names the wait; a user-facing backend message wins otherwise
///   ("Closed now — working hours are 09:00–21:00"); status-keyed text is the
///   fallback for empty or technical bodies.
String loginErrorText(AppLocalizations l, int? statusCode, [String? backend]) {
  if (statusCode == null) return l.errNetwork;
  // The server names the wait ("Try again in 30 minutes."). It used to say "a
  // minute" for a 30-minute block, and a user who believed it kept retrying.
  if (statusCode == 429) {
    final m = RegExp(r'(\d+) minute').firstMatch(backend ?? '');
    return m == null ? l.errTooManyAttempts : l.errTooManyAttemptsMinutes(int.parse(m.group(1)!));
  }
  final real = backendMessage(backend);
  if (real != null) return inUserLanguage(real, l.localeName.startsWith('ar'));
  return switch (statusCode) {
    401 => l.errWrongCredentials,
    403 => l.errAccessDenied,
    int s when s >= 500 => l.errServer,
    _ => l.errGeneric,
  };
}

/// Same as [friendlyError] when you already hold the [AppLocalizations] instance.
String friendlyErrorL(Object? e, AppLocalizations l) {
  final api = ApiException.from(e);
  if (api == null) return l.errNetwork; // not an API error (timeout / connection / unknown)
  final msg = inUserLanguage(api.message.trim(), l.localeName.startsWith('ar'));
  final hasRealBackendMessage = backendMessage(msg) != null;

  return switch (api.statusCode) {
    // B-108: 401/403 used to be flattened to "wrong credentials" / "access
    // denied" UNCONDITIONALLY, which threw away the only messages that tell the
    // user what to actually do — "Closed now — working hours are 09:00–21:00",
    // "The POS section is disabled for this account", "No PIN set". That is why
    // a failed POS login read as a bare "something went wrong". The backend's
    // 401/403 bodies are written for end users; the hasRealBackendMessage guard
    // still filters DioException/status-code noise, so nothing technical leaks.
    401 => hasRealBackendMessage ? msg : l.errWrongCredentials,
    403 => hasRealBackendMessage ? msg : l.errAccessDenied,
    429 => hasRealBackendMessage ? msg : l.errTooManyAttempts,
    404 => hasRealBackendMessage ? msg : l.errNotFound,
    402 => hasRealBackendMessage ? msg : l.errInsufficientBalance,
    // PROD-039: 423 = pricing locked (the authenticator unlock ran out). The server's text is a
    // developer code ("PRICING_LOCKED: …"), never shown — a screen that can ask for the code does
    // so itself; anywhere else the agent reads what to do.
    423 => l.errPricingLocked,
    400 || 409 || 422 => hasRealBackendMessage ? msg : l.errValidation,
    int s when s >= 500 => l.errServer,
    null => l.errNetwork,
    _ => hasRealBackendMessage ? msg : l.errGeneric,
  };
}

/// B-132: true when a write failed because the phone is already registered.
///
/// The server answers `409 Phone is already in use` when onboarding a POS whose
/// phone belongs to an existing user. Callers need to distinguish it from every
/// other failure so it can stop the operator with a modal rather than a
/// snackbar they can miss and retype the same number into.
///
/// Uses [ApiException.from] rather than a bare type check: a raw `catch (e)`
/// yields the DioException the interceptor packs the ApiException into, so
/// `e is ApiException` never matches.
bool isDuplicatePhone(Object? e) => ApiException.from(e)?.statusCode == 409;

/// The message the SERVER sent, when there is one worth showing.
///
/// Most failures should go through [friendlyError], which deliberately replaces
/// backend text with something an operator can act on. This is the exception:
/// a few endpoints answer with the one detail the client cannot work out for
/// itself — which shop holds a phone number, why a window is closed — and
/// discarding it leaves the user with a dead end (B-108 was the same lesson for
/// 401/403). Returns null for an empty message or a non-API error, so the caller
/// can fall back to its own copy.
String? serverReason(Object? e) {
  final message = ApiException.from(e)?.message.trim();
  return (message == null || message.isEmpty) ? null : message;
}
