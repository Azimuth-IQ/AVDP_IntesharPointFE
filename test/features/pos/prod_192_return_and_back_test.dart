import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/utils/hand_off.dart';
import 'package:inteshar/features/pos/application/pos_pin_controller.dart';
import 'package:inteshar/features/pos/presentation/pos_home_page.dart';
import 'package:inteshar/features/pos/presentation/pos_pin_lock_page.dart';

import '../suppliers/rabiaa_kit.dart';

/// PROD-192 (the client, 31 Dec): put away and opened again, the app shows the cards; a swipe from the side (the phone's
/// «back») goes one step up and never closes it.
Future<void> _home(WidgetTester tester) => open(
    tester,
    FakeServer(data: {
      Endpoints.productSellable: (_) => [
            {'sku': 'Z5', 'name': 'Zain 5000', 'price': 5000.0, 'available': 9, 'affordable': 3, 'companyName': 'Zain'},
          ],
      Endpoints.balance: (_) => {'entityId': 'me', 'tier': 'WALLET', 'available': 32000},
    }),
    const PosHomePage(),
    height: 1400,
    session: () => FakeSession(type: 'STORE'),
    overrides: [posUnlockedProvider.overrideWith((_) => true)]);

/// Another app in front, then this one again, as Android tells it.
Future<void> _awayAndBack(WidgetTester tester) async {
  for (final s in const [
    AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused,
    AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
  await tester.pumpAndSettle();
}

/// The phone's «back». Answers whether the app closed.
Future<bool> _back(WidgetTester tester) async {
  var closed = false;
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'SystemNavigator.pop') closed = true;
    return null;
  });
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
  return closed;
}

int _tab(WidgetTester tester) => tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;

void main() {
  setUp(HandOff.reset);
  tearDown(HandOff.reset);

  testWidgets('back from another app: the cards page, from another tab and from a company\'s cards', (tester) async {
    await _home(tester);
    await tap(tester, find.text('Profile'));
    expect(find.text('Printer setup'), findsOneWidget);
    await _awayAndBack(tester);
    expect(_tab(tester), 0);
    expect(find.text('Zain'), findsOneWidget);

    await tap(tester, find.text('Zain'));
    expect(find.text('Zain 5000'), findsOneWidget);
    await _awayAndBack(tester);
    expect(find.text('Zain 5000'), findsNothing);
    expect(find.text('Zain'), findsOneWidget);
  });

  testWidgets('a sale that is open stays open', (tester) async {
    await _home(tester);
    await tap(tester, find.text('Zain'));
    await tap(tester, find.text('Zain 5000'));
    await _awayAndBack(tester);
    expect(byKey('pos-sell-and-copy'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(find.text('Zain 5000'), findsOneWidget, reason: 'and the cards under it are as they were');
  });

  testWidgets('a trip the app started itself (a share, a print) leaves the page as it was; the next one does not',
      (tester) async {
    await _home(tester);
    await tap(tester, find.text('Profile'));
    HandOff.mark();
    await _awayAndBack(tester);
    expect(_tab(tester), 4);
    await _awayAndBack(tester);
    expect(_tab(tester), 0);
  });

  testWidgets('the notification shade is no trip', (tester) async {
    await _home(tester);
    await tap(tester, find.text('Profile'));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(_tab(tester), 4);
  });

  testWidgets('«back»: to the cards, to the companies, and there it does nothing', (tester) async {
    await _home(tester);
    await tap(tester, find.text('Zain'));
    await tap(tester, find.text('Profile'));
    expect(await _back(tester), isFalse);
    expect(_tab(tester), 0);
    expect(find.text('Zain 5000'), findsOneWidget);
    expect(await _back(tester), isFalse);
    expect(find.text('Zain 5000'), findsNothing);
    expect(await _back(tester), isFalse, reason: 'the app stays open');
    expect(find.text('Zain'), findsOneWidget);
  });

  testWidgets('nor does it close the app at the code', (tester) async {
    await open(tester, FakeServer(), const PosPinLockPage(), height: 900, session: () => FakeSession(type: 'STORE'));
    expect(await _back(tester), isFalse);
    expect(find.byType(PosPinLockPage), findsOneWidget);
  });
}
