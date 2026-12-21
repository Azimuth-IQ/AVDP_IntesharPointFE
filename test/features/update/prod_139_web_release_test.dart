import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/update/application/web_release_controller.dart';
import 'package:inteshar/features/update/data/web_release_source.dart';
import 'package:inteshar/features/update/presentation/web_release_gate.dart';
import 'package:inteshar/l10n/app_localizations.dart';

/// PROD-139 (21 Dec): the morning after the agent pages were fixed (PROD-137), one of the main agent's logins still
/// waited 10–62 s — its browser still ran the website from before the release. Nothing in the site asked whether a
/// newer build existed. It now asks the server (`build.json`), reloads by itself at the sign-in page, and offers a
/// strip everywhere else.
class _Server extends WebReleaseSource {
  _Server(this.build);
  int? build;
  int asked = 0;

  @override
  Future<int?> latestBuild() async {
    asked++;
    return build;
  }
}

class _TabNote extends WebReloadMemory {
  String? text;

  @override
  String? read() => text;

  @override
  void write(String value) => text = value;
}

class _World {
  _World({required int running, required int? server}) : server = _Server(server) {
    container = ProviderContainer(overrides: [
      webRunningBuildProvider.overrideWithValue(running),
      webReleaseSourceProvider.overrideWithValue(this.server),
      webReloadMemoryProvider.overrideWithValue(note),
      siteReloaderProvider.overrideWithValue(() => reloads++),
      webReleaseClockProvider.overrideWithValue(() => now),
    ]);
  }

  final _Server server;
  final note = _TabNote();
  late final ProviderContainer container;
  int reloads = 0;
  DateTime now = DateTime(2026, 12, 21, 9, 23);

  WebReleaseController get release => container.read(webReleaseProvider.notifier);
  WebReleaseState get state => container.read(webReleaseProvider);
  void later(Duration d) => now = now.add(d);

  /// What a reload does to a tab: a fresh app, the same tab note, and whichever build the server handed out.
  _World reloadedOnto(int runningAfter) {
    final next = _World(running: runningAfter, server: server.build);
    next.note.text = note.text;
    next.now = now;
    return next;
  }
}

