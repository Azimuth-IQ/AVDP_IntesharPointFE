import 'dart:async';

import 'package:dio/dio.dart' show Response;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/printing/print_job.dart';
import 'package:inteshar/core/printing/printer_service.dart';
import 'package:inteshar/features/pos/application/pos_pin_controller.dart';
import 'package:inteshar/features/pos/domain/top_up.dart';
import 'package:inteshar/features/pos/presentation/pos_by_number.dart';
import 'package:inteshar/features/pos/presentation/pos_home_page.dart';
import 'package:inteshar/features/pos/presentation/pos_sales_panel.dart';
import 'package:inteshar/features/pos/presentation/pos_tiles.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../suppliers/rabiaa_kit.dart';

/// PROD-057: selling an Asiacell top-up or bundle at the counter, as the client drew it on 28 Dec 2026: a row for each
/// thing the company sells, the number and the list on one page, the second look, the sale, and what happens when nobody
/// answers.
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

class _Printer extends PrinterService {
  int sent = 0;

  @override
  PrinterState build() => const PrinterState(status: PrinterStatus.connected, deviceName: 'Built-in printer');
  @override
  Future<void> send(PrintJob job) async => sent++;
}

Future<void> _openCompany(WidgetTester tester, FakeServer server,
    {String lang = 'ar', double width = 390, double height = 1000, _Printer? printer}) async {
  await open(tester, server, const PosHomePage(),
      lang: lang, width: width, height: height, session: () => FakeSession(type: 'STORE', topUps: true),
      overrides: [
        posUnlockedProvider.overrideWith((_) => true),
        if (printer != null) printerServiceProvider.overrideWith(() => printer),
      ]);
  await tap(tester, find.text(_asiacell));
}

/// Opens [part] of the company.
Future<void> _openPart(WidgetTester tester, FakeServer server, PosPart part, {String lang = 'ar', double width = 390, double height = 1000}) async {
  await _openCompany(tester, server, lang: lang, width: width, height: height);
  await tap(tester, byKey('pos-part-${part.name}'));
}

Future<void> _type(WidgetTester tester, String number) async {
  await tester.enterText(byKey('top-up-number'), number);
  await tester.pumpAndSettle();
}

/// The number, the item and «متابعة», from the top-ups' page.
Future<void> _toSecondLook(WidgetTester tester, {String number = '07700000000', String sku = 'MA-TOPUP-5000'}) async {
  await _type(tester, number);
  await tap(tester, byKey('top-up-item-$sku'));
  await tap(tester, byKey('top-up-continue'));
}

List<String> _tiles(WidgetTester tester) => tester.widgetList<PosPictureTile>(find.byType(PosPictureTile)).map((t) => t.name).toList();

/// Everything the page offers, as it is read from the top.
List<String> _offered(WidgetTester tester) => texts(tester, find.byType(CustomScrollView));

bool _canPress(WidgetTester tester, String key) => (tester.widget(byKey(key)) as dynamic).onPressed != null;

Iterable<Object?> _saleKeys(FakeServer server) =>
    [for (final (i, r) in server.posted.indexed) if (r.path == Endpoints.productDraw) server.queries[i]['clientRef']];

