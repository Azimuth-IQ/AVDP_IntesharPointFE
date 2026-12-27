import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/pos/application/pos_pin_controller.dart';
import 'package:inteshar/features/pos/presentation/pos_home_page.dart';
import 'package:inteshar/features/pos/presentation/pos_sales_panel.dart';
import 'package:inteshar/features/pos/presentation/pos_tiles.dart';

import '../suppliers/rabiaa_kit.dart';

/// PROD-057: selling an Asiacell top-up or bundle at the counter: the owner's picture of 27 Dec 2026 — the parts of one
/// company, the number and its check, the second look, the sale, and what happens when nobody answers.
const _asiacell = 'آسياسيل';

Map<String, Object?> _row(String sku, String name, {String? kind, num? amount, num price = 5200, String? family, int order = 0, int affordable = 3}) => {
      'sku': sku, 'name': name, 'price': price, 'available': 999, 'affordable': affordable, 'companyName': _asiacell,
      'categoryOrder': order, 'live': kind != null, 'kind': kind, 'amount': amount,
      if (family != null) ...{'groupKey': family, 'groupName': family, 'groupOrder': family == 'يوز' ? 1 : 2},
    };

List<Map<String, Object?>> _list({int affordable = 3}) => [
      _row('ASC-5000', 'آسياسيل 5000', order: 1),
      _row('MA-MAX-12', 'ماكس كارد 12,000', kind: 'bundle', amount: 12000, price: 12400, family: 'ماكس كارد', order: 2002),
      _row('MA-MAX-6', 'ماكس كارد 6,000', kind: 'bundle', amount: 6000, price: 6250, family: 'ماكس كارد', order: 2001),
      _row('MA-YOOZ', 'يوز أسبوعي', kind: 'bundle', amount: 3000, price: 3200, family: 'يوز', order: 2101),
      _row('MA-TOPUP-10000', 'تعبئة 10,000', kind: 'recharge', amount: 10000, price: 10350, order: 1002),
      _row('MA-TOPUP-5000', 'تعبئة 5,000', kind: 'recharge', amount: 5000, order: 1001, affordable: affordable),
    ];

const _reference = 'c48d8591bf99d70205a1f3dfb2912f';

Map<String, Object?> _sold({String kind = 'recharge', String name = 'تعبئة 5,000'}) => {
      'operationId': 'op-9', 'receiptNo': 41, 'companyName': _asiacell, 'categoryName': name, 'kind': kind,
      'customerPhone': '+9647700000000',
      'product': {
        'id': 'live-9', 'serialNumber': _reference, 'status': 'PRINTED',
        'productDefinition': {'id': 'd9', 'sku': 'MA-TOPUP-5000', 'name': name, 'defaultPrice': 0},
      },
    };

FakeServer _server({int affordable = 3, num balance = 100000, Object? Function()? check, Object? Function()? sale, Object? Function()? lookUp}) =>
    FakeServer(data: {
      Endpoints.productSellable: (_) => _list(affordable: affordable),
      Endpoints.balance: (_) => {'entityId': 'me', 'tier': 'WALLET', 'available': balance},
    }, answer: {
      Endpoints.liveCheck: (_) => check == null ? {'accepted': true} : check(),
      Endpoints.productDraw: (_) => sale == null ? _sold() : sale(),
      Endpoints.productDrawRecover: (_) => lookUp == null ? _sold() : lookUp(),
    });

Future<void> _openCompany(WidgetTester tester, FakeServer server, {String lang = 'ar', double width = 390, double height = 1000}) async {
  await open(tester, server, const PosHomePage(),
      lang: lang, width: width, height: height, session: () => FakeSession(type: 'STORE', topUps: true),
      overrides: [posUnlockedProvider.overrideWith((_) => true)]);
  await tap(tester, find.text(_asiacell));
}

Future<void> _openTopUp(WidgetTester tester, FakeServer server, {String lang = 'ar', double width = 390}) async {
  await _openCompany(tester, server, lang: lang, width: width);
  await tap(tester, byKey('pos-part-topUps'));
  await tap(tester, find.text('تعبئة 5,000'));
}

