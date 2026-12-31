import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/companies/domain/company.dart';
import 'package:inteshar/features/companies/presentation/companies_page.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart';
import 'package:inteshar/features/inventory/domain/copy_as.dart';
import 'package:inteshar/features/inventory/domain/product_definition.dart';
import 'package:inteshar/features/inventory/presentation/definitions_page.dart';
import 'package:inteshar/features/pos/application/pos_pin_controller.dart';
import 'package:inteshar/features/pos/domain/sold_codes_text.dart';
import 'package:inteshar/features/pos/presentation/pos_home_page.dart';

import '../suppliers/rabiaa_kit.dart';

/// PROD-177 (the owner, 29 Dec 2026): a customer pastes a PUBG card into the game's one-line box, where «Pubg_60 × 1» in
/// front of the code makes the site refuse it. HQ says on the company, and on a card that differs, that «بيع ونسخ» copies
/// the code alone. Until HQ does, everything is copied as before (PROD-074).
class _Server extends FakeServer {
  _Server({super.data, super.answer});
  final saved = <({String path, Map<String, dynamic> body})>[];

  @override
  Future<Response<dynamic>> put(String path, {dynamic data, Map<String, dynamic>? params}) async {
    final body = (data as Map).cast<String, dynamic>();
    saved.add((path: path, body: body));
    return Response(requestOptions: RequestOptions(path: path), statusCode: 200, data: {'status': 200, 'message': 'ok', 'data': body});
  }
}

