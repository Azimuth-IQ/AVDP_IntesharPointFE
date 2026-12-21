import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inteshar/core/web/site_reload.dart';
import 'package:inteshar/core/web/web_build.dart';
import 'package:inteshar/features/update/data/web_release_source.dart';

// PROD-139 (21 Dec): after a release a browser kept showing the old website — a tab that was open kept the code it
// had loaded, and nothing asked whether a newer build existed. The morning after PROD-137 went live, one of the main
// agent's logins still waited 10–62 s on pages that had been fixed nine hours before.
//
// The site now asks the server which build it serves (`build.json`, see [WebReleaseSource]) and compares it with
// its own ([kWebBuild]):
//   - at the sign-in page it reloads by itself — nobody is in the middle of anything there, and every website
//     session passes that page at least every two unused hours (PROD-106);
//   - on any other page it only offers: a strip across the top with «تحديث». It never reloads on its own in the
//     middle of work.
// Only the website does this. The Android app has its own update (`update_controller.dart`).

/// What to do about the build the server reports.
enum WebReleaseAction { nothing, offer, reload }

/// How often an open tab asks, on its own.
const webReleaseRecheckEvery = Duration(minutes: 10);

/// The least time between two checks nobody asked for (the tab coming back into view, the timer).
const webReleaseMinGap = Duration(seconds: 60);

/// The least time between two automatic reloads for the same build.
const webReleaseReloadGap = Duration(seconds: 60);

/// How many times one tab reloads by itself for the same build. During a release the two app servers serve
/// different builds for a few minutes, so a reload can land on the old one; three tries a minute apart cover that.
/// After that the tab stops reloading and offers the strip instead — a wrong `build.json` must not spin the page.
const webReleaseMaxReloads = 3;

/// The rule, on its own so it can be read and tested without a browser.
///
/// [running] is this tab's build (0 = not stamped), [server] the build the server reports (null = unknown).
WebReleaseAction decideWebRelease({
  required int running,
  required int? server,
  required bool atSignIn,
  required int reloadsForThisBuild,
  required Duration? sinceLastReload,
}) {
  // A lower number is an app server that has not been replaced yet, in the minutes of a release: not news.
  if (running <= 0 || server == null || server <= running) return WebReleaseAction.nothing;
  final mayReload = atSignIn &&
      reloadsForThisBuild < webReleaseMaxReloads &&
      (sinceLastReload == null || sinceLastReload >= webReleaseReloadGap);
  return mayReload ? WebReleaseAction.reload : WebReleaseAction.offer;
}

/// What this tab remembers about reloading itself: for which build, how many times, and when last.
class WebReloadNote {
  const WebReloadNote({required this.build, required this.count, required this.at});
  const WebReloadNote.none()
      : build = 0,
        count = 0,
        at = null;

  final int build;
  final int count;
  final DateTime? at;

  String encode() => '$build|$count|${at?.millisecondsSinceEpoch ?? 0}';

  static WebReloadNote parse(String? text) {
    final parts = (text ?? '').split('|');
    if (parts.length != 3) return const WebReloadNote.none();
    final build = int.tryParse(parts[0]), count = int.tryParse(parts[1]), at = int.tryParse(parts[2]);
    if (build == null || count == null || at == null || build <= 0 || count < 0) return const WebReloadNote.none();
    return WebReloadNote(build: build, count: count, at: at > 0 ? DateTime.fromMillisecondsSinceEpoch(at) : null);
  }
}

/// Where the note is kept: with the browser tab, so it survives the reload it is about.
class WebReloadMemory {
  const WebReloadMemory();
  static const key = 'web_release_reload_v1';

  String? read() => readTabNote(key);
  void write(String value) => writeTabNote(key, value);
}

class WebReleaseState {
  const WebReleaseState({this.newerBuild});

  /// The newer build the server serves, once one was seen; null while this tab is up to date as far as it knows.
  final int? newerBuild;

  bool get updateWaiting => newerBuild != null;
}

class WebReleaseController extends Notifier<WebReleaseState> {
  /// When the server was last asked.
  DateTime? lastCheck;

  /// Whether the sign-in page is on screen (the page says so itself).
  bool atSignIn = false;

  bool _busy = false;

  @override
  WebReleaseState build() => const WebReleaseState();

  /// The sign-in page came on screen or left it. Coming on screen asks the server at once.
  void signInPage({required bool shown}) {
    atSignIn = shown;
    if (shown) check(asked: true);
  }

  /// Asks the server which build it serves and acts on the answer. [asked]: somebody did something (opened the
  /// sign-in page); otherwise two checks keep [webReleaseMinGap] apart.
  Future<void> check({bool asked = false}) async {
    final running = ref.read(webRunningBuildProvider);
    if (running <= 0 || _busy) return;
    final now = ref.read(webReleaseClockProvider)();
    if (!asked && lastCheck != null && now.difference(lastCheck!) < webReleaseMinGap) return;
    _busy = true;
    lastCheck = now;
    try {
      final server = await ref.read(webReleaseSourceProvider).latestBuild();
      final memory = ref.read(webReloadMemoryProvider);
      final kept = WebReloadNote.parse(memory.read());
      final note = (server != null && kept.build == server) ? kept : const WebReloadNote.none();
      final action = decideWebRelease(
        running: running,
        server: server,
        atSignIn: atSignIn,
        reloadsForThisBuild: note.count,
        sinceLastReload: note.at == null ? null : now.difference(note.at!),
      );
      switch (action) {
        case WebReleaseAction.nothing:
          // A strip that is already up stays up: the answer came from a server not replaced yet.
          break;
        case WebReleaseAction.offer:
          state = WebReleaseState(newerBuild: server);
        case WebReleaseAction.reload:
          memory.write(WebReloadNote(build: server!, count: note.count + 1, at: now).encode());
          state = WebReleaseState(newerBuild: server);
          ref.read(siteReloaderProvider)();
      }
    } finally {
      _busy = false;
    }
  }

  /// The strip's «تحديث».
  void reloadNow() => ref.read(siteReloaderProvider)();
}

/// This tab's build; 0 switches everything here off (not the website, or a build CI did not stamp).
final webRunningBuildProvider = Provider<int>((_) => kIsWeb ? kWebBuild : 0);

final webReleaseSourceProvider = Provider<WebReleaseSource>((_) => WebReleaseSource());

final siteReloaderProvider = Provider<void Function()>((_) => reloadSite);

final webReloadMemoryProvider = Provider<WebReloadMemory>((_) => const WebReloadMemory());

final webReleaseClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

final webReleaseProvider = NotifierProvider<WebReleaseController, WebReleaseState>(WebReleaseController.new);
