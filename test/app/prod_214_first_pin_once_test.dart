import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/app/app.dart';
import 'package:inteshar/app/return_to.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/pos/presentation/pos_home_page.dart';
import 'package:inteshar/features/pos/presentation/pos_pin_field.dart';
import 'package:inteshar/features/pos/presentation/pos_pin_lock_page.dart';
import 'package:inteshar/features/pos/presentation/pos_pin_setup_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/suppliers/rabiaa_kit.dart' show loadAppFonts;

/// PROD-214 (Ammar, 2 Jan): a new shop saved its PIN, was asked to set one again a minute later, and every PIN was refused
/// because it had one. 30 new shops in 12 days, 23 of them on the website. The real app, a made-up server and a browser
/// that keeps the addresses the app tells it, as Safari does.
class _Server implements HttpClientAdapter {
  String? pin; // the login's PIN, as the server keeps it
  bool lockOff = false;
  bool answerLost = false; // the next first PIN is saved, and its answer never arrives
  final calls = <String>[];

  int asked(String call) => calls.where((c) => c == call).length;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    final path = o.uri.path;
    calls.add(path.split('/').last);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    ResponseBody say(int status, Object? data) => ResponseBody.fromString(
        jsonEncode({'status': status, 'message': 'x', 'data': data}), status,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]});
    Map<String, dynamic> sent() => (o.data as Map).cast<String, dynamic>();
    const wrong = {'reason': 'WRONG_PIN', 'attemptsLeft': 4};

    if (path.endsWith('/set-pin')) {
      if (pin != null && sent()['currentPin'] != pin) return say(403, wrong);
      pin = sent()['pin'] as String;
      if (answerLost) {
        answerLost = false;
        throw DioException.connectionError(requestOptions: o, reason: 'Connection reset');
      }
      return say(200, {'reason': 'OK'});
    }
    if (path.endsWith('/verify-pin')) {
      if (pin == null) return say(409, {'reason': 'NO_PIN'});
      return sent()['pin'] == pin ? say(200, {'reason': 'OK'}) : say(403, wrong);
    }
    if (path.endsWith('/entity/me')) {
      return say(200, {
        'id': 'shop1', 'type': 'STORE', 'childrenIds': [], 'meta': {'name': 'S', 'governorates': ['BAGHDAD']},
        'profile': {'locationConfirmedAt': '2026-12-01T08:00:00Z'},
        'users': [{'phone': '07700000000', 'role': 'USER', 'isPos': true, 'active': true, 'posLockOff': lockOff}],
      });
    }
    if (path.contains('sellable')) {
      return say(200, [
        {'sku': 'Z5', 'name': 'Zain 5000', 'price': 5000.0, 'available': 9, 'affordable': 3, 'companyName': 'Zain'},
      ]);
    }
    return say(200, path.contains('threads') || path.contains('notifications') ? [] : {});
  }
}

class _App {
  _App(this.t, this.c, this.server);
  final WidgetTester t;
  final ProviderContainer c;
  final _Server server;
  final addresses = <String>[]; // the browser's history, the last one is on screen