Future<void> _type(WidgetTester tester, String number) async {
  await tester.enterText(byKey('top-up-number'), number);
  await tester.pumpAndSettle();
}

List<String> _tiles(WidgetTester tester) => tester.widgetList<PosPictureTile>(find.byType(PosPictureTile)).map((t) => t.name).toList();

bool _canPress(WidgetTester tester, String key) => (tester.widget(byKey(key)) as dynamic).onPressed != null;

void main() {
  setUpAll(loadAppFonts);

  group('one company, in parts', () {
    testWidgets('its cards first; then the top-ups by amount; then the families, and a family opens its own bundles', (tester) async {
      final server = _server();
      await _openCompany(tester, server);
      expect(server.read.firstWhere((r) => r.path == Endpoints.productSellable).params['live'], 2,
          reason: 'only an app that can sell to a number is sent these');
      expect(_tiles(tester), ['آسياسيل 5000']);

      await tap(tester, byKey('pos-part-topUps'));
      expect(_tiles(tester), ['تعبئة 5,000', 'تعبئة 10,000']);

      await tap(tester, byKey('pos-part-bundles'));
      expect(_tiles(tester), ['يوز', 'ماكس كارد']);

      await tap(tester, find.text('ماكس كارد'));
      expect(_tiles(tester), ['ماكس كارد 6,000', 'ماكس كارد 12,000']);
      expect(byKey('pos-part-bundles'), findsNothing, reason: 'the family\'s own page');
      expect(find.text(_asiacell), findsNothing);

      await tap(tester, find.byIcon(Icons.arrow_forward));
      expect(_tiles(tester), ['يوز', 'ماكس كارد']);
      await tap(tester, find.byIcon(Icons.arrow_forward));
      expect(_tiles(tester), [_asiacell]);
    });

    testWidgets('a bundle never borrows its family\'s picture: that one shows another amount', (tester) async {
      final server = FakeServer(data: {
        Endpoints.productSellable: (_) => [
              for (final row in _list()) {...row, if (row['groupKey'] == 'ماكس كارد') 'groupImageUrl': 'https://x/max-25000.jpg'},
            ],
      });
      await _openCompany(tester, server);
      await tap(tester, byKey('pos-part-bundles'));
      PosPictureTile tile(String name) => tester.widgetList<PosPictureTile>(find.byType(PosPictureTile)).firstWhere((t) => t.name == name);
      expect(tile('ماكس كارد').imageUrl, 'https://x/max-25000.jpg');
      expect(find.descendant(of: find.byWidget(tile('يوز')), matching: find.byType(PosWordsArt)), findsOneWidget);
      await tap(tester, find.text('ماكس كارد'));
      expect(tile('ماكس كارد 12,000').imageUrl, isNull);
      expect((tile('ماكس كارد 12,000').fallback as PosWordsArt).words, '12,000');
    });

    testWidgets('a company that only sells cards has no bar, and keeps its line under the name', (tester) async {
      final server = FakeServer(data: {Endpoints.productSellable: (_) => [_row('ASC-5000', 'آسياسيل 5000')]});
      await _openCompany(tester, server);
      expect(find.byType(PosPartBar), findsNothing);
      expect(find.text('اختر نوع البطاقة'), findsOneWidget);
    });

    testWidgets('no price, no count and no governorate on any tile', (tester) async {
      await _openCompany(tester, _server());
      await tap(tester, byKey('pos-part-topUps'));
      expect(find.textContaining('5,200'), findsNothing);
      expect(find.textContaining('999'), findsNothing);
    });
  });

  group('the sale', () {
    testWidgets('number, second look, sale: the number travels in the body, and the receipt has no code', (tester) async {
      final server = _server();
      await _openTopUp(tester, server);
      expect(find.textContaining('5,200'), findsOneWidget);
      expect(_canPress(tester, 'top-up-continue'), isFalse, reason: 'no number yet');

      await _type(tester, '0770 000 0000');
      expect(server.posted.single, sent(Endpoints.liveCheck, {'sku': 'MA-TOPUP-5000', 'phone': '+9647700000000'}));
      expect(find.text('الرقم يقبل هذه التعبئة'), findsOneWidget);

      await tap(tester, byKey('top-up-continue'));
      expect(find.text('0770 000 0000'), findsOneWidget, reason: 'read back to the customer');
      expect(find.text('لا يمكن التراجع بعد البيع'), findsOneWidget);
      expect(server.posted, hasLength(1), reason: 'nothing is sold before «بيع»');

      await tap(tester, byKey('top-up-sell'));
      expect(server.posted.last, sent(Endpoints.productDraw, {'phone': '+9647700000000'}));
      expect(server.queries.last.keys, {'sku', 'clientRef'}, reason: 'the address is logged: never the number');
      expect('${server.queries.last}', isNot(contains('7700000000')));
      expect(byKey('top-up-done'), findsOneWidget);
      expect(find.text('تمت التعبئة'), findsOneWidget);
      expect(find.text('0770 000 0000'), findsOneWidget);
      expect(find.text('41'), findsOneWidget);
      expect(find.text('c48d…912f'), findsOneWidget);
      expect(find.textContaining('الرقم السري'), findsNothing);

      server.read.clear();
      await tap(tester, find.text('بيع جديد'));
      expect(_tiles(tester), ['تعبئة 5,000', 'تعبئة 10,000'], reason: 'back on the same list, for the next customer');
      expect(server.read.map((r) => r.path), contains(Endpoints.balance), reason: 'the balance moved');
    });

    testWidgets('a number Asiacell refuses, or cannot be checked, goes no further', (tester) async {
      var answer = 0;
      final server = _server(check: () {
        answer++;
        if (answer == 1) return {'accepted': false};
        if (answer == 2) throw ApiException('CHECK_FAILED — the number could not be checked now', 503);
        return {'accepted': true};
      });
      await _openTopUp(tester, server);
      await _type(tester, '07700000099');
      expect(find.text('آسياسيل لا تقبل هذه التعبئة لهذا الرقم'), findsOneWidget);
      expect(_canPress(tester, 'top-up-continue'), isFalse);

      await _type(tester, '07700000000');
      expect(find.text('تعذّر التحقق من الرقم الآن.'), findsOneWidget);
      expect(_canPress(tester, 'top-up-continue'), isFalse);

      await tap(tester, byKey('top-up-check-again'));
      expect(_canPress(tester, 'top-up-continue'), isTrue);
      expect(server.posted.map((r) => r.path).toSet(), {Endpoints.liveCheck});
    });

    testWidgets('a changed number is checked again before it can be sold', (tester) async {
      final server = _server();
      await _openTopUp(tester, server);
      await _type(tester, '07700000000');
      await _type(tester, '0770000000');
      expect(_canPress(tester, 'top-up-continue'), isFalse);
      await _type(tester, '07701234567');
      expect(server.posted.map((r) => r.body['phone']), ['+9647700000000', '+9647701234567']);
      await _type(tester, '0770 123 4567');
      expect(server.posted, hasLength(2), reason: 'the same number with spaces');
      expect(_canPress(tester, 'top-up-continue'), isTrue);
    });

    testWidgets('a number of another company is named as such and never asked about', (tester) async {
      final server = _server();
      await _openTopUp(tester, server);
      await _type(tester, '07800000000');
      expect(find.text('رقم آسياسيل يبدأ بـ 077'), findsOneWidget);
      expect(server.posted, isEmpty);
    });

    testWidgets('a refused sale costs nothing; trying again is the same sale', (tester) async {
      var tries = 0;
      final server = _server(sale: () {
        if (++tries == 1) throw ApiException('SUPPLIER_FAILED — nothing was charged', 409);
        return _sold();
      });
      await _openTopUp(tester, server);
      await _type(tester, '07700000000');
      await tap(tester, byKey('top-up-continue'));
      await tap(tester, byKey('top-up-sell'));
      expect(byKey('top-up-failed'), findsOneWidget);
      expect(find.textContaining('لم يُخصم أي مبلغ'), findsOneWidget);

      await tap(tester, byKey('top-up-sell'));
      expect(byKey('top-up-done'), findsOneWidget);
      final keys = [for (final q in server.queries) if (q['clientRef'] != null) q['clientRef']];
      expect(keys, hasLength(2));
      expect(keys.toSet(), hasLength(1));
    });

    testWidgets('another number is another sale', (tester) async {
      final server = _server(sale: () => throw ApiException('NUMBER_REJECTED — x', 409));
      await _openTopUp(tester, server);
      for (final number in ['07700000099', '07700000000']) {
        await _type(tester, number);
        await tap(tester, byKey('top-up-continue'));
        await tap(tester, byKey('top-up-sell'));
        expect(find.textContaining('آسياسيل لا تقبل هذه التعبئة لهذا الرقم'), findsOneWidget);
        await tap(tester, find.text('تعديل الرقم'));
      }
      expect({for (final q in server.queries) ?q['clientRef']}, hasLength(2));
    });

    testWidgets('a balance that does not cover it: asked once more, then said, and nothing is sold', (tester) async {
      final server = _server(affordable: 0, balance: 1000);
      await _openTopUp(tester, server);
      await _type(tester, '07700000000');
      await tap(tester, byKey('top-up-continue'));
      expect(byKey('pos-no-balance-dialog'), findsOneWidget);
      expect(find.textContaining('البطاقة'), findsNothing, reason: 'it is not a card');
      expect(server.posted.map((r) => r.path), [Endpoints.liveCheck]);
    });

    testWidgets('a bundle says bundle', (tester) async {
      final server = _server(sale: () => _sold(kind: 'bundle', name: 'ماكس كارد 6,000'));
      await _openCompany(tester, server);
      await tap(tester, byKey('pos-part-bundles'));
      await tap(tester, find.text('ماكس كارد'));
      await tap(tester, find.text('ماكس كارد 6,000'));
      await _type(tester, '07700000000');
      expect(find.text('الرقم يقبل هذه الباقة'), findsOneWidget);
      await tap(tester, byKey('top-up-continue'));
      await tap(tester, byKey('top-up-sell'));
      expect(find.text('تم تفعيل الباقة'), findsOneWidget);
    });
  });

  group('nobody has answered for the sale', () {
    Future<void> sell(WidgetTester tester, FakeServer server) async {
      await _openTopUp(tester, server);
      await _type(tester, '07700000000');
      await tap(tester, byKey('top-up-continue'));
      await tester.tap(byKey('top-up-sell'));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('it waits and asks by itself about the same sale, and never sells it again', (tester) async {
      var asked = 0;
      final server = _server(
        sale: () => throw ApiException('timeout', null),
        lookUp: () => ++asked < 3 ? throw ApiException('SALE_PROCESSING — not confirmed yet', 202) : _sold(),
      );
      await sell(tester, server);
      expect(byKey('top-up-waiting'), findsOneWidget);
      expect(find.text('بانتظار التأكيد'), findsOneWidget);
      expect(byKey('top-up-sell'), findsNothing);
      expect(find.text('تعديل الرقم'), findsNothing, reason: 'the number may already have it');

      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 5));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(byKey('top-up-done'), findsOneWidget);
      expect(server.posted.where((r) => r.path == Endpoints.productDraw), hasLength(1));
      final keys = [for (final q in server.queries) if (q['clientRef'] != null) q['clientRef']];
      expect(keys, hasLength(4));
      expect(keys.toSet(), hasLength(1));
    });

    testWidgets('given back: the shop may sell again', (tester) async {
      final server = _server(
        sale: () => throw ApiException('SALE_PROCESSING — not confirmed yet', 202),
        lookUp: () => throw ApiException('SALE_FAILED — refunded', 409),
      );
      await sell(tester, server);
      await tap(tester, byKey('top-up-look-up'));
      expect(find.textContaining('رجع المبلغ إلى رصيدك'), findsOneWidget);
      expect(_canPress(tester, 'top-up-sell'), isTrue);
    });

    testWidgets('never arrived: believed the second time it is said', (tester) async {
      final server = _server(
        sale: () => throw ApiException('timeout', null),
        lookUp: () => throw ApiException('No sale found to recover', 404),
      );
      await sell(tester, server);
      await tester.tap(byKey('top-up-look-up'));
      await tester.pump();
      await tester.pump();
      expect(byKey('top-up-waiting'), findsOneWidget, reason: 'the request may still be on its way');
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('لم تصل العملية إلى الخادم.'), findsOneWidget);
    });

    testWidgets('closing it is allowed: the list behind reads the balance again', (tester) async {
      final server = _server(sale: () => throw ApiException('timeout', null));
      await sell(tester, server);
      server.read.clear();
      await tap(tester, find.text('إغلاق'));
      expect(server.read.map((r) => r.path), contains(Endpoints.balance));
    });
  });

  group('in «التقارير»', () {
    Map<String, Object?> row({String live = 'DONE', bool printed = true}) => {
          'id': 'op-9', 'receiptNo': 41, 'storeId': 'me', 'sku': 'MA-TOPUP-5000', 'productName': 'تعبئة 5,000', 'kind': 'recharge',
          'createdAt': '2026-12-27T10:00:00Z', 'soldPrice': 5200, 'printed': printed, 'sentTo': '+9647•••••0000',
          'liveStatus': live, 'idempotencyKey': 'topup-1',
          if (live == 'DONE') ...{'serialNumber': _reference, 'productId': 'live-9', 'deliveredVia': 'SENT'},
        };
    FakeServer reports(Map<String, Object?> r) => FakeServer(data: {
          Endpoints.productPrintOperations: (_) => [r],
          Endpoints.productPrintOperationsSummary: (_) => {'cards': 1, 'total': 5200.0, 'notPrinted': 0},
        }, answer: {Endpoints.productDrawRecover: (_) => _sold()});
    Future<void> show(WidgetTester tester, FakeServer server) =>
        open(tester, server, const PosSalesPanel(), lang: 'ar', session: () => FakeSession(type: 'STORE'));

    testWidgets('it shows the masked number, is not «not printed», and opens its receipt without a code', (tester) async {
      final server = reports(row());
      await show(tester, server);
      expect(find.text('+9647•••••0000'), findsOneWidget);
      expect(find.textContaining('SN'), findsNothing);
      expect(find.text('لم تتم الطباعة'), findsNothing);
      await tap(tester, find.text('إعادة طباعة / مشاركة'));
      expect(server.queries.single, {'productId': 'live-9'});
      expect(find.text('0770 000 0000'), findsOneWidget);
      expect(find.text('2026-12-27 13:00'), findsWidgets, reason: 'the sale\'s own time, in Baghdad');
      expect(find.text('نسخ الرمز'), findsNothing);
    });

    testWidgets('one still waiting is asked about by its own key', (tester) async {
      final server = reports(row(live: 'UNKNOWN', printed: false));
      await show(tester, server);
      expect(find.text('بانتظار التأكيد'), findsOneWidget);
      await tap(tester, find.text('تحقق الآن'));
      expect(server.queries.single, {'clientRef': 'topup-1'});
      expect(find.text('0770 000 0000'), findsOneWidget);
    });
  });

  testWidgets('every word fits a small terminal, in both languages', (tester) async {
    for (final lang in ['ar', 'en']) {
      final server = _server();
      await _openTopUp(tester, server, lang: lang, width: 320);
      void whole() {
        for (final p in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
          expect(p.didExceedMaxLines, isFalse, reason: '«${p.text.toPlainText()}» is cut ($lang)');
        }
        expect(tester.takeException(), isNull);
      }

      whole();
      await _type(tester, '07700000000');
      whole();
      await tap(tester, byKey('top-up-continue'));
      whole();
      await tap(tester, byKey('top-up-sell'));
      whole();
    }
  });
}
