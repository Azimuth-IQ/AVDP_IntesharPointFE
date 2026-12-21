/// PROD-139: which build of the website this is.
///
/// CI stamps every website build with its run number (`--dart-define=WEB_BUILD=…`) and writes the same number to
/// `build.json` beside the site. A browser that has the site open compares the two to learn that a newer build is
/// out (`features/update/application/web_release_controller.dart`).
///
/// 0 = not stamped — a local run, a test, the Android app. The comparison is then switched off.
const int kWebBuild = int.fromEnvironment('WEB_BUILD');

/// The commit this website build was made from, for people reading `build.json` against a browser's console.
const String kWebCommit = String.fromEnvironment('WEB_COMMIT');
