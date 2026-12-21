// PROD-139: reload the website from the server, and a note that lives as long as the browser tab.
// No-ops (and an in-memory note) outside the web.
export 'site_reload_stub.dart' if (dart.library.js_interop) 'site_reload_web.dart';
