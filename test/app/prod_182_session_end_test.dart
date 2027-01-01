import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inteshar/app/app.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/connectivity.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/auth/presentation/login_page.dart';
import 'package:inteshar/features/pos/application/pos_pin_controller.dart';
import 'package:inteshar/features/pos/presentation/pos_home_page.dart';
import 'package:inteshar/features/pos/presentation/pos_pin_lock_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:inteshar/shared/widgets/offline_banner.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import '../features/suppliers/rabiaa_kit.dart' show loadAppFonts;

/// PROD-182: 57 times in 62 hours a shop stood on the PIN page without a session, and every PIN was refused until the app
/// was closed. The real app against a made-up server, on a phone whose storage answers late: the app never shows an
/// account as signed in without a session, and the sign-in page says why the session ended.
String _jwt(DateTime exp, String id) {
  String p(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  int s(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;
  return '${p({'alg': 'x'})}.${p({'sub': id, 'iat': s(DateTime.now()), 'exp': s(exp)})}.s$id';
}

class _SlowStore extends InMemorySharedPreferencesStore {
  _SlowStore(super.data, this.wait) : super.withData();
  final Duration wait;

  @override
  Future<bool> remove(String key) => Future.delayed(wait, () => super.remove(key));

  @override
  Future<bool> setValue(String valueType, String key, Object value) =>
      Future.delayed(wait, () => super.setValue(valueType, key, value));
}

class _Server implements HttpClientAdapter {
  _Server(this.latency, this.valid);
  final Duration latency;
  String valid; // a shop has one session
  bool down = false;
  bool lockOff = false;
  (int, String)? refusal; // the answer to every call of a session: status and the server's code
  int signIns = 0;
  final calls = <String>[];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    final path = o.uri.path;
    final signIn = path.endsWith('/auth/login');
    final mine = signIn && !down ? valid = _jwt(DateTime.now().add(const Duration(hours: 2)), 'n${++signIns}') : null;
    await Future<void>.delayed(latency);
    if (down) throw DioException.connectionError(requestOptions: o, reason: 'Failed host lookup');
    ResponseBody answer(int s, Object b) => ResponseBody.fromString(jsonEncode(b), s,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]});
    calls.add(path.split('/').last);
    if (signIn) return answer(200, {'token': mine});
    if (path.startsWith('/api/app') || path.contains('/logs/')) return answer(200, {'status': 200, 'data': null});
    if (refusal case (final status, final code)) return answer(status, {'status': status, 'message': 'x', 'data': code});
    if (o.headers['Authorization'] != 'Bearer $valid') {
      return answer(401, {'status': 401, 'message': 'Not signed in', 'data': null});
    }
    if (path.endsWith('/verify-pin')) {
      return answer(403, {'status': 403, 'message': 'x', 'data': {'reason': 'WRONG_PIN', 'attemptsLeft': 4}});
    }
    return answer(200, {
      'status': 200,
      'data': path.endsWith('/entity/me')
          ? {
              'id': 'shop1', 'type': 'STORE', 'childrenIds': [], 'meta': {'name': 'S', 'governorates': ['BAGHDAD']},
              'users': [{'phone': '07700000000', 'role': 'USER', 'isPos': true, 'active': true, 'posLockOff': lockOff}],
            }
          : path.contains('sellable') || path.contains('threads') || path.contains('notifications') ? [] : {},
    });
  }
}

class _App {
  _App(this.t, this.c, this.server, this.storage);
  final WidgetTester t;
  final ProviderContainer c;
  final _Server server;
  final int storage;

  static Future<_App> open(WidgetTester t, {int storage = 15, int net = 60, bool signedIn = true, bool lockOff = false}) async {
    t.view
      ..physicalSize = const Size(720, 1440) // a terminal: the PIN page has its pad
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    SharedPreferences.resetStatic();
    final live = _jwt(DateTime.now().add(const Duration(hours: 2)), 'a');
    SharedPreferencesStorePlatform.instance = _SlowStore({
      'flutter.app_locale': 'en',
      if (signedIn) ...{
        'flutter.jwt_token': live, 'flutter.current_entity_id': 'shop1', 'flutter.current_entity_type': 'STORE',
        'flutter.current_phone': '07700000000',
      },
    }, Duration(milliseconds: storage));
    final c = ProviderContainer();
    final app = _App(t, c, _Server(Duration(milliseconds: net), live)..lockOff = lockOff, storage);
    c.read(dioProvider).httpClientAdapter = app.server;
    await t.pumpWidget(UncontrolledProviderScope(container: c, child: const IntesharApp()));
    await app.run(2500);
    return app;
  }

  /// Time passes in the small steps of a screen, so that what is under way meets at every moment.
  Future<void> run(int ms, {int step = 16}) async {
    for (var i = 0; i < ms; i += step) {
      await t.pump(Duration(milliseconds: step));
    }
  }

  Future<void> close() async {
    await t.pumpWidget(const SizedBox());
    c.dispose();
    await t.pump(const Duration(seconds: 30));
  }

