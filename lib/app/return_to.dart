// PROD-110 (Ahmed, 12 Dec): «اي رفريش يرجعني لنشاط النظام». Reloading the website restarts the app, which waits on
// the sign-in check at /splash and then went to the account's home — so every refresh landed on System Activity.
// The page asked for is now carried through /splash (`?from=`) and opened again once the sign-in is known, as long
// as it belongs to the same account kind (an HQ page for HQ, an agent page for that agent, …).

const _prefixes = ['/hq', '/agent1', '/agent2', '/store', '/pos', '/company'];

String? _prefixOf(String path) {
  for (final p in _prefixes) {
    if (path == p || path.startsWith('$p/')) return p;
  }
  return null;
}

/// PROD-110 follow-up (owner, 16 Dec: «the new tab still goes home»): the `?from=` on /splash is not enough. The app
/// builds a new router when the sign-in check finishes, and Flutter web resets its opening address to "/" as soon as
/// the app first changes the address — so the new router starts on a bare /splash and only knew the home page. The
/// page asked for is kept here as well, for [rememberFor] — long enough for the sign-in check, or for typing a
/// password when the session had ended — and a router built in that time starts on it.
String? _pending;
DateTime? _pendingAt;

/// How long a page asked for at start-up is remembered.
const rememberFor = Duration(minutes: 2);

/// The clock (tests replace it).
DateTime Function() rememberClock = DateTime.now;

/// The two PIN pages are doors, not pages to come back to: the shop's home opens the right one. Remembered, the page for
/// a first PIN came back after the PIN was saved, and refused every new one (PROD-214).
bool _isDoor(String path) => path.startsWith('/pos/pin-');

/// The page asked for at start-up, while still remembered; null otherwise.
String? get rememberedPage {
  final at = _pendingAt;
  if (_pending == null || at == null || rememberClock().difference(at) >= rememberFor) return null;
  return _pending;
}

/// Where to go once signed in: [from] when it is a page of the same account kind as [homeRoute], else [homeRoute].
String returnTo(String homeRoute, String? from) {
  if (from == null || !from.startsWith('/') || from.startsWith('//')) return homeRoute;
  final path = Uri.tryParse(from)?.path ?? '';
  final want = _prefixOf(path);
  if (want == null || want != _prefixOf(homeRoute) || _isDoor(path)) return homeRoute;
  return from;
}

/// The /splash address that remembers [location] (the page being opened), or plain /splash when there is nothing
/// worth remembering.
String splashFor(String location) {
  final path = Uri.tryParse(location)?.path ?? '';
  if (_prefixOf(path) == null || _isDoor(path)) return '/splash';
  _pending = location;
  _pendingAt = rememberClock();
  return '/splash?from=${Uri.encodeComponent(location)}';
}

/// [returnTo] with the remembered page as the fallback when [from] is missing (a router built after the sign-in check
/// starts on a bare /splash). Reads without clearing: the old router, the new one and the splash page may all ask, in
/// any order.
String returnToRemembered(String homeRoute, String? from) => returnTo(homeRoute, from ?? rememberedPage);

/// For tests: forget the remembered page.
void resetRemembered() {
  _pending = null;
  _pendingAt = null;
}