void main() {
  setUpAll(loadAppFonts);

  group('the copied text', () {
    test('the code alone, exactly as sold; several cards one per line', () {
      expect(soldCodesText(name: 'Pubg_60', pins: [' ABCD1234EF '], codeOnly: true), 'ABCD1234EF');
      expect(soldCodesText(name: 'Pubg_60', pins: ['A1', '', 'B2'], codeOnly: true), 'A1\nB2');
    });

    test('without the setting: as before', () {
      expect(soldCodesText(name: 'Pubg_60', pins: ['A1']), 'Pubg_60 × 1\nA1');
    });
  });

  group('what HQ set', () {
    test('travels with the company; an older server (no field) means the name too', () {
      final c = Company.fromJson({'id': 'co', 'name': 'PUBG', 'copyAs': 'CODE'});
      expect(c.copyCodeOnly, isTrue);
      expect(c.toJson()['copyAs'], 'CODE');
      expect(c.copyWith(name: 'x').copyCodeOnly, isTrue);
      expect(Company.fromJson({'id': 'co', 'name': 'Zain'}).copyCodeOnly, isFalse);
      expect(const Company(name: 'Zain').toJson()['copyAs'], 'NAME_AND_CODE');
    });

    test('travels with the card, and is not sent by a page that never knew it', () {
      const card = {'id': 'd', 'name': 'Pubg_60', 'sku': 'PUBG60', 'defaultPrice': 1500};
      expect(ProductDefinition.fromJson({...card, 'copyAs': 'NAME_AND_CODE'}).toJson()['copyAs'], 'NAME_AND_CODE');
      expect(ProductDefinition.fromJson({...card, 'copyAs': 'CODE'}).copyWith(name: 'x').copyAs, CopyAs.code);
      expect(ProductDefinition.fromJson(card).copyAs, isNull);
      expect(ProductDefinition.fromJson(card).toJson().containsKey('copyAs'), isFalse,
          reason: 'saving the template or the price of a card must not change what it copies');
    });

    test('reaches the shop on its list', () {
      expect(SellableSku.fromJson({'sku': 'PUBG60', 'copyCodeOnly': true}).copyCodeOnly, isTrue);
      expect(SellableSku.fromJson({'sku': 'PUBG60'}).copyCodeOnly, isFalse);
    });
  });

  group('HQ sets it', () {
    testWidgets('on the company, with one switch', (tester) async {
      final server = _Server(data: {
        Endpoints.companyReadAll: (_) => [{'id': 'co', 'name': 'PUBG', 'active': true}],
        Endpoints.companyRestrictions: (_) => const [],
      });
      await open(tester, server, const CompaniesPage(), width: 900, height: 1600);
      await tap(tester, byKey('company-settings-co')); // PROD-199: the line itself opens the company's cards
      final own = byKey('company-copy-code-only');
      expect(tester.widget<SwitchListTile>(own).value, isFalse);
      await tap(tester, own);
      await tap(tester, find.text('Save'));
      expect(server.saved.single.path, Endpoints.companyUpdate);
      expect(server.saved.single.body, containsPair('copyAs', 'CODE'));
      expect(server.saved.single.body, containsPair('name', 'PUBG'));
    });

    testWidgets('on a card: like its company (and what that is), or its own', (tester) async {
      Future<_Server> card({String? copyAs, String? companys, String lang = 'en'}) async {
        final server = _Server(data: {
          Endpoints.definitionReadAll: (_) => [
                {'id': 'd', 'name': 'Pubg_60', 'sku': 'PUBG60', 'defaultPrice': 1500, 'companyId': 'co', 'copyAs': ?copyAs},
              ],
          Endpoints.companyReadAll: (_) => [{'id': 'co', 'name': 'PUBG', 'copyAs': ?companys}],
        });
        await open(tester, server, const DefinitionsPage(), lang: lang, width: lang == 'ar' ? 360 : 600, height: 1600);
        await tap(tester, find.text('Pubg_60'));
        return server;
      }

      // Never set, and its company copies the code alone.
      var server = await card(companys: 'CODE');
      expect(find.text('As its company: The code only'), findsOneWidget);
      await tap(tester, find.byKey(const Key('defs-copy-as')));
      await tap(tester, find.text('The card\'s name and the code').last);
      await tap(tester, find.text('Save'));
      expect(server.saved.single.path, Endpoints.definitionUpdate);
      expect(server.saved.single.body, containsPair('copyAs', 'NAME_AND_CODE'));

      // A card of its own, back to its company.
      server = await card(copyAs: 'CODE');
      expect(find.text('The code only'), findsOneWidget);
      await tap(tester, find.byKey(const Key('defs-copy-as')));
      await tap(tester, find.text('As its company: The card\'s name and the code').last);
      await tap(tester, find.text('Save'));
      expect(server.saved.single.body, containsPair('copyAs', 'COMPANY'));

      // In Arabic, on a narrow phone.
      await card(companys: 'CODE', lang: 'ar');
      expect(find.text('مثل شركتها: الكود فقط'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the shop', () {
    Future<String?> sellAndCopy(WidgetTester tester, {required bool codeOnly}) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final server = _Server(data: {
        Endpoints.productSellable: (_) => [
              {
                'sku': 'PUBG60', 'name': 'Pubg_60', 'governorate': 'BAGHDAD', 'price': 1500.0, 'available': 9, 'affordable': 3,
                'companyName': 'PUBG', if (codeOnly) 'copyCodeOnly': true,
              },
            ],
        Endpoints.balance: (_) => {'entityId': 'me', 'tier': 'WALLET', 'available': 32000},
      }, answer: {
        Endpoints.productDraw: (_) => {
              'operationId': 'op-1', 'receiptNo': 7, 'companyName': 'PUBG', 'categoryName': 'Pubg_60',
              'product': {
                'id': 'p-1', 'serialNumber': 'SN-1', 'pin': 'ABCD1234EF', 'status': 'PRINTED',
                'productDefinition': {'id': 'd1', 'sku': 'PUBG60', 'name': 'Pubg_60', 'defaultPrice': 1500.0},
              },
            },
      });
      await open(tester, server, const PosHomePage(), height: 1400, session: () => FakeSession(type: 'STORE'),
          overrides: [posUnlockedProvider.overrideWith((_) => true)]);
      await tap(tester, find.text('PUBG'));
      await tap(tester, find.text('Pubg_60'));
      await tap(tester, byKey('pos-sell-and-copy'));
      expect(server.posted.map((r) => r.path), contains(Endpoints.productDraw));
      return copied;
    }

    testWidgets('«بيع ونسخ» copies the code alone', (tester) async {
      expect(await sellAndCopy(tester, codeOnly: true), 'ABCD1234EF');
    });

    testWidgets('and the name with it where HQ set nothing', (tester) async {
      expect(await sellAndCopy(tester, codeOnly: false), 'Pubg_60 × 1\nABCD1234EF');
    });
  });
}
