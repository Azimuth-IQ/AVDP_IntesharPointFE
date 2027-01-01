import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/inventory/domain/card_trace.dart';
import 'package:inteshar/features/inventory/presentation/print_operations_page.dart';

import '../suppliers/rabiaa_kit.dart';

/// PROD-207, the client on 31 Dec: he types a serial number and sees when and with which upload the card came, who sold it
/// and when. On «عمليات الطباعة», which knew only the sale.
const _serial = '9647000000000011';
const _holder = {'id': 'a1', 'name': 'الانتشار', 'type': 'AGENT1'};
const _upload = {'at': '2026-12-29T13:03:11Z', 'by': '07800000001', 'cards': 1498};

Map<String, dynamic> _card(String state, [Map<String, dynamic> more = const {}]) => {
      'serialNumber': _serial, 'sku': 'ZAIN15', 'name': 'زين 15,000', 'company': 'ZAIN', 'governorate': 'BAGHDAD',
      'expiryDate': '2031-05-01', 'state': state, 'bought': false, 'upload': _upload, 'holder': _holder, ...more,
    };

final _sold = _card('SOLD', {
  'sale': {
    'at': '2026-12-31T21:30:05Z', 'receiptNo': 12, 'price': 15400.0, 'operator': '07900000002',
    'shop': {'id': 's1', 'name': 'موبايلات الكرادة', 'type': 'STORE'},
    'agents': [{'id': 'sub', 'name': 'وكيل الكرادة', 'type': 'AGENT2'}, _holder],
  },
});

Map<String, dynamic> _sale(int receipt, String serial, {String shop = 's1'}) => {
      'id': 'op-$shop-$receipt', 'receiptNo': receipt, 'storeId': shop, 'storeName': 'متجر $shop', 'serialNumber': serial,
      'productName': 'زين 15,000', 'createdAt': '2026-12-31T21:30:05Z',
    };

FakeServer _server({List<Map<String, dynamic>> cards = const [], List<Map<String, dynamic>> sales = const []}) => FakeServer(data: {
      Endpoints.productTrace: (_) => cards,
      Endpoints.productPrintOperations: (_) => sales,
    });

Future<void> _search(WidgetTester tester, String typed) async {
  await tester.enterText(find.byType(TextField), typed);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pumpAndSettle();
}

Finder get _found => byKey('card-trace-$_serial');
Finder _onIt(String words) => find.descendant(of: _found, matching: find.text(words));

