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

/// Where to go once signed in: [from] when it is a page of the same account kind as [homeRoute], else [homeRoute].
String returnTo(String homeRoute, String? from) {
  if (from == null || !from.startsWith('/') || from.startsWith('//')) return homeRoute;
  final path = Uri.tryParse(from)?.path ?? '';
  final want = _prefixOf(path);
  if (want == null || want != _prefixOf(homeRoute)) return homeRoute;
  return from;
}

/// The /splash address that remembers [location] (the page being opened), or plain /splash when there is nothing
/// worth remembering.
String splashFor(String location) {
  final path = Uri.tryParse(location)?.path ?? '';
  if (_prefixOf(path) == null) return '/splash';
  return '/splash?from=${Uri.encodeComponent(location)}';
}