  /// A shop that is signed in opens the website at [address] (null = its plain address; on a terminal always so).
  static Future<_App> open(WidgetTester t, {String? address, String? pin, bool lockOff = false, String lang = 'en'}) async {
    t.view
      ..physicalSize = const Size(720, 1440)
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    resetRemembered();
    addTearDown(resetRemembered);
    if (address != null) {
      t.platformDispatcher.defaultRouteNameTestValue = address;
      addTearDown(t.platformDispatcher.clearDefaultRouteNameTestValue);
    }
    String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    final ends = DateTime.now().add(const Duration(hours: 2)).millisecondsSinceEpoch ~/ 1000;
    SharedPreferences.setMockInitialValues({
      'app_locale': lang,
      'jwt_token': '${part({'alg': 'x'})}.${part({'sub': 'a', 'iat': ends - 7200, 'exp': ends})}.s',
      'current_entity_id': 'shop1', 'current_entity_type': 'STORE', 'current_phone': '07700000000',
    });
    final c = ProviderContainer();
    final app = _App(t, c, _Server()
      ..pin = pin
      ..lockOff = lockOff);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.navigation, (call) async {
      if (call.method != 'routeInformationUpdated') return null;
      final told = call.arguments as Map;
      if (told['replace'] == true && app.addresses.isNotEmpty) app.addresses.removeLast();
      app.addresses.add(told['uri'] as String);
      // The engine on the web forgets the opening address as soon as the app names one of its own.
      t.platformDispatcher.defaultRouteNameTestValue = '/';
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.navigation, null));
    addTearDown(t.platformDispatcher.clearDefaultRouteNameTestValue);
    c.read(dioProvider).httpClientAdapter = app.server;
    await t.pumpWidget(UncontrolledProviderScope(container: c, child: const IntesharApp()));
    await app.run(2500);
    return app;
  }

  Future<void> run(int ms) async {
    for (var i = 0; i < ms; i += 16) {
      await t.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> close() async {
    await t.pumpWidget(const SizedBox());
    c.dispose();
    await t.pump(const Duration(seconds: 30));
  }

  /// The page on screen: «first PIN», «PIN», «shop» or nothing known.
  String get page => [
        if (find.byType(PosPinSetupPage).evaluate().isNotEmpty) 'first PIN',
        if (find.byType(PosPinLockPage).evaluate().isNotEmpty) 'PIN',
        if (find.byType(PosHomePage).evaluate().isNotEmpty) 'shop',
      ].join(' + ');

  /// The phone's «back» in a browser: the address before this one.
  Future<void> back() async {
    addresses.removeLast();
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.navigation.name,
        SystemChannels.navigation.codec.encodeMethodCall(
            MethodCall('pushRouteInformation', {'location': addresses.last, 'state': null})),
        (_) {});
    await run(800);
  }

  Future<void> typeFirst(String pin, {String? again}) async {
    for (final (field, text) in [('pin-new', pin), ('pin-again', again ?? pin)]) {
      await t.enterText(find.descendant(of: find.byKey(ValueKey(field)), matching: find.byType(EditableText)), text);
    }
    await t.pump();
  }

  Future<void> save() async {
    await t.tap(find.text('Set PIN').first);
    await run(1500);
  }

  Future<void> pad(String pin) async {
    for (final d in pin.split('')) {
      await t.tap(find.text(d).first);
      await t.pump(const Duration(milliseconds: 40));
    }
    await run(1500);
  }
}

