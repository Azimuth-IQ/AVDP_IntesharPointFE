import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_page.dart';

import 'rabiaa_kit.dart';

/// PROD-133, the owner's model of 25 Dec 2026: HQ's wallet at Al-Rabiaa is its inventory of these cards. The first tab
/// of HQ's page: that inventory, the connection and whether Al-Rabiaa answers, and the sales that need HQ.
const _wallet = {
  'walletType': 'limited', 'walletBalance': 483500.0, 'walletReadAt': '2026-12-25T18:00:00Z', 'walletUnreadable': false,
  'limit': null, 'worth': 483500.0, 'withAgents': 100000.0, 'canGive': 383500.0,
};

/// The server's status with [more] over a healthy one.
Map<String, dynamic> _status([Map<String, dynamic> more = const {}]) => {
      'enabled': true, 'mode': 'live', 'keySet': true, 'connected': true,
      'checkedAt': '2026-12-25T18:00:00Z', 'okAt': '2026-12-25T18:00:00Z', 'latencyMs': 240,
      'amount': _wallet, 'offers': 7, 'cardsOnSale': 2, 'soldLastDay': 5, 'failedLastDay': 0, 'orders': const <String, int>{},
      ...more,
    };

Map<String, dynamic> _sale(String id, String status) => {
      'id': id, 'status': status, 'sku': 'NJ-1M', 'governorate': 'BASRA', 'createdAt': '2026-12-24T10:00:00Z',
      'responseMessage': 'Read timed out',
      'charges': [{'entityId': 's1', 'creditorId': 'm1', 'amount': 18000}, {'entityId': 'm1', 'creditorId': 'hq', 'amount': 17000}],
    };

/// [waiting] = the sales without an answer; asking again answers [check] and leaves [afterCheck].
FakeServer _server({
  Map<String, dynamic>? status,
  List<Map<String, dynamic>> waiting = const [],
  List<Map<String, dynamic>> recent = const [],
  Map<String, dynamic> check = const {},
  List<Map<String, dynamic>>? afterCheck,
  Map<String, Object? Function(Map<String, dynamic>)> answer = const {},
}) {
  var now = waiting;
  return FakeServer(data: {
    Endpoints.supplierStatus: (_) => status ?? _status(),
    Endpoints.supplierOrders: (p) => p['status'] == 'REVIEW' ? now : (p['status'] == null ? recent : const []),
    Endpoints.nojoomCards: (_) => {'cards': [{'sku': 'NJ-1M', 'name': '1 Month'}]},
    Endpoints.supplierSimulator: (_) => {'faults': const {}, 'sold': 0, 'openHolds': 0},
  }, answer: {
    Endpoints.supplierReconcile: (_) {
      now = afterCheck ?? now;
      return check;
    },
    ...answer,
  });
}

