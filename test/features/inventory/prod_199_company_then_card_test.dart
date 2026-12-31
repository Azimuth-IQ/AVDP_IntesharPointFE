import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/companies/domain/company.dart';
import 'package:inteshar/features/companies/presentation/companies_page.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/inventory/domain/product_definition.dart';
import 'package:inteshar/features/inventory/domain/voucher_import.dart';
import 'package:inteshar/features/inventory/presentation/batch_add_page.dart';
import 'package:inteshar/features/inventory/presentation/definitions_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-199 (the client, 31 Dec): «عند الضغط على الشركات يجب ان يضهر الكتلوج المرتبط به», «اضافة القسائم الدفعات اضافة سلكتر
/// على الشركة والفئات».
class _FakeApi extends ApiClient {
  _FakeApi({this.companiesFail = false}) : super(Dio());
  final bool companiesFail;

  static const companies = [
    {'id': 'co-zain', 'name': 'ZAIN', 'displayOrder': 2, 'active': true, 'newUploadFormat': true},
    {'id': 'co-asia', 'name': 'ASIACELL', 'displayOrder': 1, 'active': true, 'newUploadFormat': true},
    {'id': 'co-sony', 'name': 'PlayStation', 'displayOrder': 3, 'active': true},
    {'id': 'co-new', 'name': 'KOREK', 'displayOrder': 4, 'active': true},
  ];
  static const cards = [
    {'id': 'z5', 'name': 'Zain_5,000', 'sku': 'ZAIN-5000', 'companyId': 'co-zain', 'defaultPrice': '5000'},
    {'id': 'a10', 'name': 'Asiacell_10,000', 'sku': 'ASIA-10000', 'companyId': 'co-asia', 'defaultPrice': '10000', 'displayOrder': 2},
    {'id': 'a5', 'name': 'Asiacell_5,000', 'sku': 'ASIA-5000', 'companyId': 'co-asia', 'defaultPrice': '5000', 'displayOrder': 1},
    {'id': 'p1', 'name': 'PSN 100', 'sku': 'PSN-100', 'companyId': 'co-sony', 'defaultPrice': '100'},
    {'id': 'g1', 'name': 'Gift', 'sku': 'GIFT', 'companyId': '', 'defaultPrice': '1'},
  ];

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    if (path == Endpoints.companyReadAll && companiesFail) throw Exception('down');
    return Response(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
      data: {
        'status': 200,
        'message': 'ok',
        'data': switch (path) {
          Endpoints.companyReadAll => jsonDecode(jsonEncode(companies)),
          Endpoints.definitionReadAll => jsonDecode(jsonEncode(cards)),
          Endpoints.entitySearch => {
              'items': [
                {'id': 'm1', 'name': 'الانتشار', 'type': 'AGENT1', 'governorates': <String>[]},
              ],
              'hasMore': false,
            },
          _ => <dynamic>[],
        },
      },
    );
  }
}

class _Hq extends AuthController {
  _Hq(this.caps);
  final Set<Capability> caps;

  @override
  Future<AuthState> build() async => AuthAuthenticated(
        entity: Entity(id: 'hq', meta: const EntityMeta(name: 'HQ'), type: EntityType.INTESHAR),
        role: UserRole.ADMIN,
        effectiveCapabilities: caps,
      );
}

const _all = {Capability.MANAGE_COMPANIES, Capability.MANAGE_CATALOG};

Future<GoRouter> _open(WidgetTester tester, String at, {Set<Capability> caps = _all, bool companiesFail = false, Size size = const Size(1200, 1600)}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final router = GoRouter(initialLocation: at, routes: [
    GoRoute(path: '/hq/companies', builder: (_, _) => const Scaffold(body: CompaniesPage())),
    GoRoute(
        path: '/hq/definitions',
        builder: (_, s) => DefinitionsPage(companyId: s.uri.queryParameters['company'])),
    GoRoute(path: '/hq/batch', builder: (_, _) => const Scaffold(body: BatchAddPage())),
  ]);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(_FakeApi(companiesFail: companiesFail)),
      authStateProvider.overrideWith(() => _Hq(caps)),
    ],
    child: Consumer(builder: (_, ref, _) {
      if (!ref.watch(authStateProvider).hasValue) return const SizedBox();
      return MaterialApp.router(
        theme: buildBrandThemes().light,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      );
    }),
  ));
  await tester.pumpAndSettle();
  return router;
}

