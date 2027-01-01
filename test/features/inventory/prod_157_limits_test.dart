import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/companies/domain/company.dart';
import 'package:inteshar/features/companies/presentation/companies_page.dart';
import 'package:inteshar/features/inventory/domain/product_definition.dart';
import 'package:inteshar/features/inventory/presentation/definitions_page.dart';
import 'package:inteshar/features/pos/application/pos_pin_controller.dart';
import 'package:inteshar/features/pos/presentation/pos_home_page.dart';

import '../suppliers/rabiaa_kit.dart';

/// The client, 31 Dec: «تقيد الفئات على مستوى الفئة والشركة - وجعل الديفاولت مفتوح». HQ limits what a shop sells, a day
/// (PROD-157) and in one sale (PROD-166), for a whole company or for one card. An empty field is no limit.
class _Server extends FakeServer {
  _Server({super.data, super.answer});
  final saved = <Map<String, dynamic>>[];

  @override
  Future<Response<dynamic>> put(String path, {dynamic data, Map<String, dynamic>? params}) async {
    final body = (data as Map).cast<String, dynamic>();
    saved.add(body);
    return Response(requestOptions: RequestOptions(path: path), statusCode: 200, data: {'status': 200, 'message': 'ok', 'data': body});
  }
}

void main() {
  setUpAll(loadAppFonts);

  group('the numbers travel', () {
    test('with the company', () {
      final c = Company.fromJson({'id': 'co', 'name': 'PUBG', 'withdrawalCap': 20, 'maxPerSale': 30});
      expect(c.maxPerSale, 30);
      expect(c.toJson(), containsPair('maxPerSale', 30));
      expect(c.copyWith(name: 'x').maxPerSale, 30);
      expect(Company.fromJson({'id': 'co', 'name': 'Zain'}).maxPerSale, 0);
    });

    test('with the card, and a page that never knew them sends nothing', () {
      const card = {'id': 'd', 'name': 'Pubg_60', 'sku': 'PUBG60', 'defaultPrice': 1500};
      final d = ProductDefinition.fromJson({...card, 'withdrawalCap': 20, 'maxPerSale': 5});
      expect((d.dailyLimit, d.maxPerSale), (20, 5));
      expect(d.copyWith(name: 'x').toJson(), allOf(containsPair('withdrawalCap', 20), containsPair('maxPerSale', 5)));
      final plain = ProductDefinition.fromJson(card).toJson();
      expect(plain.containsKey('withdrawalCap') || plain.containsKey('maxPerSale'), isFalse,
          reason: 'saving the template or the price of a card must not clear its limits');
    });
  });

  group('HQ sets them', () {
    Future<_Server> company(WidgetTester tester, {int? perSale, int? day, String lang = 'en', double width = 900}) async {
      final server = _Server(data: {
        Endpoints.companyReadAll: (_) => [
              {'id': 'co', 'name': 'PUBG', 'active': true, 'maxPerSale': ?perSale, 'withdrawalCap': ?day},
            ],
        Endpoints.companyRestrictions: (_) => const [],
      });
      await open(tester, server, const CompaniesPage(), lang: lang, width: width, height: 1800);
      return server;
    }

    testWidgets('on the company: empty is open, a number holds, above 100 is refused', (tester) async {
      final server = await company(tester);
      expect(find.text('No selling limit'), findsOneWidget);
      await tap(tester, byKey('company-settings-co')); // PROD-199: the line itself opens the company's cards
      final field = byKey('company-per-sale');
      expect(tester.widget<TextField>(field).controller!.text, '');
      expect(find.text('No limit: up to 100 cards in one sale.'), findsOneWidget);

      await tester.enterText(field, '500');
      await tap(tester, find.text('Save'));
      expect(server.saved, isEmpty);
      expect(find.text('At most 100 cards in one sale'), findsOneWidget);

      await tester.enterText(field, '50');
      await tester.pump();
      expect(find.textContaining('at most 50 cards of this company in one sale'), findsOneWidget);
      await tap(tester, find.text('Save'));
      expect(server.saved.single, allOf(containsPair('maxPerSale', 50), containsPair('withdrawalCap', 0)));
    });

    testWidgets('the list of companies names both, and an emptied field is open again', (tester) async {
      final server = await company(tester, perSale: 50, day: 20, lang: 'ar', width: 360);
      expect(find.text('20 لكل نقطة / 24 س · 50 بالعملية'), findsOneWidget);
      await tap(tester, byKey('company-settings-co'));
      await tester.enterText(byKey('company-per-sale'), '');
      await tester.pump();
      expect(find.text('بلا حد: حتى 100 كرت بالعملية الواحدة.'), findsOneWidget);
      await tap(tester, find.text('حفظ'));
      expect(server.saved.single, allOf(containsPair('maxPerSale', 0), containsPair('withdrawalCap', 20)));
      expect(tester.takeException(), isNull);
    });

    Future<_Server> card(WidgetTester tester,
        {Map<String, dynamic> own = const {}, Map<String, dynamic> companys = const {}, String lang = 'en'}) async {
      final server = _Server(data: {
        Endpoints.definitionReadAll: (_) => [
              {'id': 'd', 'name': 'Pubg_60', 'sku': 'PUBG60', 'defaultPrice': 1500, 'companyId': 'co', ...own},
            ],
        Endpoints.companyReadAll: (_) => [{'id': 'co', 'name': 'PUBG', ...companys}],
      });
      await open(tester, server, const DefinitionsPage(), lang: lang, width: lang == 'ar' ? 360 : 600, height: 1800);
      return server;
    }

    testWidgets('on the card: what its company says stands under the empty fields', (tester) async {
      var server = await card(tester, companys: {'withdrawalCap': 20, 'withdrawalWindowHours': 12, 'maxPerSale': 30});
      expect(find.textContaining('Limit per shop'), findsNothing);
      await tap(tester, find.text('Pubg_60'));
      expect(find.textContaining('The company\'s limit stays: 20 cards every 12 hours for all its cards.'), findsOneWidget);
      expect(find.text('Empty = as its company: 30 cards'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('defs-day-limit')), '10');
      await tester.enterText(find.byKey(const Key('defs-sale-limit')), '5');
      await tap(tester, find.text('Save'));
      expect(server.saved.single, allOf(containsPair('withdrawalCap', 10), containsPair('maxPerSale', 5)));

      server = await card(tester);
      await tap(tester, find.text('Pubg_60'));
      expect(find.text('Empty = no limit (up to 100 cards)'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('defs-sale-limit')), '101');
      await tap(tester, find.text('Save'));
      expect(server.saved, isEmpty);
      expect(find.text('At most 100 cards'), findsOneWidget);
    });

    testWidgets('the catalogue names them, and emptied fields clear them', (tester) async {
      final server = await card(tester, own: {'withdrawalCap': 10, 'maxPerSale': 5}, lang: 'ar');
      expect(find.text('حد كل نقطة: 10 باليوم · 5 بالعملية'), findsOneWidget);
      await tap(tester, find.text('Pubg_60'));
      await tester.enterText(find.byKey(const Key('defs-day-limit')), '');
      await tester.enterText(find.byKey(const Key('defs-sale-limit')), '');
      await tap(tester, find.text('حفظ'));
      expect(server.saved.single, allOf(containsPair('withdrawalCap', 0), containsPair('maxPerSale', 0)));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a card of Al-Rabiaa\'s is sold one at a time: only its limit of the day', (tester) async {
      final server = await card(tester, own: {'fulfilment': 'LIVE', 'supplierId': 'NOJOOM', 'maxPerSale': 7});
      await tap(tester, find.text('Pubg_60'));
      expect(find.byKey(const Key('defs-sale-limit')), findsNothing);
      await tester.enterText(find.byKey(const Key('defs-day-limit')), '3');
      await tap(tester, find.text('Save'));
      expect(server.saved.single, containsPair('withdrawalCap', 3));
      expect(server.saved.single.containsKey('maxPerSale'), isFalse, reason: 'what is stored stays');
    });
  });

  group('the shop', () {
    Future<void> sheet(WidgetTester tester, Map<String, dynamic> quote, {String lang = 'en', Object? refusal}) async {
      final server = _Server(data: {
        Endpoints.productSellable: (_) => [
              {
                'sku': 'PUBG60', 'name': 'Pubg_60', 'governorate': 'BAGHDAD', 'price': 1500.0, 'available': 90,
                'affordable': 50, 'companyName': 'PUBG',
              },
            ],
        Endpoints.productBulkQuote: (_) => {'unitPrice': 1500.0, ...quote},
        Endpoints.balance: (_) => {'entityId': 'me', 'tier': 'WALLET', 'available': 320000},
      }, answer: {
        Endpoints.productDraw: (_) => throw refusal!,
      });
      await open(tester, server, const PosHomePage(), lang: lang, width: 360, height: 1400,
          session: () => FakeSession(type: 'STORE'), overrides: [posUnlockedProvider.overrideWith((_) => true)]);
      await tap(tester, find.text('PUBG'));
      await tap(tester, find.text('Pubg_60'));
    }

    Future<void> type(WidgetTester tester, String n, String set) async {
      await tap(tester, find.byIcon(Icons.edit_outlined));
      await tester.enterText(find.byType(TextField), n);
      await tap(tester, find.text(set));
    }

    testWidgets('at HQ\'s limit for one sale it says so, and only there', (tester) async {
      await sheet(tester, {'maxAllowed': 3, 'configuredLimit': 3, 'limitedBy': 'NONE', 'available': 90});
      await tap(tester, find.byIcon(Icons.add));
      expect(find.textContaining('in one sale'), findsNothing);
      await tap(tester, find.byIcon(Icons.add));
      expect(find.text('At most 3 cards in one sale'), findsOneWidget);
      expect(find.text('No more available'), findsNothing);
    });

    testWidgets('a hundred at once can be picked with one tap, and a larger number comes down to it', (tester) async {
      await sheet(tester, {'maxAllowed': 100, 'configuredLimit': 100, 'limitedBy': 'NONE'}, lang: 'ar');
      await tap(tester, find.byIcon(Icons.edit_outlined));
      await tap(tester, find.text('100'));
      expect(find.text('الحد الأقصى 100 كارت بالعملية الواحدة'), findsOneWidget);
      final label = tester.renderObject<RenderParagraph>(find.text('بيع 100 بطاقة'));
      expect(label.didExceedMaxLines || label.size.width > 180, isFalse, reason: 'the gold button names the number whole');
      await type(tester, '2', 'تأكيد');
      expect(find.textContaining('بالعملية الواحدة'), findsNothing);
      await type(tester, '400', 'تأكيد');
      expect(find.text('الحد الأقصى 100 كارت بالعملية الواحدة'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('where the stock ends it names no number (PROD-013)', (tester) async {
      await sheet(tester, {'maxAllowed': 2, 'configuredLimit': 100, 'limitedBy': 'STOCK', 'available': 2});
      await tap(tester, find.byIcon(Icons.add));
      expect(find.text('No more available'), findsOneWidget);
    });

    testWidgets('where the limit of the day ends it says how many are left', (tester) async {
      await sheet(tester, {'maxAllowed': 2, 'configuredLimit': 100, 'limitedBy': 'CAP', 'capRemaining': 2});
      expect(find.text('Daily limit — 2 left'), findsOneWidget);
    });

    // PROD-156 (the client, 24 Dec): «خليهة فقط لقد تجاوزت العدد المسموح باليوم الواحد».
    for (final (lang, sell, words) in [
      ('ar', 'بيع ونسخ', 'لقد تجاوزت العدد المسموح باليوم الواحد'),
      ('en', 'Sell & copy', 'You have reached the number of cards allowed per day'),
    ]) {
      testWidgets('over the limit of the day it reads only the client\'s sentence ($lang)', (tester) async {
        await sheet(tester, {'maxAllowed': 1, 'configuredLimit': 1}, lang: lang,
            refusal: const ApiException(
                'لقد تجاوزت العدد المسموح باليوم الواحد · You have reached the number of cards allowed per day', 429));
        await tap(tester, find.text(sell));
        expect(find.text(words), findsOneWidget);
      });
    }
  });
}
