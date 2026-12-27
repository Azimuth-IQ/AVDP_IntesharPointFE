import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/pos/application/pos_pin_controller.dart';
import 'package:inteshar/features/pos/presentation/pos_home_page.dart';
import 'package:inteshar/features/pos/presentation/pos_sales_panel.dart';
import 'package:inteshar/features/pos/presentation/pos_statement_panel.dart';

import 'rabiaa_kit.dart';

/// Al-Rabiaa's cards at the shop's counter (PROD-133): sold like any other card, from the shop's normal balance, one at
/// a time, and the code is on the screen only after the sale.
Map<String, Object?> _card({int affordable = 1}) => {
      'sku': 'NJ-1M', 'name': 'Nojoom Alrabiaa 1 Month', 'governorate': 'BAGHDAD', 'price': 25000.0, 'available': 999,
      'affordable': affordable, 'live': true, 'companyName': 'نجوم الرابعة',
    };

const _code = '1234567890';

Map<String, Object?> _sold() => {
      'operationId': 'op-1', 'receiptNo': 7, 'companyName': 'نجوم الرابعة',
      'product': {
        'id': 'live-1', 'serialNumber': 'NJ-501', 'pin': _code, 'status': 'PRINTED',
        'productDefinition': {'id': 'd1', 'sku': 'NJ-1M', 'name': 'Nojoom Alrabiaa 1 Month', 'defaultPrice': 25000.0},
      },
    };

FakeServer _server({int affordable = 1, num balance = 32000, Object? Function()? sale}) => FakeServer(data: {
      Endpoints.productSellable: (_) => [_card(affordable: affordable)],
      Endpoints.balance: (_) => {'entityId': 'me', 'tier': 'WALLET', 'available': balance},
    }, answer: {
      Endpoints.productDraw: (_) => sale == null ? _sold() : sale(),
    });

Future<void> _openCard(WidgetTester tester, FakeServer server, {String lang = 'en', double width = 390}) async {
  await open(tester, server, const PosHomePage(),
      lang: lang, width: width, height: 1400, session: () => FakeSession(type: 'STORE'),
      overrides: [posUnlockedProvider.overrideWith((_) => true)]);
  await tap(tester, find.text('نجوم الرابعة'));
  await tap(tester, find.text('Nojoom Alrabiaa 1 Month'));
}