void main() {
  group('a pressed company', () {
    testWidgets('opens its cards; the list goes back to every card', (tester) async {
      final router = await _open(tester, '/hq/companies');
      await tester.tap(find.text('ASIACELL'));
      await tester.pumpAndSettle();
      expect(router.routerDelegate.currentConfiguration.uri.toString(), '/hq/definitions?company=co-asia');
      expect(find.text('Asiacell_5,000'), findsOneWidget);
      expect(find.text('Asiacell_10,000'), findsOneWidget);
      expect(find.text('Zain_5,000'), findsNothing);

      await tester.tap(find.byKey(const Key('catalog-company')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All companies').last);
      await tester.pumpAndSettle();
      expect(find.text('Zain_5,000'), findsOneWidget);
      expect(find.text('Gift'), findsOneWidget);
    });

    testWidgets('without a card opens too, says so, and stands in the list', (tester) async {
      await _open(tester, '/hq/companies');
      await tester.tap(find.text('KOREK'));
      await tester.pumpAndSettle();
      expect(find.text('This company has no cards yet.'), findsOneWidget);
      expect(find.text('KOREK'), findsOneWidget);
    });

    testWidgets('the pencil opens its settings, on the same page', (tester) async {
      final router = await _open(tester, '/hq/companies');
      await tester.tap(find.byKey(const ValueKey('company-settings-co-asia')));
      await tester.pumpAndSettle();
      expect(find.text('Edit company'), findsOneWidget);
      expect(router.routerDelegate.currentConfiguration.uri.toString(), '/hq/companies');
    });

    testWidgets('somebody who may not open the catalog gets the settings, as before', (tester) async {
      final router = await _open(tester, '/hq/companies', caps: const {Capability.MANAGE_COMPANIES});
      await tester.tap(find.text('ASIACELL'));
      await tester.pumpAndSettle();
      expect(router.routerDelegate.currentConfiguration.uri.toString(), '/hq/companies');
      expect(find.text('Edit company'), findsOneWidget);
    });

    testWidgets("the side menu's Catalog, pressed over a company's cards, shows every card", (tester) async {
      final router = await _open(tester, '/hq/definitions?company=co-zain');
      expect(find.text('Asiacell_5,000'), findsNothing);
      router.go('/hq/definitions');
      await tester.pumpAndSettle();
      expect(find.text('Asiacell_5,000'), findsOneWidget);
    });

    testWidgets('the names cannot be read: the plain catalog, as before', (tester) async {
      await _open(tester, '/hq/definitions?company=co-zain', companiesFail: true);
      expect(find.text('Asiacell_5,000'), findsOneWidget);
      expect(find.text('Zain_5,000'), findsOneWidget);
      expect(find.byKey(const Key('catalog-company')), findsNothing);
    });

    testWidgets('a phone: both pages fit', (tester) async {
      await _open(tester, '/hq/companies', size: const Size(360, 780));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('ASIACELL'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Asiacell_5,000'), findsOneWidget);
    });
  });

  group('the upload', () {
    DropdownButton<String> companyList(WidgetTester tester) => tester.widget(find.descendant(
        of: find.byKey(const ValueKey('batch-company-newSew')), matching: find.byType(DropdownButton<String>)));
    DropdownButton<ProductDefinition> cardList(WidgetTester tester) =>
        tester.widget(find.byType(DropdownButton<ProductDefinition>));
    List<String?> skus(WidgetTester tester) => [for (final i in cardList(tester).items ?? const []) i.value?.sku];

    Future<void> chooseCompany(WidgetTester tester, String name) async {
      await tester.tap(find.byType(DropdownButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
    }

    testWidgets('first the company, then only its cards; nothing is chosen by itself', (tester) async {
      await _open(tester, '/hq/batch');
      expect([for (final i in companyList(tester).items!) i.value], ['co-asia', 'co-zain'],
          reason: "the NEW format's companies, in HQ's order");
      expect(companyList(tester).value, isNull);
      expect(cardList(tester).value, isNull, reason: 'no card stands there on its own (PROD-179)');
      expect(skus(tester), isEmpty);
      expect(find.text('Choose the company first'), findsWidgets);

      await chooseCompany(tester, 'ASIACELL');
      expect(skus(tester), ['ASIA-5000', 'ASIA-10000'], reason: "only its cards, in HQ's order");
      expect(cardList(tester).value, isNull);

      await tester.tap(find.byType(DropdownButton<ProductDefinition>));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('ASIA-10000').last);
      await tester.pumpAndSettle();
      expect(cardList(tester).value?.sku, 'ASIA-10000');

      // Another company forgets the card of the one before; a company with a single card has it chosen.
      await chooseCompany(tester, 'ZAIN');
      expect(cardList(tester).value?.sku, 'ZAIN-5000');
      await chooseCompany(tester, 'ASIACELL');
      expect(cardList(tester).value, isNull);
    });

    testWidgets('the other format has its own companies, the cards of no company last', (tester) async {
      await _open(tester, '/hq/batch');
      await chooseCompany(tester, 'ASIACELL');
      await tester.tap(find.text('OTHER'));
      await tester.pumpAndSettle();
      final list = tester.widget<DropdownButton<String>>(find.descendant(
          of: find.byKey(const ValueKey('batch-company-other')), matching: find.byType(DropdownButton<String>)));
      expect([for (final i in list.items!) i.value], ['co-sony', '']);
      expect(list.value, isNull, reason: 'a company of the other format is not kept');
      await chooseCompany(tester, 'No company');
      expect(skus(tester), ['GIFT']);
    });

    testWidgets('the companies cannot be read: one list of every card, as before, none chosen', (tester) async {
      await _open(tester, '/hq/batch', companiesFail: true);
      expect(find.byKey(const ValueKey('batch-company-newSew')), findsNothing);
      expect(skus(tester).length, _FakeApi.cards.length);
      expect(cardList(tester).value, isNull);
    });
  });

  test("companies of a list of cards: HQ's order, no company last, a company that is gone counts as none", () {
    final companies = [for (final c in _FakeApi.companies) Company.fromJson(c)];
    ProductDefinition card(String sku, String company) =>
        ProductDefinition(id: sku, name: sku, sku: sku, companyId: company, defaultPrice: '1');
    final cards = [card('G', ''), card('Z', 'co-zain'), card('OLD', 'co-deleted'), card('A', 'co-asia')];
    expect(companiesOfCards(cards, companies), [('co-asia', 'ASIACELL'), ('co-zain', 'ZAIN'), ('', '')]);
    expect(companyOfCard(cards[2], companies), '');
    expect(companiesOfCards(const [], companies), isEmpty);
  });
}