void main() {
  setUpAll(loadAppFonts);

  group('one company, a row for each thing it sells', () {
    testWidgets('its cards, its top-ups, its bundles; each opens its page and the arrow comes back', (tester) async {
      final server = _server();
      await _openCompany(tester, server);
      expect(server.read.firstWhere((r) => r.path == Endpoints.productSellable).params['live'], 2,
          reason: 'only an app that can sell to a number is sent these');
      expect(texts(tester, find.byType(PosPartList)).where((t) => t.length > 2), ['اختر النوع', 'بطاقات رصيد', 'تعبئة مباشرة', 'باقات وعروض']);
      expect(find.byType(NavigationBar), findsOneWidget);

      await tap(tester, byKey('pos-part-cards'));
      expect(_tiles(tester), ['آسياسيل 5000'], reason: 'the cards are as they always were');
      await tap(tester, find.byIcon(Icons.arrow_forward));

      await tap(tester, byKey('pos-part-topUps'));
      expect(byKey('top-up-number'), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing, reason: 'the page has its own button at the foot');
      await tap(tester, find.byIcon(Icons.arrow_forward));
      expect(find.byType(PosPartList), findsOneWidget);
      await tap(tester, find.byIcon(Icons.arrow_forward));
      expect(_tiles(tester), [_asiacell]);
    });

    testWidgets('the phone\'s own back button goes one step up too', (tester) async {
      await _openPart(tester, _server(), PosPart.bundles);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(PosPartList), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_tiles(tester), [_asiacell]);
    });

    testWidgets('PROD-192: put away in the middle of a number, it comes back to it', (tester) async {
      await _openPart(tester, _server(), PosPart.topUps);
      await _type(tester, '0770');
      for (final s in const [
        AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused,
        AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pumpAndSettle();
      expect(find.descendant(of: byKey('top-up-number'), matching: find.text('0770')), findsOneWidget);
    });

    testWidgets('the top-ups are one list by amount, in words: a name and its price', (tester) async {
      await _openPart(tester, _server(), PosPart.topUps);
      expect(_offered(tester), ['اختر المبلغ', 'تعبئة 5,000', '5,200 د.ع', 'تعبئة 10,000', '10,350 د.ع']);
      expect(find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Image)), findsNothing);
      expect(find.textContaining('999'), findsNothing, reason: 'never a count');
    });

    testWidgets('all the bundles are on one page, each family\'s under its name, in HQ\'s order', (tester) async {
      await _openPart(tester, _server(), PosPart.bundles);
      expect(_offered(tester), [
        'يوز', 'يوز أسبوعي', '3,200 د.ع',
        'ماكس كارد', 'ماكس كارد 6,000', '6,250 د.ع', 'ماكس كارد 12,000', '12,400 د.ع',
      ]);
    });

    testWidgets('a company that only sells cards opens on them, with its line under the name', (tester) async {
      final server = FakeServer(data: {Endpoints.productSellable: (_) => [_row('ASC-5000', 'آسياسيل 5000')]});
      await _openCompany(tester, server);
      expect(find.byType(PosPartList), findsNothing);
      expect(_tiles(tester), ['آسياسيل 5000']);
      expect(find.text('اختر نوع البطاقة'), findsOneWidget);
    });
  });

  group('the sale', () {
    // PROD-176: its receipt asks nothing either; one that did not come out is reported from the printer page.
    testWidgets('its receipt printed: back on the page with a short note, nothing to tap', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final printer = _Printer();
      await _openCompany(tester, _server(), printer: printer);
      await tap(tester, byKey('pos-part-topUps'));
      await _toSecondLook(tester);
      await tap(tester, byKey('top-up-sell'));
      await tester.runAsync(() async {
        await tester.tap(byKey('top-up-print'));
        for (var i = 0; i < 40 && printer.sent == 0; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50)); // the receipt is drawn for real
          await tester.pump(const Duration(milliseconds: 50));
        }
      });
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(printer.sent, 1);
      expect(byKey('top-up-done'), findsNothing);
      expect(find.text('تمت الطباعة'), findsOneWidget);
      expect(find.textContaining('ما طلع'), findsNothing);
      expect(find.byType(SnackBarAction), findsNothing);
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });

    testWidgets('number, item, second look, sale: the number travels in the body, and the receipt has no code', (tester) async {
      final server = _server();
      await _openPart(tester, server, PosPart.topUps);
      expect(find.text('اكتب رقم الزبون'), findsOneWidget, reason: 'the button says what is missing');
      expect(_canPress(tester, 'top-up-continue'), isFalse);
      await _type(tester, '770 000 0000'); // without the zero
      expect(find.text('0770 000 0000'), findsOneWidget, reason: 'as it is read back');
      expect(_canPress(tester, 'top-up-continue'), isFalse, reason: 'nothing is picked');
      await tap(tester, byKey('top-up-item-MA-TOPUP-5000'));
      expect(server.posted, isEmpty, reason: 'Asiacell is asked once for each sale, not at each touch');

      await tap(tester, byKey('top-up-continue'));
      expect(server.posted.single, sent(Endpoints.liveCheck, {'sku': 'MA-TOPUP-5000', 'phone': '+9647700000000'}));
      expect(find.text('لا يمكن التراجع بعد البيع'), findsOneWidget);

      await tap(tester, byKey('top-up-sell'));
      expect(server.posted.last, sent(Endpoints.productDraw, {'phone': '+9647700000000'}));
      expect(server.queries.last.keys, {'sku', 'clientRef'}, reason: 'the address is logged: never the number');
      expect('${server.queries.last}', isNot(contains('7700000000')));
      expect(byKey('top-up-done'), findsOneWidget);
      expect(find.text('تمت التعبئة'), findsOneWidget);
      expect(find.text('41'), findsOneWidget);
      expect(find.text('c48d…912f'), findsOneWidget);
      expect(find.textContaining('الرقم السري'), findsNothing);

      server.read.clear();
      await tap(tester, find.text('بيع جديد'));
      expect(find.text('0770 000 0000'), findsNothing, reason: 'the page is empty for the next customer');
      expect(find.byIcon(Icons.radio_button_checked), findsNothing);
      expect(server.read.map((r) => r.path), contains(Endpoints.balance), reason: 'the balance moved');
    });

    testWidgets('what Asiacell refuses, or cannot be checked, is said under the number and goes no further', (tester) async {
      var answer = 0;
      final server = _server(check: () {
        answer++;
        if (answer == 1) return {'accepted': false};
        if (answer == 2) throw ApiException('CHECK_FAILED — the number could not be checked now', 503);
        return {'accepted': true};
      });
      await _openPart(tester, server, PosPart.topUps);
      await _toSecondLook(tester, number: '07700000099');
      const refused = 'آسياسيل لا تقبل هذه التعبئة لهذا الرقم';
      expect(find.text(refused), findsOneWidget);
      expect(byKey('top-up-sell'), findsNothing);
      await tap(tester, byKey('top-up-item-MA-TOPUP-10000'));
      expect(find.text(refused), findsNothing, reason: 'it was said of the other amount');

      await tap(tester, byKey('top-up-continue'));
      expect(find.text('تعذّر التحقق من الرقم الآن.'), findsOneWidget);
      expect(byKey('top-up-sell'), findsNothing);

      await tap(tester, byKey('top-up-continue'));
      expect(byKey('top-up-sell'), findsOneWidget);
      expect(server.posted.map((r) => r.path).toSet(), {Endpoints.liveCheck});
    });

    testWidgets('an answer that comes after the shop picked something else opens nothing', (tester) async {
      final answer = Completer<Object?>();
      final server = _SlowCheck(answer.future);
      await _openPart(tester, server, PosPart.topUps);
      await _type(tester, '07700000000');
      await tap(tester, byKey('top-up-item-MA-TOPUP-5000'));
      await tester.tap(byKey('top-up-continue'));
      await tester.pump();
      expect(find.text('جارٍ التحقق من الرقم…'), findsOneWidget);
      await tester.tap(byKey('top-up-item-MA-TOPUP-10000'));
      answer.complete({'accepted': true});
      await tester.pumpAndSettle();
      expect(byKey('top-up-sell'), findsNothing);
      expect(_canPress(tester, 'top-up-continue'), isTrue);
    });

    testWidgets('a number of another company, or one cut short, is named as such and never asked about', (tester) async {
      final server = _server();
      await _openPart(tester, server, PosPart.topUps);
      await tap(tester, byKey('top-up-item-MA-TOPUP-5000'));
      await _type(tester, '07800000000');
      expect(find.text('رقم آسياسيل يبدأ بـ 077'), findsOneWidget);
      expect(_canPress(tester, 'top-up-continue'), isFalse);
      await _type(tester, '0770000');
      tester.testTextInput.hide();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(find.text('الرقم غير مكتمل'), findsOneWidget);
      expect(server.posted, isEmpty);
    });

    testWidgets('a refused sale costs nothing; trying again is the same sale, here or after closing it', (tester) async {
      var tries = 0;
      final server = _server(sale: () {
        if (++tries < 3) throw ApiException('SUPPLIER_FAILED — nothing was charged', 409);
        return _sold();
      });
      await _openPart(tester, server, PosPart.topUps);
      await _toSecondLook(tester);
      await tap(tester, byKey('top-up-sell'));
      expect(byKey('top-up-failed'), findsOneWidget);
      expect(find.textContaining('لم يُخصم أي مبلغ'), findsOneWidget);
      await tap(tester, byKey('top-up-sell'));

      await tap(tester, find.text('تعديل الرقم'));
      expect(find.text('0770 000 0000'), findsWidgets, reason: 'the number and the item stay');
      await tap(tester, byKey('top-up-continue'));
      await tap(tester, byKey('top-up-sell'));
      expect(byKey('top-up-done'), findsOneWidget);
      expect(_saleKeys(server), hasLength(3));
      expect(_saleKeys(server).toSet(), hasLength(1));

      await tap(tester, find.text('بيع جديد'));
      await _toSecondLook(tester);
      await tap(tester, byKey('top-up-sell'));
      expect(_saleKeys(server).toSet(), hasLength(2), reason: 'the same customer again, once the first is sold, is a new sale');
    });

    testWidgets('another number, or another amount, is another sale', (tester) async {
      final server = _server(sale: () => throw ApiException('NUMBER_REJECTED — x', 409));
      await _openPart(tester, server, PosPart.topUps);
      for (final (number, sku) in [('07700000099', 'MA-TOPUP-5000'), ('07700000000', 'MA-TOPUP-5000'), ('07700000000', 'MA-TOPUP-10000')]) {
        await _toSecondLook(tester, number: number, sku: sku);
        await tap(tester, byKey('top-up-sell'));
        expect(find.textContaining('آسياسيل لا تقبل هذه التعبئة لهذا الرقم'), findsOneWidget);
        await tap(tester, find.text('تعديل الرقم'));
      }
      expect(_saleKeys(server).toSet(), hasLength(3));
    });

    testWidgets('a balance that does not cover it: asked once more, then said, and nothing is asked of Asiacell', (tester) async {
      final server = _server(affordable: 0, balance: 1000);
      await _openPart(tester, server, PosPart.topUps);
      await _toSecondLook(tester);
      expect(byKey('pos-no-balance-dialog'), findsOneWidget);
      expect(find.textContaining('البطاقة'), findsNothing, reason: 'it is not a card');
      expect(server.posted, isEmpty);
    });

    testWidgets('a balance that has grown since the list was read lets it through', (tester) async {
      final server = _server(affordable: 0);
      await _openPart(tester, server, PosPart.topUps);
      await _toSecondLook(tester);
      expect(byKey('top-up-sell'), findsOneWidget);
    });

    testWidgets('a bundle says bundle', (tester) async {
      final server = _server(sale: () => _sold(kind: 'bundle', name: 'ماكس كارد 6,000'), check: () => {'accepted': false});
      await _openPart(tester, server, PosPart.bundles);
      await _toSecondLook(tester, sku: 'MA-MAX-6');
      expect(find.text('آسياسيل لا تقبل هذه الباقة لهذا الرقم'), findsOneWidget);
      server.answer[Endpoints.liveCheck] = (_) => {'accepted': true};
      await tap(tester, byKey('top-up-continue'));
      await tap(tester, byKey('top-up-sell'));
      expect(find.text('تم تفعيل الباقة'), findsOneWidget);
    });
  });

  group('nobody has answered for the sale', () {
    Future<void> sell(WidgetTester tester, FakeServer server) async {
      await _openPart(tester, server, PosPart.topUps);
      await _toSecondLook(tester);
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

    testWidgets('closing it is allowed: the balance is read again, and the same number and amount is still that sale', (tester) async {
      final server = _server(sale: () => throw ApiException('timeout', null));
      await sell(tester, server);
      server.read.clear();
      await tap(tester, find.text('إغلاق'));
      expect(server.read.map((r) => r.path), contains(Endpoints.balance));
      expect(find.byIcon(Icons.radio_button_checked), findsNothing, reason: 'ready for the next customer');

      await _toSecondLook(tester);
      await tester.tap(byKey('top-up-sell'));
      await tester.pump();
      expect(_saleKeys(server), hasLength(2));
      expect(_saleKeys(server).toSet(), hasLength(1), reason: 'so the server cannot take it for a second one');
      await tap(tester, find.text('إغلاق'));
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
      void whole(String where) {
        for (final p in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
          expect(p.didExceedMaxLines, isFalse, reason: '«${p.text.toPlainText()}» is cut ($lang, $where)');
        }
        expect(tester.takeException(), isNull, reason: '$lang, $where');
      }

      await _openCompany(tester, server, lang: lang, width: 320, height: 533);
      whole('the three rows');
      await tap(tester, byKey('pos-part-bundles'));
      whole('the bundles');
      await tap(tester, find.byIcon(lang == 'ar' ? Icons.arrow_forward : Icons.arrow_back));
      await tap(tester, byKey('pos-part-topUps'));
      whole('the top-ups');
      await _toSecondLook(tester);
      whole('the second look');
      await tap(tester, byKey('top-up-sell'));
      whole('the receipt');
    }
  });

  testWidgets('with the keyboard open on a small terminal the number and the list stay, and what was typed too', (tester) async {
    await _openPart(tester, _server(), PosPart.topUps, width: 320, height: 533);
    await tester.tap(byKey('top-up-number'));
    await tester.pump();
    tester.view.viewInsets = const FakeViewPadding(bottom: 250);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    // The owner, 28 Dec: it closed by itself before anything was typed. Typed without touching the field again, as
    // enterText would.
    expect(tester.testTextInput.isVisible, isTrue, reason: 'the keyboard is still there once the page made room for it');
    tester.testTextInput.updateEditingValue(const TextEditingValue(text: '0770', selection: TextSelection.collapsed(offset: 4)));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    expect(tester.takeException(), isNull);
    expect(byKey('top-up-continue'), findsNothing);
    expect(byKey('top-up-item-MA-TOPUP-5000').hitTestable(), findsOneWidget);

    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(byKey('top-up-continue'), findsOneWidget);
    expect(find.text('0770'), findsOneWidget);
  });
}

/// Answers a check only once [asked] is done.
class _SlowCheck extends FakeServer {
  _SlowCheck(this.asked) : super(data: _server().data, answer: _server().answer);
  final Future<Object?> asked;

  @override
  Future<Response<dynamic>> post(String path, {dynamic data, Map<String, dynamic>? params}) async {
    if (path == Endpoints.liveCheck) await asked;
    return super.post(path, data: data, params: params);
  }
}