void main() {
  setUpAll(loadAppFonts);

  testWidgets('opening the page asks for the sales alone', (tester) async {
    final server = _server(sales: [_sale(3, 'A-1')]);
    await open(tester, server, const PrintOperationsPage());
    expect(server.read.map((r) => r.path), [Endpoints.productPrintOperations]);
    expect(find.text('#3'), findsOneWidget);
  });

  testWidgets('an unsold card: its upload and whose stock it is in', (tester) async {
    final server = _server(cards: [_card('IN_STOCK')]);
    await open(tester, server, const PrintOperationsPage());
    await _search(tester, ' $_serial ');
    expect(server.read.last.params, {'serial': _serial});
    expect(_onIt('زين 15,000 · ZAIN'), findsOneWidget);
    expect(_onIt('Not sold'), findsOneWidget);
    expect(_onIt('2026-12-29 16:03:11'), findsOneWidget, reason: 'Baghdad time');
    expect(_onIt('07800000001'), findsOneWidget);
    expect(_onIt('1,498'), findsOneWidget);
    expect(_onIt('The stock of الانتشار'), findsOneWidget);
    expect(_onIt('Baghdad'), findsOneWidget);
    expect(_onIt('Sale'), findsNothing);
    expect(find.textContaining('No card and no sale'), findsNothing);
  });

  testWidgets('a sold card: shop, agents, time and receipt; its sale is not listed twice', (tester) async {
    await open(tester, _server(cards: [_sold], sales: [_sale(12, _serial), _sale(12, 'X-$_serial', shop: 's2')]), const PrintOperationsPage());
    await _search(tester, _serial);
    for (final words in ['Sold', 'موبايلات الكرادة', 'وكيل الكرادة', 'الانتشار', '2027-01-01 00:30:05', '#12', '07900000002',
        '2026-12-29 16:03:11']) {
      expect(_onIt(words), findsOneWidget, reason: words);
    }
    expect(find.descendant(of: _found, matching: find.textContaining('15,400')), findsOneWidget);
    expect(_onIt('Where it is now'), findsNothing);
    expect(_onIt('From the stock of'), findsNothing, reason: 'its main agent stands there already');
    expect(find.text('#12'), findsNWidgets(2), reason: 'on the card, and the other shop\'s own sale with a longer number');
    expect(find.text('متجر s1'), findsNothing);
    expect(find.text('متجر s2'), findsOneWidget);
  });

  testWidgets('the shop was moved to another main agent since', (tester) async {
    final moved = {..._sold, 'sale': {...(_sold['sale'] as Map), 'agents': [{'id': 'a2', 'name': 'تجريبي', 'type': 'AGENT1'}]}};
    await open(tester, _server(cards: [moved]), const PrintOperationsPage());
    await _search(tester, _serial);
    expect(texts(tester, _found), containsAllInOrder(['تجريبي', 'From the stock of', 'الانتشار']));
  });

  testWidgets('taken back, back in headquarters\' stock, paused, bought at the sale, and an upload without a name', (tester) async {
    Future<List<String>> shown(Map<String, dynamic> card) async {
      await open(tester, _server(cards: [card]), const PrintOperationsPage());
      await _search(tester, _serial);
      return texts(tester, _found);
    }

    const hq = {'id': 'hq', 'name': 'Inteshar Point', 'type': 'INTESHAR'};
    expect(await shown(_card('TAKEN_BACK', {'holder': hq, 'takenBack': {'at': '2026-12-30T10:00:00Z', 'by': '07800000001', 'from': _holder}})),
        containsAllInOrder(['Retired', "Headquarters' stock", 'Taken back', '2026-12-30 13:00:00', 'Taken from', 'الانتشار']));
    expect(await shown(_card('IN_STOCK', {'holder': hq, 'cameBackFrom': _holder})),
        containsAllInOrder(['Not sold', "Headquarters' stock", 'Before that', 'الانتشار']));
    expect(await shown(_card('PAUSED')), containsAllInOrder(['Paused', 'Its upload is paused, so no shop can sell it']));
    expect(await shown(_card('EXPIRED')), contains('Expired'));
    expect(await shown(_card('IN_STOCK', {'upload': {'at': '2026-12-01T00:00:00Z', 'cards': 10}})),
        containsAllInOrder(['Uploaded by', 'Not recorded for earlier uploads']));
    final bought = {..._sold, 'bought': true}..remove('upload');
    expect(await shown(bought), contains('Bought from the supplier at the moment of the sale'));
    final noSale = {..._sold}..remove('sale');
    expect(await shown(noSale), contains('The sale is not on record'));
  });

  testWidgets('nothing has this number', (tester) async {
    await open(tester, _server(), const PrintOperationsPage());
    expect(find.text('No sales yet'), findsOneWidget);
    await _search(tester, '123');
    expect(find.textContaining('No card and no sale has this number'), findsOneWidget);
  });

  testWidgets('Arabic on a phone, typed with Arabic digits', (tester) async {
    final server = _server(cards: [_sold]);
    await open(tester, server, const PrintOperationsPage(), lang: 'ar');
    await _search(tester, '٩٦٤٧٠٠٠٠٠٠٠٠٠٠١١');
    expect(server.read.last.params, {'serial': _serial});
    expect(texts(tester, _found), containsAllInOrder(
        ['مباع', 'السيريال', 'المحافظة', 'بغداد', 'الرفع', 'التاريخ', 'كروت الرفعة', 'البيع', 'المتجر', 'الوكيل الفرعي', 'الوكيل الرئيسي', 'السعر']));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a slower answer to an earlier search does not replace the newer one', (tester) async {
    final server = _Slow();
    await open(tester, server, const PrintOperationsPage());
    await tester.enterText(find.byType(TextField), 'OLD');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.enterText(find.byType(TextField), _serial);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(_found, findsOneWidget);
    server.old.complete();
    await tester.pumpAndSettle();
    expect(_found, findsOneWidget);
    expect(byKey('card-trace-OLD'), findsNothing);
  });

  test('a card of a newer server, or an empty one, does not break the page', () {
    final c = CardTrace.fromJson({'serialNumber': 'S', 'sku': 'K', 'state': 'SOMETHING_NEW', 'sale': {'agents': [null, 3]}});
    expect((c.name, c.state, c.uploadedCards, c.holder), ('K', CardState.inStock, 0, null));
    expect(c.sale!.agents, isEmpty);
  });
}

class _Slow extends FakeServer {
  final old = Completer<void>();

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    final serial = params?['serial'];
    if (serial == 'OLD') await old.future;
    return Response(requestOptions: RequestOptions(path: path), statusCode: 200, data: {
      'status': 200, 'message': 'ok',
      'data': serial == null ? const [] : [{..._card('IN_STOCK'), 'serialNumber': serial}],
    });
  }
}
