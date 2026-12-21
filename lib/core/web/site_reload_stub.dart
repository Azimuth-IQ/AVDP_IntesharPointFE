/// Reloads the website from the server. Nothing happens outside the web.
void reloadSite() {}

final Map<String, String> _notes = {};

/// A note kept for as long as this browser tab lives: it survives a reload, not a new tab. In memory outside the web.
String? readTabNote(String key) => _notes[key];

/// Writes a note for this browser tab (see [readTabNote]).
void writeTabNote(String key, String value) => _notes[key] = value;