  bool at<T>() => find.byType(T).evaluate().isNotEmpty;
  Future<String?> get session async => (await SharedPreferences.getInstance()).getString('jwt_token');

  Future<void> threeHoursLater() async {
    final p = await SharedPreferences.getInstance();
    final kept = p.setString('jwt_token', _jwt(DateTime.now().subtract(const Duration(hours: 1)), 'a'));
    await run(storage + 32);
    await kept;
    server
      ..valid = 'none'
      ..calls.clear();
  }

  Future<void> wakeUp() async {
    final b = t.binding;
    const hidden = AppLifecycleState.hidden, inactive = AppLifecycleState.inactive;
    [inactive, hidden, AppLifecycleState.paused].forEach(b.handleAppLifecycleStateChanged);
    await t.pump(const Duration(milliseconds: 50));
    [hidden, inactive, AppLifecycleState.resumed].forEach(b.handleAppLifecycleStateChanged);
  }

  void linkDrops() => c.read(connectivityProvider.notifier).recordTransportFailure(DioExceptionType.connectionError);
  void linkIsBack() => c.read(connectivityProvider.notifier).recordReachedServer();

  Future<void> typePin() async {
    for (final d in ['1', '2', '3', '4']) {
      await t.tap(find.text(d).first);
      await t.pump(const Duration(milliseconds: 40));
    }
    await run(1500);
  }

  /// The sign-in page with [why], and nothing in the app still says "signed in".
  Future<void> expectSignInPage({String? why = 'Session ended'}) async {
    expect((at<LoginPage>(), at<PosPinLockPage>(), at<PosHomePage>()), (true, false, false), reason: server.calls.join(' '));
    final note = find.byKey(const ValueKey('login-session-ended'));
    expect(t.widgetList<Text>(find.descendant(of: note, matching: find.byType(Text))).firstOrNull?.data, why);
    expect(c.read(authStateProvider).signedIn, isNull);
    expect(await session, isNull);
  }
}