void main() {
  setUpAll(loadAppFonts);

  final inventory = byKey('nojoom-inventory');
  final connection = byKey('nojoom-connection');

  group('HQ\'s inventory', () {
    testWidgets('is the wallet: what it is worth, what main agents hold, what is left to give', (tester) async {
      await open(tester, _server(), const NojoomPage());
      expect(tester.widget<Text>(byKey('nojoom-worth')).data, '483,500 IQD');
      expect(texts(tester, inventory), containsAllInOrder(['With main agents', '100,000 IQD', 'Left to give', '383,500 IQD']));
      expect(find.textContaining('Top it up there and it changes here by itself'), findsOneWidget);
      expect(byKey('nojoom-set-limit'), findsNothing, reason: 'the wallet has its own limit');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a wallet without a limit: HQ types how far it may go, and can remove it', (tester) async {
      Map<String, dynamic> withLimit(double? v) => _status({
            'amount': {..._wallet, 'walletType': 'open', 'walletBalance': -50000.0, 'limit': v,
              'worth': v == null ? 0.0 : v - 50000, 'withAgents': 0.0, 'canGive': v == null ? 0.0 : v - 50000},
          });
      final server = _server(
          status: withLimit(null), answer: {Endpoints.supplierLimit: (b) => withLimit((b['amount'] as num?)?.toDouble())});
      await open(tester, server, const NojoomPage());
      expect(byKey('nojoom-needs-limit'), findsOneWidget);

      await tap(tester, byKey('nojoom-set-limit'));
      await tester.enterText(byKey('nojoom-amount'), '1000000');
      await tap(tester, byKey('nojoom-amount-save'));
      expect(server.posted.single, sent(Endpoints.supplierLimit, {'amount': 1000000.0}));
      expect(byKey('nojoom-needs-limit'), findsNothing);
      expect(tester.widget<Text>(byKey('nojoom-worth')).data, '950,000 IQD');

      await tap(tester, byKey('nojoom-set-limit'));
      expect(tester.widget<TextField>(byKey('nojoom-amount')).controller!.text, '1,000,000');
      await tester.enterText(byKey('nojoom-amount'), '');
      await tap(tester, byKey('nojoom-amount-save'));
      expect(server.posted.last.body, {'amount': null});
    });

    testWidgets('Al-Rabiaa not answering: HQ reads the whole line on a phone (it was a pill, cut at the edge)', (tester) async {
      await open(tester, _server(status: _status({'amount': {..._wallet, 'walletUnreadable': true, 'canGive': 0.0}})),
          const NojoomPage(), lang: 'ar');
      final line = tester.getRect(byKey('nojoom-not-answering'));
      expect(line.left, greaterThan(16));
      expect(line.right, lessThan(360 - 16));
      expect(line.height, greaterThan(20), reason: 'it wraps onto a second line');
    });

    testWidgets('low, reserved cards, and a sale refused today — not one of three days ago', (tester) async {
      String ago(Duration d) => DateTime.now().toUtc().subtract(d).toIso8601String();
      Map<String, dynamic> low(Duration refused) => _status({
            'walletLow': true, 'walletHeld': 85000.0, 'walletHeldCards': 1, 'lowBelow': 500000.0, 'walletEmptyAt': ago(refused),
          });
      await open(tester, _server(status: low(const Duration(minutes: 20))), const NojoomPage());
      expect(find.text('Low — top it up'), findsOneWidget);
      expect(find.text('Reserved right now: 1 card, 85,000 IQD'), findsOneWidget);
      expect(find.textContaining('because the wallet could not cover it'), findsOneWidget);
      expect(find.text('HQ is told when the wallet falls below 500,000 IQD'), findsOneWidget);

      await open(tester, _server(status: low(const Duration(days: 3))), const NojoomPage(key: ValueKey('again')));
      expect(find.textContaining('because the wallet could not cover it'), findsNothing);
    });

    testWidgets('the main agents hold more than the wallet has: said, in red', (tester) async {
      await open(tester, _server(status: _status({'amount': {..._wallet, 'worth': 60000.0, 'canGive': -40000.0}})), const NojoomPage());
      expect(byKey('nojoom-over-given'), findsOneWidget);
    });
  });

  group('the connection', () {
    testWidgets('answering, and how selling went', (tester) async {
      await open(tester, _server(), const NojoomPage());
      expect(texts(tester, connection), containsAllInOrder(
          ['Connected', 'Al-Rabiaa is answering', 'Cards on sale', '2', 'Sold in 24 hours', '5', 'Failed in 24 hours', '0']));
      expect(byKey('nojoom-down'), findsNothing);
    });

    testWidgets('not answering: since when, and what it said', (tester) async {
      await open(tester, _server(status: _status({'downSince': '2026-12-25T17:58:00Z', 'lastError': 'No answer within 6 s'})),
          const NojoomPage());
      expect(byKey('nojoom-down'), findsOneWidget);
      expect(find.text('Sales of these cards are refused, and nothing is charged.'), findsOneWidget);
      expect(find.text('No answer within 6 s'), findsOneWidget);
      expect(find.textContaining('answered in'), findsNothing);
    });

    testWidgets('disconnecting asks first and says what stays; connecting again asks too', (tester) async {
      final server = _server(answer: {
        Endpoints.supplierConnection: (b) => _status({
              'connected': b['connected'], 'connectionChangedBy': '07705371953', 'connectionChangedAt': '2026-12-25T18:05:00Z',
            }),
      });
      await open(tester, server, const NojoomPage());
      await tap(tester, byKey('nojoom-connect'));
      expect(find.textContaining('Amounts, prices and reports stay'), findsOneWidget);
      expect(server.posted, isEmpty, reason: 'nothing is sent before the answer');
      await confirm(tester);
      expect(server.posted.single, sent(Endpoints.supplierConnection, {'connected': false}));
      expect(find.textContaining('Disconnected by 07705371953'), findsOneWidget);

      await tap(tester, byKey('nojoom-connect'));
      await confirm(tester);
      expect(server.posted.last.body, {'connected': true});
    });

    testWidgets('testing it says whether Al-Rabiaa answered', (tester) async {
      var down = false;
      final server = _server(answer: {
        Endpoints.supplierTest: (_) => _status({
              if (down) 'downSince': '2026-12-25T18:05:00Z' else 'key': {'apiKeyPrefix': 'nj_live_ab'},
            }),
      });
      await open(tester, server, const NojoomPage());
      await tap(tester, byKey('nojoom-test'));
      expect(find.text('Al-Rabiaa answered'), findsOneWidget);
      expect(find.text('Our key: nj_live_ab…'), findsOneWidget);
      down = true;
      await tap(tester, byKey('nojoom-test'));
      expect(find.text('Al-Rabiaa did not answer'), findsOneWidget);
    });

    testWidgets('prices that lose money are said here, with the way to them', (tester) async {
      await open(tester, _server(status: _status({'losses': 2})), const NojoomPage());
      expect(find.text('2 prices lose money'), findsOneWidget);
      await tap(tester, byKey('nojoom-see-losses'));
      expect(tester.widget<ChoiceChip>(byKey('nojoom-tab-prices')).selected, isTrue);
    });

    testWidgets('an HQ user without the sections reads it all and changes nothing', (tester) async {
      await open(tester, _server(waiting: [_sale('b', 'NEEDS_REVIEW')]), const NojoomPage(),
          session: () => FakeSession(only: {Capability.MANAGE_PRICING}));
      expect(byKey('nojoom-worth'), findsOneWidget);
      expect(byKey('nojoom-connect'), findsNothing);
      expect(byKey('nojoom-set-low'), findsNothing);
      expect(find.text('Enter code'), findsNothing, reason: 'the server refuses it without the catalog section');
    });
  });

  group('unconfirmed sales', () {
    final ask = byKey('supplier-ask-now');

    testWidgets('none: the page says so and has no button to wonder about', (tester) async {
      await open(tester, _server(), const NojoomPage());
      expect(find.text('None. Every sale is confirmed.'), findsOneWidget);
      expect(ask, findsNothing);
    });

    testWidgets('one is waiting: what it means, and the button says what came of it', (tester) async {
      final server = _server(waiting: [_sale('a', 'UNKNOWN')], check: {'recovered': 1}, afterCheck: []);
      await open(tester, server, const NojoomPage());
      expect(find.text('1 Month · Basra'), findsOneWidget);
      expect(find.textContaining('18,000 IQD'), findsOneWidget, reason: 'what the shop paid');
      expect(find.textContaining('Settle it yourself only if Al-Rabiaa told you what happened'), findsOneWidget);
      expect(find.text('Read timed out'), findsNothing, reason: 'the technical answer is not what HQ needs');
      expect(find.textContaining('It never buys a second card'), findsOneWidget);
      await tap(tester, ask);
      expect(server.posted.single.path, Endpoints.supplierReconcile);
      expect(find.text('Completed, the shop has its code: 1'), findsOneWidget);
      expect(find.text('None. Every sale is confirmed.'), findsOneWidget);
      expect(ask, findsNothing);
    });

    testWidgets('Al-Rabiaa still does not answer: it says that, not «checked»', (tester) async {
      await open(tester, _server(waiting: [_sale('a', 'UNKNOWN')]), const NojoomPage());
      await tap(tester, ask);
      expect(find.text('Al-Rabiaa has not answered yet. The system asks again every minute.'), findsOneWidget);
    });

    testWidgets('only HQ can settle it: what to do is written, and asking again is not offered', (tester) async {
      await open(tester, _server(waiting: [_sale('b', 'NEEDS_REVIEW')]), const NojoomPage());
      expect(find.textContaining('Al-Rabiaa charged us, but the code never arrived'), findsOneWidget);
      expect(find.text('Enter code'), findsOneWidget);
      expect(ask, findsNothing);
    });

    testWidgets('what HQ must settle stands above what Al-Rabiaa still has to answer', (tester) async {
      await open(tester, _server(waiting: [_sale('a', 'UNKNOWN'), _sale('b', 'NEEDS_REVIEW')]), const NojoomPage());
      expect(tester.getTopLeft(find.text('Needs you')).dy, lessThan(tester.getTopLeft(find.text('Waiting for Al-Rabiaa')).dy));
    });
  });

  testWidgets('recent sales: the shop by its name; what went wrong stays only under a sale that failed', (tester) async {
    final server = _server(recent: [
      {..._sale('a', 'SUCCEEDED'), 'sellerName': 'موبايلات الكرادة', 'operatorPhone': '07700000005'},
      {..._sale('b', 'FAILED'), 'responseMessage': 'Out of stock at Al-Rabiaa'},
    ]);
    await open(tester, server, const NojoomPage());
    expect(find.textContaining('موبايلات الكرادة · 07700000005 · '), findsOneWidget);
    expect(find.text('Read timed out'), findsNothing, reason: 'the card arrived in the end');
    expect(find.text('Out of stock at Al-Rabiaa'), findsOneWidget);
  });

  testWidgets('how a sale ended is said in the page\'s language; what HQ typed stays as typed', (tester) async {
    final server = _server(
      status: _status({'failedLastDay': 1, 'lastFailedAt': '2026-12-25T17:00:00Z', 'lastFailure': 'Not charged by the supplier'}),
      recent: [
        {..._sale('a', 'SUCCEEDED'), 'resolution': 'Code entered by HQ — وصلنا بالهاتف'},
        {..._sale('b', 'FAILED'), 'responseMessage': 'Not sold by the supplier: Card is no longer available'},
        {..._sale('c', 'REFUNDED'), 'resolution': 'Refunded by the supplier; passed down by HQ'},
      ],
    );
    await open(tester, server, const NojoomPage(), lang: 'ar');
    expect(find.text('أدخلت الإدارة الكود — وصلنا بالهاتف'), findsOneWidget);
    expect(find.text('لم تبعها الرابعة: Card is no longer available'), findsOneWidget);
    expect(find.textContaining('لم تحتسبها الرابعة علينا'), findsOneWidget);
    expect(find.text('مُباعة · أرجعتها الرابعة'), findsOneWidget);
    expect(find.textContaining('supplier'), findsNothing);
  });

  testWidgets('the test supplier is given a wallet from here', (tester) async {
    final server = _server(status: _status({'mode': 'simulator'}));
    await open(tester, server, const NojoomPage());
    expect(find.text('Test supplier'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('simulator-state'))).data, contains('No wallet'));
    await tap(tester, find.widgetWithText(DropdownButtonFormField<String>, 'Test wallet'));
    await tap(tester, find.text('limited').last);
    await tap(tester, find.byKey(const Key('simulator-wallet-set')));
    expect(server.posted.single, sent(Endpoints.supplierSimulatorWallet, {'type': 'limited', 'balance': 100000.0}));
  });

  testWidgets('switched off on this server: the page says so and asks for nothing', (tester) async {
    final server = _server();
    await open(tester, server, const NojoomPage(), session: () => FakeSession(on: false));
    expect(find.text('Al-Rabiaa\'s cards are switched off on this server.'), findsOneWidget);
    expect(server.read, isEmpty, reason: 'the server answers 503 while it is off');
  });

  for (final (lang, width) in [('ar', 360.0), ('ar', 1280.0), ('en', 1280.0)]) {
    testWidgets('fits in $lang at $width, at its fullest', (tester) async {
      await open(
          tester,
          _server(
            status: _status({
              'mode': 'simulator', 'walletLow': true, 'walletHeld': 85000.0, 'walletHeldCards': 1, 'losses': 3, 'failedLastDay': 2,
              'lastFailedAt': '2026-12-25T17:00:00Z', 'lastFailure': 'OUT_OF_STOCK', 'lowBelow': 500000.0,
              'amount': {..._wallet, 'walletType': 'open', 'walletBalance': -1234567890.0, 'limit': 9999999999.0, 'worth': 8765432109.0},
            }),
            waiting: [_sale('a', 'UNKNOWN'), _sale('b', 'NEEDS_REVIEW')],
          ),
          const NojoomPage(),
          lang: lang,
          width: width);
      expect(tester.takeException(), isNull);
      expect(tester.getRect(inventory).top == tester.getRect(connection).top, width > 1000,
          reason: 'side by side on a computer, one under the other on a phone');
    });
  }

  testWidgets('the server refusing a change says why', (tester) async {
    final server = _server(answer: {
      Endpoints.supplierLowBelow: (_) => throw const ApiException('Requires CREATE_TRANSACTIONS capability for this section', 403),
    });
    await open(tester, server, const NojoomPage());
    await tap(tester, byKey('nojoom-set-low'));
    await tester.enterText(byKey('nojoom-amount'), '50000');
    await tap(tester, byKey('nojoom-amount-save'));
    expect(find.textContaining('Requires CREATE_TRANSACTIONS'), findsOneWidget);
  });
}
