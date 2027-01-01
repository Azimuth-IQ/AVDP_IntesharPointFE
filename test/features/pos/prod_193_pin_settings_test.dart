import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/pos/application/pos_pin_controller.dart';
import 'package:inteshar/features/pos/presentation/pos_home_page.dart';
import 'package:inteshar/features/pos/presentation/pos_pin_lock_page.dart';
import 'package:inteshar/features/pos/presentation/pos_pin_setup_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../suppliers/rabiaa_kit.dart';

/// PROD-193 (the client, 31 Dec): the shop changes its PIN itself, sells many cards without it, and may switch it off:
/// «يقدر يلغي الرمز … ويطلع له تحذير أنه هو المسؤول عن حسابه».
class _Shop extends FakeSession {
  _Shop({this.lockOff = false}) : super(type: 'STORE');
  final bool lockOff;

  @override
  Future<AuthState> build() async => (await super.build() as AuthAuthenticated).copyWith(posLockOff: lockOff);
}

const _ok = {'reason': 'OK'};

Object? _wrong(Map<String, dynamic> _) => throw const ApiException('Invalid PIN', 403, {
      'status': 403, 'message': 'Invalid PIN', 'data': {'reason': 'WRONG_PIN', 'attemptsLeft': 2},
    });

FakeServer _server([Map<String, Object? Function(Map<String, dynamic>)> answer = const {}]) => FakeServer(data: {
      Endpoints.productSellable: (_) => [
            {
              'sku': 'Z5', 'name': 'Zain 5000', 'governorate': 'BAGHDAD', 'price': 5000.0, 'available': 90, 'affordable': 50,
              'companyName': 'Zain',
            },
          ],
      Endpoints.productBulkQuote: (_) => {'maxAllowed': 30, 'configuredLimit': 30, 'unitPrice': 5000.0},
      Endpoints.balance: (_) => {'entityId': 'me', 'tier': 'WALLET', 'available': 320000},
    }, answer: answer);

Future<void> _home(WidgetTester tester, FakeServer server,
        {bool lockOff = false, bool unlocked = true, String lang = 'en', double width = 360}) =>
    open(tester, server, const PosHomePage(),
        lang: lang, width: width, height: 1400, session: () => _Shop(lockOff: lockOff),
        overrides: [posUnlockedProvider.overrideWith((_) => unlocked)]);

Future<void> _type(WidgetTester tester, String field, String text) async {
  await tester.enterText(find.descendant(of: byKey(field), matching: find.byType(EditableText)), text);
  await tester.pump();
}

bool _on(WidgetTester tester) => tester.widget<Switch>(byKey('pos-pin-switch')).value;