void main() {
  setUpAll(loadAppFonts);

  group('the phone wakes up after the session is over', () {
    for (final (storage, net) in [(0, 20), (15, 60), (120, 300)]) {
      for (final from in ['the PIN page', 'the cards']) {
        testWidgets('on $from, storage $storage ms, network $net ms', (t) async {
          final app = await _App.open(t, storage: storage, net: net);
          if (from == 'the cards') {
            app.c.read(posUnlockedProvider.notifier).state = true;
            t.element(find.byType(PosPinLockPage)).go('/pos/home');
            await app.run(1500);
            expect(app.at<PosHomePage>(), isTrue);
          }
          await app.threeHoursLater();
          await app.wakeUp();
          await app.run(3000);
          await app.expectSignInPage();
          await app.close();
        });
      }
    }

    for (final link in ['comes back', 'drops']) {
      for (final after in [0, 10, 25, 60, 120, 400]) {
        testWidgets('and the internet $link $after ms later', (t) async {
          final app = await _App.open(t);
          expect(app.at<PosPinLockPage>(), isTrue);
          if (link == 'comes back') app.linkDrops();
          await app.run(200);
          await app.threeHoursLater();
          await app.wakeUp();
          await app.run(after, step: 5);
          link == 'comes back' ? app.linkIsBack() : app.linkDrops();
          await app.run(2500);
          await app.expectSignInPage();
          await app.close();
        });
      }
    }
  });

  // The net below all causes, known or not: the session is simply gone.
  group('a session that was lost without a word', () {
    testWidgets('the PIN leads to the sign-in page', (t) async {
      final app = await _App.open(t);
      final p = await SharedPreferences.getInstance();
      final gone = p.remove('jwt_token');
      await app.run(50);
      await gone;
      await app.typePin();
      await app.expectSignInPage();
      await app.close();
    });

    testWidgets('so does the next call of the cards page, for a shop that switched the PIN off', (t) async {
      final app = await _App.open(t, lockOff: true);
      expect(app.at<PosHomePage>(), isTrue);
      final p = await SharedPreferences.getInstance();
      final gone = p.remove('jwt_token');
      await app.run(50);
      await gone;
      await app.run(61000, step: 500); // the cards are read again every minute
      await app.expectSignInPage();
      await app.close();
    });
  });

  group('the sign-in', () {
    Future<_App> typed(WidgetTester t) async {
      final app = await _App.open(t, signedIn: false);
      expect(app.at<LoginPage>(), isTrue);
      await t.enterText(find.byType(TextField).at(0), '07700000000');
      await t.enterText(find.byType(TextField).at(1), 'secret');
      await t.pump();
      return app;
    }

    testWidgets('pressed twice before the page is drawn again: sent once', (t) async {
      final app = await typed(t);
      final button = find.widgetWithText(InkWell, 'Sign in');
      await t.tap(button.first);
      await t.tap(button.first);
      await app.run(3000);
      expect(app.server.signIns, 1);
      expect(app.at<PosPinLockPage>(), isTrue);
      expect(app.c.read(authStateProvider).signedIn, isNotNull);
      expect(await app.session, app.server.valid);
      await app.close();
    });

    // The same shop on a second device, in the same moment.
    for (final gap in [0, 40, 170]) {
      testWidgets('ended while it is under way ($gap ms): never "signed in" without a session', (t) async {
        final app = await _App.open(t, signedIn: false);
        final auth = app.c.read(authStateProvider.notifier);
        final first = auth.login('07700000000', 'secret');
        await t.pump(Duration(milliseconds: gap));
        final second = auth.login('07700000000', 'secret');
        await app.run(4000);
        await Future.wait([first, second]);
        expect(app.c.read(authStateProvider).signedIn == null, await app.session == null);
        await app.close();
      });
    }
  });

  testWidgets('signing out on a slow terminal, with calls under way, says nothing about an ended session', (t) async {
    final app = await _App.open(t, storage: 120, net: 30, lockOff: true);
    expect(app.at<PosHomePage>(), isTrue);
    final out = app.c.read(authStateProvider.notifier).logout();
    for (var i = 0; i < 40; i++) {
      unawaited(app.c.read(apiClientProvider).get('/api/chat/threads').then<void>((_) {}, onError: (_) {}));
      await app.run(32);
    }
    await out;
    await app.run(1500);
    await app.expectSignInPage(why: null);
    await app.close();
  });

  group('the sign-in page says why', () {
    for (final (refusal, why) in [
      ((401, 'ACCOUNT_STOPPED'), 'Account stopped'),
      ((401, 'SIGNED_IN_ELSEWHERE'), 'Signed in on another device'),
      ((403, 'OUTSIDE_WORKING_HOURS'), 'Outside working hours'),
      ((401, 'SESSION_SUPERSEDED'), 'Session ended'),
    ]) {
      testWidgets(refusal.$2, (t) async {
        final app = await _App.open(t);
        app.server.refusal = refusal;
        await app.typePin();
        await app.expectSignInPage(why: why);
        await app.close();
      });
    }

    testWidgets('of this end, never of an earlier one; and nothing after «Sign out»', (t) async {
      final app = await _App.open(t);
      final auth = app.c.read(authStateProvider.notifier);
      Future<void> signIn() async {
        app.server.refusal = null;
        final done = auth.login('07700000000', 'secret');
        await app.run(1500);
        expect(await done, isA<LoginDone>());
        expect(app.at<PosPinLockPage>(), isTrue);
      }

      app.server.refusal = (401, 'ACCOUNT_STOPPED');
      await app.typePin();
      await app.expectSignInPage(why: 'Account stopped');
      await signIn();

      await app.threeHoursLater();
      await app.wakeUp();
      await app.run(1500);
      await app.expectSignInPage();
      expect(find.textContaining('not used for 2 hours'), findsOneWidget);
      await signIn();

      final out = auth.logout();
      await app.run(1500);
      await out;
      await app.expectSignInPage(why: null);
      await app.close();
    });

    testWidgets('until the next try is answered', (t) async {
      final app = await _App.open(t);
      app.server.refusal = (401, 'SIGNED_IN_ELSEWHERE');
      await app.typePin();
      await app.expectSignInPage(why: 'Signed in on another device');
      app.server.down = true;
      await t.enterText(find.byType(TextField).at(0), '07700000000');
      await t.enterText(find.byType(TextField).at(1), 'secret');
      await t.tap(find.text('Sign in').first);
      await app.run(1500);
      expect(find.byKey(const ValueKey('login-session-ended')), findsNothing);
      expect(find.textContaining('Connection problem'), findsOneWidget);
      await app.close();
    });
  });

  testWidgets('a PIN typed without internet: the shop reads why, in its own language', (t) async {
    final app = await _App.open(t);
    app.server.down = true;
    await app.typePin();
    expect(app.at<PosPinLockPage>(), isTrue);
    expect(find.textContaining('host lookup'), findsNothing);
    expect(find.textContaining('Connection problem'), findsOneWidget);
    await app.close();
  });

  testWidgets('the strip «no connection» comes and goes without building the app below it anew', (t) async {
    var built = 0;
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: ConnectivityGate(child: _Below(() => built++)),
      ),
    ));
    final link = c.read(connectivityProvider.notifier);
    for (var i = 0; i < 3; i++) {
      link.recordTransportFailure(DioExceptionType.connectionError);
      await t.pump();
      expect(find.byType(OfflineStrip), findsOneWidget);
      link.recordReachedServer();
      await t.pump();
      expect(find.byType(OfflineStrip), findsNothing);
    }
    expect(built, 1);
  });
}

class _Below extends StatefulWidget {
  const _Below(this.onStart);
  final VoidCallback onStart;

  @override
  State<_Below> createState() => _BelowState();
}

class _BelowState extends State<_Below> {
  @override
  void initState() {
    super.initState();
    widget.onStart();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
