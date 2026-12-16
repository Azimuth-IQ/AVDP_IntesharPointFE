import 'package:web/web.dart' as web;

/// Whether this platform can open a route in a new browser tab.
bool get canOpenInNewTab => true;

/// Opens [route] (e.g. `/hq/batch`) in a new browser tab, on the same site. The app uses the hash URL strategy
/// (`https://…/#/hq/batch`), so the route goes after the `#`. The new tab shares the sign-in (same browser storage).
void openInNewTab(String route) {
  if (!route.startsWith('/')) return;
  final base = web.window.location.href.split('#').first;
  web.window.open('$base#$route', '_blank');
}
