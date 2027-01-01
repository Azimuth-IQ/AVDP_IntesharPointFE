/// PROD-076 (the client, 6 Dec): the POS asks for its PIN again only after it has been away for
/// [posPinGrace] — the screen off, or another app in front. A shorter trip comes straight back to
/// the sale screen. Opening the app from scratch always asks (the unlock lives in memory only).
///
/// Was PROD-033 (25 Nov): the PIN on EVERY return; before that B-065's 90-second grace.
const posPinGrace = Duration(minutes: 5);

/// Whether coming back to the app at [resumedAt], after going to the background at [pausedAt],
/// needs the PIN.
///
/// [handOff] is a trip the app started itself (the vendor print app, Android settings, the
/// update installer — see `HandOff`): never asks. A clock that went backwards while the app was
/// away can't be trusted to measure the gap, so that asks. With [lockOff] the shop has switched its
/// PIN off (PROD-193): never asks.
///
/// The wall clock is used on purpose: a monotonic stopwatch stops while the phone sleeps, and
/// screen-off is exactly when it would under-count.
bool posNeedsPinOnResume({
  required DateTime pausedAt,
  required DateTime resumedAt,
  required bool handOff,
  required bool lockOff,
}) {
  if (handOff || lockOff) return false;
  final away = resumedAt.difference(pausedAt);
  if (away.isNegative) return true;
  return away >= posPinGrace;
}
