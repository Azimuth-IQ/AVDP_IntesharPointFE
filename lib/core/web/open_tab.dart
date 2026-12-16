// PROD-110 (Ahmed, 12 Dec): open a section of the website in a new browser tab. No-op outside the web.
export 'open_tab_stub.dart' if (dart.library.js_interop) 'open_tab_web.dart';