void main() {
  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('at the start', () {
    testWidgets('the PIN is asked, as before', (tester) async {
      await _home(tester, _server(), unlocked: false);
      expect(find.text('at /pos/pin-lock'), findsOneWidget);
    });

    testWidgets('switched off: the cards at once, and nobody asks the server about a PIN', (tester) async {
      final server = _server();
      await _home(tester, server, unlocked: false, lockOff: true);
      expect(find.text('Zain'), findsOneWidget);
      expect(server.posted, isEmpty);
    });
  });

  testWidgets('many cards: the number and the total are confirmed, no PIN', (tester) async {
    final server = _server({Endpoints.productDrawBulk: (_) => throw const ApiException('Out of stock', 409)});
    await _home(tester, server);
    await tap(tester, find.text('Zain'));
    await tap(tester, find.text('Zain 5000'));
    for (var i = 1; i < 7; i++) {
      await tap(tester, find.byIcon(Icons.add));
    }
    await tap(tester, byKey('pos-sell-and-copy'));
    expect(find.textContaining('This sells 7 cards for'), findsOneWidget);
    expect(server.posted, isEmpty, reason: 'nothing is sold before the yes');
    await tap(tester, find.widgetWithText(FilledButton, 'Sell 7 cards'));
    expect(server.posted.map((p) => p.path), [Endpoints.productDrawBulk]);
  });

  group('changing it', () {
    Future<void> start(WidgetTester tester, FakeServer server, {String lang = 'en', double width = 360}) async {
      await _home(tester, server, lang: lang, width: width);
      await tap(tester, find.text(lang == 'ar' ? 'الحساب' : 'Profile'));
      await tap(tester, find.text(lang == 'ar' ? 'تغيير رمز نقطة البيع' : 'Change POS PIN'));
    }

    testWidgets('takes the present one; a wrong one says how many tries are left and the box stays', (tester) async {
      var answer = _wrong;
      final server = _server({Endpoints.authSetPin: (b) => answer(b)});
      await start(tester, server);

      // Nothing goes out while something is missing or does not match.
      await tap(tester, byKey('pin-send'));
      expect(find.text('Enter your current PIN'), findsOneWidget);
      expect(find.text('PIN must be 4 digits'), findsOneWidget);
      await _type(tester, 'pin-present', '1111');
      await _type(tester, 'pin-new', '٢٤٦٨'); // an Arabic keyboard
      await _type(tester, 'pin-again', '2469');
      await tap(tester, byKey('pin-send'));
      expect(find.text('PINs do not match'), findsOneWidget);
      expect(server.posted, isEmpty);

      await _type(tester, 'pin-again', '2468');
      await tap(tester, byKey('pin-send'));
      expect(find.text('Incorrect PIN — 2 tries left'), findsOneWidget);

      answer = (_) => _ok;
      await _type(tester, 'pin-present', '555555'); // an old one of six digits
      await tap(tester, byKey('pin-send'));
      expect(byKey('pin-send'), findsNothing);
      expect(find.text('PIN changed'), findsOneWidget);
      expect(server.posted, [
        sent(Endpoints.authSetPin, {'pin': '2468', 'currentPin': '1111'}),
        sent(Endpoints.authSetPin, {'pin': '2468', 'currentPin': '555555'}),
      ]);
    });

    testWidgets('fits a narrow terminal in Arabic', (tester) async {
      await start(tester, _server({Endpoints.authSetPin: _wrong}), lang: 'ar', width: 320);
      await _type(tester, 'pin-present', '1111');
      await _type(tester, 'pin-new', '2468');
      await _type(tester, 'pin-again', '2468');
      await tap(tester, byKey('pin-send'));
      expect(find.textContaining('بقيت 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the switch', () {
    testWidgets('off takes the PIN and says who answers for the sales; on takes nothing', (tester) async {
      var answer = _wrong;
      final server = _server({Endpoints.posLockOff: (b) => answer(b), Endpoints.posLockOn: (_) => 'ok'});
      await _home(tester, server);
      await tap(tester, find.text('Profile'));
      expect(_on(tester), isTrue);
      expect(find.text('When the app opens, and after 5 minutes away'), findsOneWidget);

      // Opened and left: it stays on.
      await tap(tester, byKey('pos-pin-switch'));
      expect(find.textContaining('you are responsible for every sale'), findsOneWidget);
      await tap(tester, find.text('Cancel'));
      expect(_on(tester), isTrue);

      await tap(tester, byKey('pos-pin-switch'));
      await _type(tester, 'pin-present', '9999');
      await tap(tester, byKey('pin-send'));
      expect(find.text('Incorrect PIN — 2 tries left'), findsOneWidget);
      answer = (_) => _ok;
      await _type(tester, 'pin-present', '1111');
      await tap(tester, byKey('pin-send'));
      expect(_on(tester), isFalse);
      expect(find.text('Off: you answer for every sale from this device'), findsOneWidget);

      await tap(tester, byKey('pos-pin-switch'));
      expect(_on(tester), isTrue);
      expect(server.posted, [
        sent(Endpoints.posLockOff, {'pin': '9999'}),
        sent(Endpoints.posLockOff, {'pin': '1111'}),
        sent(Endpoints.posLockOn, {}),
      ]);
    });

    testWidgets('refused by the server: it says so and stays as it was', (tester) async {
      await _home(tester, _server({Endpoints.posLockOn: (_) => throw const ApiException('boom', 500)}), lockOff: true);
      await tap(tester, find.text('Profile'));
      await tap(tester, byKey('pos-pin-switch'));
      expect(_on(tester), isFalse);
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('in Arabic on a narrow terminal', (tester) async {
      await _home(tester, _server(), lang: 'ar', width: 320);
      await tap(tester, find.text('الحساب'));
      expect(find.text('عند فتح التطبيق، وبعد 5 دقائق من تركه'), findsOneWidget);
      await tap(tester, byKey('pos-pin-switch'));
      expect(find.textContaining('أنت المسؤول عن كل عملية بيع'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  test('the app knows the switch from the account: at the start, and from the saved copy without a network', () async {
    SharedPreferences.setMockInitialValues({
      'jwt_token': 't', 'current_entity_id': 'me', 'current_entity_type': 'STORE', 'current_phone': '0770',
    });
    var online = true;
    final api = FakeServer(data: {
      Endpoints.entityMe: (_) => online
          ? {
              'id': 'me', 'type': 'STORE', 'meta': {'name': 'متجر'},
              'users': [
                {'phone': '0771', 'role': 'USER'},
                {'phone': '0770', 'role': 'USER', 'isPos': true, 'posLockOff': true},
              ],
            }
          : throw const ApiException('no network'),
    });
    Future<AuthAuthenticated> opened() async {
      final c = ProviderContainer(overrides: [apiClientProvider.overrideWithValue(api)]);
      addTearDown(c.dispose);
      return await c.read(authStateProvider.future) as AuthAuthenticated;
    }

    expect((await opened()).posLockOff, isTrue);
    await pumpEventQueue(); // the copy is written beside the start
    online = false;
    expect((await opened()).posLockOff, isTrue);
  });

  testWidgets('the two PIN pages: the shop\'s band goes from side to side, and «back» does not close the app', (tester) async {
    for (final page in const [PosPinLockPage(), PosPinSetupPage()]) {
      await open(tester, FakeServer(), page, height: 900, session: _Shop.new);
      expect(tester.getSize(byKey('pos-gate-band')).width, 360, reason: '$page');
      expect(tester.widget<PopScope>(find.byType(PopScope).first).canPop, isFalse);
    }
    // The first PIN: the two must match, and the app goes on to the cards.
    await _type(tester, 'pin-new', '2468');
    await _type(tester, 'pin-again', '2469');
    await tap(tester, find.text('Set PIN'));
    expect(find.text('PINs do not match'), findsOneWidget);
    await _type(tester, 'pin-again', '2468');
    await tap(tester, find.text('Set PIN'));
    expect(find.text('at /pos/home'), findsOneWidget);
  });

  test('nothing in a sale asks for the PIN', () {
    final home = File('lib/features/pos/presentation/pos_home_page.dart').readAsStringSync();
    expect(home, isNot(contains('verifyPin')));
  });
}