void main() {
  setUpAll(loadAppFonts);

  group('on the website', () {
    testWidgets('«back» after the first PIN stays with the cards that are open', (t) async {
      final app = await _App.open(t);
      expect(app.page, 'first PIN');
      await app.typeFirst('2580');
      await app.save();
      expect((app.page, app.server.pin), ('shop', '2580'));
      await t.tap(find.text('Zain').first);
      await app.run(500);
      expect(find.text('Zain 5000'), findsOneWidget);

      for (var i = 0; i < 3; i++) {
        await app.back();
        expect(app.page, 'shop', reason: 'press ${i + 1}');
        expect(find.text('Zain 5000'), findsOneWidget, reason: 'the page is as it was');
      }
      expect(app.server.asked('set-pin'), 1);
      await app.close();
    });

    testWidgets('«back» after the PIN stays too, and it is not asked again', (t) async {
      final app = await _App.open(t, pin: '2580');
      expect(app.page, 'PIN');
      await app.pad('2580');
      expect(app.page, 'shop');
      await app.back();
      expect(app.page, 'shop');
      await app.close();
    });

    // This shop opened the page again before it saved its PIN; what follows the confirmed location brought that page back.
    for (final address in ['/pos/pin-setup', '/pos/pin-lock', '/pos/home']) {
      testWidgets('opened at $address: one first PIN, also when the account is read again at once', (t) async {
        final app = await _App.open(t, address: address);
        expect(app.page, 'first PIN');
        await app.typeFirst('2580');
        await app.save();
        expect(app.page, 'shop');
        final read = app.c.read(authStateProvider.notifier).refresh();
        await app.run(1500);
        await read;
        expect(app.page, 'shop');
        await app.close();
      });

      testWidgets('opened at $address by a shop that has a PIN: it is asked for that one', (t) async {
        final app = await _App.open(t, address: address, pin: '2580');
        expect(app.page, 'PIN');
        await app.close();
      });

      testWidgets('opened at $address by a shop that switched its PIN off: the cards', (t) async {
        final app = await _App.open(t, address: address, pin: '2580', lockOff: true);
        expect(app.page, 'shop');
        await app.close();
      });
    }
  });

  group('a first PIN that is refused because there is one', () {
    testWidgets('the answer to the first try was lost: pressing again goes on', (t) async {
      final app = await _App.open(t);
      await app.typeFirst('2580');
      app.server.answerLost = true;
      await app.save();
      expect((app.page, app.server.pin), ('first PIN', '2580'));
      await app.run(4000); // «no connection» comes and goes
      await app.save();
      expect(app.page, 'shop');
      await app.close();
    });

    testWidgets('the agent has just set another: the app asks for it and says where a new one comes from', (t) async {
      final app = await _App.open(t);
      await app.typeFirst('2580');
      app.server.pin = '7777';
      await app.save();
      expect(app.page, 'PIN');
      expect(find.textContaining('This account already has a PIN'), findsOneWidget);
      await app.pad('1111');
      expect(find.textContaining('This account already has a PIN'), findsNothing);
      expect(find.text('Incorrect PIN — 4 tries left'), findsOneWidget);
      await app.pad('7777');
      expect(app.page, 'shop');
      await app.close();
    });

    testWidgets('pressed twice: sent once', (t) async {
      final app = await _App.open(t);
      await app.typeFirst('2580');
      await t.tap(find.text('Set PIN').first);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await app.run(1500);
      expect((app.page, app.server.asked('set-pin')), ('shop', 1));
      await app.close();
    });
  });

  testWidgets('the sentence in Arabic on a terminal', (t) async {
    final app = await _App.open(t, lang: 'ar');
    await app.typeFirst('2580');
    app.server.pin = '7777';
    await t.tap(find.text('تعيين الرمز').first);
    await app.run(1500);
    expect(app.page, 'PIN');
    expect(find.textContaining('هذا الحساب له رمز'), findsOneWidget);
    expect(t.takeException(), isNull);
    await app.close();
  });

  // Only a look in an iPhone shows the rest: there the hint asks for a code (`pinAutofill`), and no password is offered.
  testWidgets('a phone that keeps the password does not offer it for the PIN', (t) async {
    final app = await _App.open(t);
    expect(app.page, 'first PIN');
    final fields = t.widgetList<TextField>(find.byType(TextField)).toList();
    expect((fields.length, fields.every((f) => f.autofillHints == pinAutofill)), (2, true));
    expect(pinAutofill, isNull, reason: 'the app: no filling in at all');
    await app.close();
  });

  // What it does needs a browser to see: tools/local-preview/first-pin/dom.js lists the fields a page still holds.
  test('whoever asks a browser for a code empties the field when its page goes', () {
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final text = f.readAsStringSync();
      int said(String words) => words.allMatches(text).length;
      expect(said('    forgetTypedPin();\n'), said('autofillHints: pinAutofill'), reason: f.path);
    }
  });

  test('a PIN page is never the page to come back to', () {
    resetRemembered();
    expect(splashFor('/pos/pin-setup'), '/splash');
    expect(splashFor('/pos/pin-lock'), '/splash');
    expect(rememberedPage, isNull);
    expect(returnTo('/pos/home', '/pos/pin-setup'), '/pos/home');
    expect(returnTo('/pos/home', '/pos/pin-lock?x=1'), '/pos/home');
  });
}
