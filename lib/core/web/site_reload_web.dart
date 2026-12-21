import 'package:web/web.dart' as web;

/// Reloads the website from the server. The build files are served `no-cache`, so this loads the newest build.
void reloadSite() => web.window.location.reload();

/// A note kept for as long as this browser tab lives: it survives a reload, not a new tab (`sessionStorage`).
String? readTabNote(String key) {
  try {
    return web.window.sessionStorage.getItem(key);
  } catch (_) {
    return null; // storage switched off in the browser: no note, which only means «not reloaded yet»
  }
}

/// Writes a note for this browser tab (see [readTabNote]).
void writeTabNote(String key, String value) {
  try {
    web.window.sessionStorage.setItem(key, value);
  } catch (_) {}
}