void main() {
  group('the rule', () {
    WebReleaseAction decide({int running = 411, int? server = 412, bool atSignIn = false, int reloads = 0, Duration? since}) =>
        decideWebRelease(
            running: running, server: server, atSignIn: atSignIn, reloadsForThisBuild: reloads, sinceLastReload: since);

    test('the same build, an older one, or an unknown one: nothing', () {
      expect(decide(server: 411), WebReleaseAction.nothing);
      expect(decide(server: 410), WebReleaseAction.nothing, reason: 'an app server not replaced yet, in the minutes of a release');
      expect(decide(server: null), WebReleaseAction.nothing, reason: 'no build.json, or no connection');
      expect(decide(server: 411, atSignIn: true), WebReleaseAction.nothing);
    });

    test('a build that was not stamped never acts (a local run, the Android app)', () {
      expect(decide(running: 0, server: 412, atSignIn: true), WebReleaseAction.nothing);
    });

    test('a newer build: at the sign-in page the site reloads; anywhere else it only offers', () {
      expect(decide(atSignIn: true), WebReleaseAction.reload);
      expect(decide(atSignIn: false), WebReleaseAction.offer);
    });

    test('it does not reload twice within a minute, nor more than three times for one build', () {
      expect(decide(atSignIn: true, reloads: 1, since: const Duration(seconds: 20)), WebReleaseAction.offer);
      expect(decide(atSignIn: true, reloads: 1, since: const Duration(seconds: 61)), WebReleaseAction.reload);
      expect(decide(atSignIn: true, reloads: 2, since: const Duration(minutes: 5)), WebReleaseAction.reload);
      expect(decide(atSignIn: true, reloads: 3, since: const Duration(hours: 1)), WebReleaseAction.offer,
          reason: 'a build.json that never matches must not spin the page');
    });
  });

  group('build.json', () {
    test('reads the build number, as a number or as text', () {
      expect(WebReleaseSource.parseBuild('{"build":412,"commit":"9ebca38"}'), 412);
      expect(WebReleaseSource.parseBuild('{"build":"413"}'), 413);
      expect(WebReleaseSource.parseBuild({'build': 414}), 414);
      expect(WebReleaseSource.parseBuild('{"build":415.0}'), 415);
    });

    test('anything else is «unknown», never an error', () {
      for (final bad in <Object?>[
        null,
        '',
        '<!DOCTYPE html><html>',
        '{"build":0}',
        '{"build":-3}',
        '{"build":"soon"}',
        '{"commit":"9ebca38"}',
        '[412]',
        '{"build":412.5}',
      ]) {
        expect(WebReleaseSource.parseBuild(bad), isNull, reason: '$bad');
      }
    });

    test('is asked for beside the page, whatever page is open, with the minute so no older copy answers', () {
      final source = WebReleaseSource(base: Uri.parse('https://inteshar.example/#/agent1/transfers'));
      final at = DateTime.fromMillisecondsSinceEpoch(1797845400000);
      final url = source.addressAt(at);
      expect(url.toString(), 'https://inteshar.example/build.json?t=${1797845400000 ~/ 60000}');
      expect(source.addressAt(at.add(const Duration(seconds: 59))), url, reason: 'the same minute, the same address');
      expect(source.addressAt(at.add(const Duration(minutes: 1))), isNot(url));
    });
  });

  group('a tab that was open before the release', () {
    test('on a working page: the strip is offered, the page is not reloaded', () async {
      final w = _World(running: 411, server: 412);
      await w.release.check();
      expect(w.state.newerBuild, 412);
      expect(w.reloads, 0);

      w.release.reloadNow(); // «تحديث»
      expect(w.reloads, 1);
    });

    test('at the sign-in page: it reloads at once, and the reloaded site is quiet', () async {
      final w = _World(running: 411, server: 412);
      w.release.signInPage(shown: true);
      await pumpEventQueue();
      expect(w.reloads, 1);
      expect(w.server.asked, 1, reason: 'opening the sign-in page asks the server at once');

      final after = w.reloadedOnto(412);
      after.release.signInPage(shown: true);
      await pumpEventQueue();
      expect(after.reloads, 0);
      expect(after.state.updateWaiting, isFalse);
    });

    test('a tab left on the sign-in page overnight picks the release up by itself', () async {
      final w = _World(running: 411, server: 411);
      w.release.signInPage(shown: true);
      await pumpEventQueue();
      expect(w.reloads, 0);

      w.server.build = 412; // the release
      w.later(webReleaseRecheckEvery);
      await w.release.check(); // the timer
      expect(w.reloads, 1);
    });

    test('a reload that lands on a server not replaced yet tries again a minute later, three times in all', () async {
      var w = _World(running: 411, server: 412);
      w.release.signInPage(shown: true);
      await pumpEventQueue();
      expect(w.reloads, 1);

      // Still the old build after the reload: the other app server answered.
      w = w.reloadedOnto(411);
      w.release.signInPage(shown: true);
      await pumpEventQueue();
      expect(w.reloads, 0, reason: 'not twice within a minute');
      expect(w.state.newerBuild, 412, reason: 'the strip offers it meanwhile');

      w.later(const Duration(seconds: 61));
      await w.release.check(asked: true);
      expect(w.reloads, 1, reason: 'second try');

      w = w.reloadedOnto(411);
      w.later(const Duration(seconds: 61));
      w.release.signInPage(shown: true);
      await pumpEventQueue();
      expect(w.reloads, 1, reason: 'third try');

      w = w.reloadedOnto(411);
      w.later(const Duration(hours: 1));
      w.release.signInPage(shown: true);
      await pumpEventQueue();
      expect(w.reloads, 0, reason: 'three tries for one build, then only the strip');
      expect(w.state.newerBuild, 412);
    });

    test('the next release starts the count again', () async {
      var w = _World(running: 411, server: 412);
      w.note.text = WebReloadNote(build: 412, count: 3, at: w.now).encode();
      w.server.build = 413;
      w.release.signInPage(shown: true);
      await pumpEventQueue();
      expect(w.reloads, 1);
      expect(WebReloadNote.parse(w.note.text).build, 413);
      expect(WebReloadNote.parse(w.note.text).count, 1);
    });

    test('after signing in, the same tab only offers', () async {
      final w = _World(running: 411, server: 411);
      w.release.signInPage(shown: true);
      await pumpEventQueue();
      w.release.signInPage(shown: false); // signed in
      w.server.build = 412;
      w.later(webReleaseRecheckEvery);
      await w.release.check();
      expect(w.reloads, 0);
      expect(w.state.newerBuild, 412);
    });
  });

  group('how often the server is asked', () {
    test('coming back to the tab twice within a minute asks once', () async {
      final w = _World(running: 411, server: 411);
      await w.release.check();
      w.later(const Duration(seconds: 30));
      await w.release.check();
      expect(w.server.asked, 1);
      w.later(const Duration(seconds: 31));
      await w.release.check();
      expect(w.server.asked, 2);
    });

    test('a site that was not stamped never asks', () async {
      final w = _World(running: 0, server: 412);
      w.release.signInPage(shown: true);
      await w.release.check(asked: true);
      await pumpEventQueue();
      expect(w.server.asked, 0);
      expect(w.reloads, 0);
    });

    test('a strip that is up stays up when an older server answers', () async {
      final w = _World(running: 411, server: 412);
      await w.release.check();
      w.server.build = 411; // the app server that has not been replaced yet
      w.later(webReleaseRecheckEvery);
      await w.release.check();
      expect(w.state.newerBuild, 412);
    });
  });

  group('the tab note', () {
    test('goes to text and back', () {
      final at = DateTime(2026, 12, 21, 11, 30);
      final note = WebReloadNote.parse(WebReloadNote(build: 412, count: 2, at: at).encode());
      expect((note.build, note.count, note.at), (412, 2, at));
    });

    test('anything unreadable is «never reloaded»', () {
      for (final bad in [null, '', '412', '412|x|0', 'a|b|c', '0|1|5', '412|-1|5', '412|1|2|3']) {
        final note = WebReloadNote.parse(bad);
        expect((note.build, note.count, note.at), (0, 0, null), reason: '$bad');
      }
    });
  });

  group('the strip', () {
    Future<_World> pump(WidgetTester tester, {required int running, required int? server, Locale locale = const Locale('ar')}) async {
      final w = _World(running: running, server: server);
      addTearDown(w.container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: w.container,
        child: MaterialApp(
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) => WebReleaseGate(child: child ?? const SizedBox.shrink()),
          home: const Scaffold(body: _HalfFilledForm()),
        ),
      ));
      await tester.pump();
      return w;
    }

    testWidgets('a newer build: the strip shows over the page, and the page keeps what was typed', (tester) async {
      final w = await pump(tester, running: 411, server: 411);
      expect(find.text('نسخة جديدة من الموقع متوفرة'), findsNothing);
      await tester.enterText(find.byType(TextField), '25000');

      w.server.build = 412;
      w.later(webReleaseRecheckEvery);
      await tester.pump(webReleaseRecheckEvery); // the gate's own timer
      await tester.pump();

      expect(find.text('نسخة جديدة من الموقع متوفرة'), findsOneWidget);
      expect(find.text('25000'), findsOneWidget, reason: 'the page under the strip was not rebuilt');
      expect(_HalfFilledForm.created, 1);
      expect(w.reloads, 0, reason: 'a working page is never reloaded on its own');

      await tester.tap(find.byKey(const Key('web-release-update')));
      expect(w.reloads, 1);
    });

    testWidgets('in English', (tester) async {
      await pump(tester, running: 411, server: 412, locale: const Locale('en'));
      await tester.pump();
      expect(find.text('A new version of the website is ready'), findsOneWidget);
      expect(find.text('Update'), findsOneWidget);
    });

    testWidgets('up to date: no strip', (tester) async {
      await pump(tester, running: 412, server: 412);
      await tester.pump();
      expect(find.byType(WebReleaseStrip), findsNothing);
    });

    testWidgets('off the website (not stamped): the gate adds nothing and asks nothing', (tester) async {
      final w = await pump(tester, running: 0, server: 412);
      await tester.pump(webReleaseRecheckEvery);
      expect(find.byType(WebReleaseStrip), findsNothing);
      expect(find.byType(Column), findsNothing, reason: 'the gate is the child and nothing else');
      expect(w.server.asked, 0);
    });
  });
}

class _HalfFilledForm extends StatefulWidget {
  const _HalfFilledForm();
  static int created = 0;

  @override
  State<_HalfFilledForm> createState() => _HalfFilledFormState();
}

class _HalfFilledFormState extends State<_HalfFilledForm> {
  @override
  void initState() {
    super.initState();
    _HalfFilledForm.created++;
  }

  @override
  Widget build(BuildContext context) => const TextField();
}