void main() {
  setUpAll(loadAppFonts);

  testWidgets('one card is sold at the price shown; its code comes only with the sale', (tester) async {
    final server = _server();
    await _openCard(tester, server);
    expect(find.textContaining('25,000'), findsOneWidget);
    expect(find.text('Bought from the supplier when sold'), findsOneWidget);
    expect(find.textContaining('12345'), findsNothing);
    expect(server.read.map((r) => r.path), isNot(contains(Endpoints.productBulkQuote)), reason: 'the server refuses it for these cards');
    expect(server.posted, isEmpty);

    await tap(tester, find.text('Sell & reveal'));
    expect(server.posted.map((r) => r.path), [Endpoints.productDraw]);
    expect(server.queries.single, allOf(containsPair('sku', 'NJ-1M'), containsPair('governorate', 'BAGHDAD')));
    expect(server.queries.single['clientRef'], isNotEmpty, reason: 'a second tap must find the same sale');
    expect(find.textContaining('12345', findRichText: true), findsWidgets);
  });

  testWidgets('the main agent has none left: the shop is told so, and that nothing was sold', (tester) async {
    final server = _server(sale: () => throw ApiException('AGENT_STOCK_EMPTY — the main agent has none of these cards left to sell', 409));
    await _openCard(tester, server);
    await tap(tester, find.text('Sell & reveal'));
    expect(find.text('Your main agent has run out of this card.'), findsOneWidget);
    expect(find.textContaining('12345', findRichText: true), findsNothing);
  });

  testWidgets('the supplier refuses: nothing was sold; the buttons keep their whole words on a narrow phone', (tester) async {
    void whole(String label) {
      final drawn = tester.renderObject<RenderParagraph>(find.descendant(of: find.text(label), matching: find.byType(RichText)));
      expect(drawn.didExceedMaxLines, isFalse, reason: '«$label» is cut');
    }

    for (final (lang, cancel, sell, again, said) in [
      ('ar', 'إلغاء', 'بيع وإظهار', 'أعد المحاولة', 'لم تُبَع أي بطاقة'),
      ('en', 'Cancel', 'Sell & reveal', 'Retry', 'No card was sold'),
    ]) {
      final server = _server(sale: () => throw ApiException('SUPPLIER_FAILED — the supplier did not sell this card', 409));
      await _openCard(tester, server, lang: lang, width: 360);
      whole(cancel);
      whole(sell);
      await tap(tester, find.text(sell));
      expect(find.textContaining(said), findsOneWidget);
      whole(again);
    }
  });

  testWidgets('a sale that is not confirmed yet: the message names the button that is on the screen', (tester) async {
    for (final failure in [
      ApiException('SALE_PROCESSING — the supplier has not confirmed this sale yet', 202),
      ApiException('Connection lost', null),
    ]) {
      for (final (lang, button, said) in [('ar', 'أعد المحاولة', 'اضغط "أعد المحاولة"'), ('en', 'Retry', 'Tap Retry')]) {
        final server = _server(sale: () => throw failure);
        await _openCard(tester, server, lang: lang, width: 360);
        await tap(tester, find.text(lang == 'ar' ? 'بيع وإظهار' : 'Sell & reveal'));
        expect(find.textContaining(said), findsOneWidget);
        expect(find.text(button), findsOneWidget);
      }
    }
  });

  testWidgets('a balance that does not cover the card: asked once more, then said, and nothing is sold', (tester) async {
    final server = _server(affordable: 0, balance: 10000);
    await _openCard(tester, server);
    server.read.clear();
    await tap(tester, find.text('Sell & reveal'));
    expect(server.read.map((r) => r.path), [Endpoints.balance]);
    expect(find.textContaining('10,000'), findsWidgets);
    expect(server.posted, isEmpty);
  });

  testWidgets('balance that arrived since the list was read is enough to sell', (tester) async {
    final server = _server(affordable: 0, balance: 25000);
    await _openCard(tester, server);
    await tap(tester, find.text('Sell & reveal'));
    expect(server.posted.map((r) => r.path), [Endpoints.productDraw]);
  });

  group('a sale the supplier had not answered for, in «التقارير»', () {
    Map<String, Object?> row({String? live}) => {
          'id': 'op-1', 'receiptNo': 7, 'storeId': 'me', 'sku': 'NJ-1M', 'productName': 'Nojoom Alrabiaa 1 Month',
          'createdAt': '2026-12-27T10:00:00Z', 'soldPrice': 25000, 'printed': false, 'idempotencyKey': 'draw-NJ-1M-1',
          'liveStatus': live, if (live == null) 'serialNumber': 'NJ-501', if (live == null) 'productId': 'live-1',
        };
    FakeServer reports(String? live, Object? Function() sale) => FakeServer(data: {
          Endpoints.productPrintOperations: (_) => [row(live: live)],
          Endpoints.productPrintOperationsSummary: (_) => {'cards': 1, 'total': 25000.0, 'notPrinted': live == null ? 1 : 0},
        }, answer: {Endpoints.productDrawRecover: (_) => sale()});
    Future<void> show(WidgetTester tester, FakeServer server) =>
        open(tester, server, const PosSalesPanel(), session: () => FakeSession(type: 'STORE'));

    testWidgets('it is asked about by its own key, and its card opens once it has one', (tester) async {
      final server = reports('UNKNOWN', _sold);
      await show(tester, server);
      expect(find.text('Waiting for confirmation'), findsOneWidget);
      expect(find.text('Not printed'), findsOneWidget, reason: 'only the filter: there is nothing to print yet');
      expect(find.textContaining('SN'), findsNothing);
      await tap(tester, find.text('Check now'));
      expect(server.posted.map((r) => r.path), [Endpoints.productDrawRecover]);
      expect(server.queries.single, {'clientRef': 'draw-NJ-1M-1'});
      expect(find.text(_code), findsOneWidget);
    });

    testWidgets('still no answer, or given back: the shop is told which', (tester) async {
      for (final (failure, said) in [
        (ApiException('SALE_PROCESSING — not confirmed yet', 202), 'Do not sell it again'),
        (ApiException('SALE_FAILED — refunded', 409), 'nothing was taken from your balance'),
        (ApiException('No sale found to recover', 404), 'nothing was taken from your balance'),
      ]) {
        await show(tester, reports('PENDING', () => throw failure));
        await tap(tester, find.text('Check now'));
        expect(find.textContaining(said), findsOneWidget, reason: failure.message);
      }
    });

    testWidgets('it is not among the ones to print again; a sold card is', (tester) async {
      for (final (live, shown) in [('REVIEW', findsNothing), (null, findsOneWidget)]) {
        await show(tester, reports(live, _sold));
        await tap(tester, find.widgetWithText(FilterChip, 'Not printed'));
        expect(find.textContaining('Nojoom Alrabiaa 1 Month'), shown, reason: '$live');
      }
    });
  });

  testWidgets('the shop\'s statement gives a card\'s whole name, also where its price came back', (tester) async {
    Map<String, Object?> row(String type, String label, double amount, double after, [int? receipt]) => {
          'at': '2026-12-25T10:00:00Z', 'type': type, 'label': label, 'amount': amount, 'balanceAfter': after,
          'receiptNo': receipt, 'printed': receipt == null ? null : true,
        };
    final server = FakeServer(data: {
      Endpoints.posStatementPage: (_) => {
            'items': [
              row('REFUND', 'Nojoom Alrabiaa 1 Month', 25000, 125000),
              row('SALE', 'Nojoom Alrabiaa 1 Month', -25000, 100000, 12),
              row('SALE', 'Nojoom Alrabiaa 6 Month', -110000, 125000, 11),
            ],
            'page': 0, 'size': 50, 'hasMore': false,
            'openingBalance': 235000.0, 'closingBalance': 125000.0, 'windowOpeningBalance': 235000.0,
          },
    });
    await open(tester, server, const PosStatementPanel(), session: () => FakeSession(type: 'STORE'));
    for (final name in [
      'Refunded: Nojoom Alrabiaa 1 Month',
      'Nojoom Alrabiaa 1 Month  ·  #12',
      'Nojoom Alrabiaa 6 Month  ·  #11',
    ]) {
      final drawn = tester.renderObject<RenderParagraph>(find.descendant(of: find.text(name), matching: find.byType(RichText)));
      expect(drawn.didExceedMaxLines, isFalse, reason: '«$name» is cut');
    }
  });
}
