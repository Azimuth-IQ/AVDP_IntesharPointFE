import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_companies_view.dart';

import 'rabiaa_kit.dart';

/// PROD-133, the owner (25 Dec 2026): «the API may hold multiple companies, not only Al-Rabiaa, so the API's response
/// should consider multiple companies, multiple vouchers, multiple governorates». HQ opens each company to every main
/// agent or to some, under one of our own companies, and decides card by card what the shops see.
///
/// The offers are UAT's of that day: a 1-month card the API files under «نجوم» and a 6-month one without a company.
Map<String, dynamic> _offer(String id, String gov, double cost, double public, bool inStock) =>
    {'offerId': id, 'governorate': gov, 'vendorPrice': cost, 'publicPrice': public, 'inStock': inStock};

/// [more] changes the card: hidden, waiting for a company, uploaded cards first.
Map<String, dynamic> _month([Map<String, dynamic> more = const {}]) => {
      'sku': 'NJ-1M', 'name': 'Nojoom Alrabiaa 1 Month', 'companyKey': '2', 'published': true, 'onSale': true,
      'offers': [
        _offer('1-anb', 'ANBAR', 16500, 20000, false),
        _offer('1-bgd', 'BAGHDAD', 21500, 25000, true),
        _offer('1-bsr', 'BASRA', 16500, 20000, true),
        _offer('1-njf', 'NAJAF', 18500, 22000, false),
      ],
      ...more,
    };

Map<String, dynamic> _sixMonths([Map<String, dynamic> more = const {}]) => {
      'sku': 'NJ-6M', 'name': 'Nojoom Alrabiaa 6 Month', 'companyKey': '', 'published': false, 'onSale': false,
      'offers': [_offer('6-bgd', 'BAGHDAD', 105000, 110000, true), _offer('6-bsr', 'BASRA', 85000, 90000, false)],
      ...more,
    };

Map<String, dynamic> _company(String key, String? name, {String open = 'NONE', List<String> agents = const [], String? ours, bool byHand = false}) => {
      'key': key, 'name': name, 'byHand': byHand, 'open': open, 'agentIds': agents,
      'companyId': ours, 'companyName': ours == null ? null : 'نجوم الرابعة', 'cards': 1, 'published': 1,
    };

final _opened = _company('2', 'نجوم', open: 'ALL', ours: 'c1');
final _nameless = _company('', null);

FakeServer _server({
  List<Map<String, dynamic>>? companies,
  List<Map<String, dynamic>>? cards,
  List<Map<String, dynamic>> unfiled = const [],
}) =>
    FakeServer(data: {
      Endpoints.nojoomCompanies: (_) => companies ?? [_nameless, _opened],
      Endpoints.nojoomCards: (_) =>
          {'cards': cards ?? [_sixMonths(), _month()], 'unfiled': unfiled, 'lastSyncedAt': '2026-12-25T18:00:00Z'},
      Endpoints.nojoomAgents: (_) => [
            {'entityId': 'm1', 'name': 'الانتشار', 'amount': const {}},
            {'entityId': 'm2', 'name': 'تجريبي', 'amount': const {}},
          ],
      Endpoints.companyReadAll: (_) => [
            {'id': 'c1', 'name': 'نجوم الرابعة'},
            {'id': 'c2', 'name': 'ALNAWARES'},
          ],
      Endpoints.definitionReadAll: (_) => [
            {'sku': 'UP-1M', 'name': 'Alrabeaa 1 month'},
            {'sku': 'NJ-1M', 'name': 'Nojoom Alrabiaa 1 Month', 'fulfilment': 'LIVE'},
          ],
    }, answer: {
      Endpoints.nojoomCompanyOpen: (_) => const [],
      Endpoints.supplierSync: (_) => 7,
    });

void _noTab(String _) {}

void main() {
  setUpAll(loadAppFonts);
  const page = NojoomCompaniesView(supplier: Supplier.rabiaa, onOpenTab: _noTab);

  /// Picks [choice] in the dropdown [field].
  Future<void> pick(WidgetTester tester, String field, String choice) async {
    await tap(tester, byKey(field));
    await tap(tester, find.text(choice).last);
  }

  group('the companies', () {
    testWidgets('each with its cards; a card is one table: governorate, our cost, public price, stock', (tester) async {
      await open(tester, _server(), page);
      expect(texts(tester, byKey('nojoom-company-2')).take(3),
          ['نجوم الرابعة', 'Al-Rabiaa calls it: نجوم', 'Open to every main agent']);
      expect(texts(tester, byKey('nojoom-card-NJ-1M')), [
        'Nojoom Alrabiaa 1 Month', 'On sale',
        'Governorate', 'Our cost', 'Public price', 'Stock',
        'Baghdad', '21,500', '25,000', 'In stock',
        'Basra', '16,500', '20,000', 'In stock',
        'Najaf', '18,500', '22,000', 'Sold out',
        'Anbar', '16,500', '20,000', 'Sold out',
      ]);
      expect(texts(tester, byKey('nojoom-company-')).take(2), ['Cards with no company name', 'Closed']);
      expect(texts(tester, byKey('nojoom-card-NJ-6M')).take(2), ['Nojoom Alrabiaa 6 Month', 'Company closed']);
    });

    testWidgets('once its last card was moved to a company, «no company name» is not a row any more', (tester) async {
      await open(tester, _server(cards: [_month(), _sixMonths({'companyKey': '2'})]), page);
      expect(byKey('nojoom-company-'), findsNothing);
      expect(byKey('nojoom-card-NJ-6M'), findsOneWidget, reason: 'one company is left, so its cards show at once');
    });

    testWidgets('more than two start folded, and open one by one', (tester) async {
      await open(tester, _server(companies: [_nameless, _opened, _company('3', 'ALNAWARES')]), page);
      expect(byKey('nojoom-card-NJ-1M'), findsNothing);
      await tap(tester, byKey('nojoom-company-cards-2'));
      expect(byKey('nojoom-card-NJ-1M'), findsOneWidget);
      expect(byKey('nojoom-card-NJ-6M'), findsNothing);
      expect(byKey('nojoom-company-cards-3'), findsNothing, reason: 'it has no card yet');
    });

    testWidgets('opened to everyone under our company of the same name, chosen by itself', (tester) async {
      final server = _server(companies: [_company('7', 'alnawares ')]);
      await open(tester, server, page);
      await tap(tester, byKey('nojoom-company-open-7'));
      expect(tester.widget<DropdownButtonFormField<String>>(byKey('nojoom-our-company')).initialValue, 'c2');
      await tap(tester, byKey('nojoom-open-confirm'));
      expect(server.posted.single,
          sent(Endpoints.nojoomCompanyOpen, {'key': '7', 'open': 'ALL', 'agentIds': <String>[], 'companyId': 'c2'}));
    });

    testWidgets('opened to some: at least one main agent, and only they are sent', (tester) async {
      final server = _server(companies: [_company('7', 'ALNAWARES')]);
      await open(tester, server, page);
      await tap(tester, byKey('nojoom-company-open-7'));
      await tap(tester, byKey('nojoom-open-some'));
      FilledButton confirm() => tester.widget(byKey('nojoom-open-confirm'));
      expect(confirm().onPressed, isNull, reason: 'nobody is chosen');
      await tap(tester, byKey('nojoom-open-agent-m2'));
      await tap(tester, byKey('nojoom-open-confirm'));
      expect(server.posted.single.body, {'key': '7', 'open': 'SOME', 'agentIds': ['m2'], 'companyId': 'c2'});
      expect(find.text('Open to 1 main agent'), findsOneWidget);
    });

    testWidgets('one we do not have: a new company of its name is offered; without a name, HQ says which', (tester) async {
      final server = _server(companies: [_company('8', 'Yanabeaa'), _nameless]);
      await open(tester, server, page);
      await tap(tester, byKey('nojoom-company-open-8'));
      await tap(tester, byKey('nojoom-open-confirm'));
      expect(server.posted.last.body, {'key': '8', 'open': 'ALL', 'agentIds': <String>[], 'newName': 'Yanabeaa'});

      await tap(tester, byKey('nojoom-company-open-'));
      FilledButton confirm() => tester.widget(byKey('nojoom-open-confirm'));
      expect(confirm().onPressed, isNull, reason: 'no company is guessed');
      await pick(tester, 'nojoom-our-company', 'نجوم الرابعة');
      await tap(tester, byKey('nojoom-open-confirm'));
      expect(server.posted.last.body, {'key': '', 'open': 'ALL', 'agentIds': <String>[], 'companyId': 'c1'});
    });

    testWidgets('changing an open one starts from what it is', (tester) async {
      final server = _server(companies: [_company('2', 'نجوم', open: 'SOME', agents: ['m1'], ours: 'c1')]);
      await open(tester, server, page);
      await tap(tester, byKey('nojoom-company-change-2'));
      expect(tester.widget<CheckboxListTile>(byKey('nojoom-open-agent-m1')).value, isTrue);
      await tap(tester, byKey('nojoom-open-agent-m2'));
      await tap(tester, byKey('nojoom-open-confirm'));
      expect(server.posted.single.body, {'key': '2', 'open': 'SOME', 'agentIds': ['m1', 'm2'], 'companyId': 'c1'});
    });

    testWidgets('closing asks first', (tester) async {
      final server = _server();
      await open(tester, server, page);
      await tap(tester, byKey('nojoom-company-close-2'));
      expect(find.textContaining('Its cards disappear from the shops at once'), findsOneWidget);
      expect(server.posted, isEmpty);
      await confirm(tester);
      expect(server.posted.single.body, {'key': '2', 'open': 'NONE', 'agentIds': <String>[]});
    });
  });

  group('a card', () {
    testWidgets('that waits in an open company is put on sale from its own line', (tester) async {
      final server = _server(cards: [_month({'published': false, 'onSale': false})]);
      await open(tester, server, page);
      expect(texts(tester, byKey('nojoom-card-NJ-1M')).take(3), ['Nojoom Alrabiaa 1 Month', 'Not on sale', 'Put on sale']);
      await tap(tester, byKey('nojoom-card-publish-NJ-1M'));
      await confirm(tester);
      expect(server.posted.single, sent(Endpoints.nojoomPublish, {'sku': 'NJ-1M', 'published': true}));
    });

    testWidgets('of a closed company waits with it: nothing to press', (tester) async {
      await open(tester, _server(), page);
      expect(byKey('nojoom-card-publish-NJ-6M'), findsNothing);
      await tap(tester, byKey('nojoom-card-options-NJ-6M'));
      expect(find.text('Hide from the shops'), findsNothing);
    });

    testWidgets('is hidden from the shops, after being asked', (tester) async {
      final server = _server();
      await open(tester, server, page);
      await tap(tester, byKey('nojoom-card-options-NJ-1M'));
      await tap(tester, find.text('Hide from the shops'));
      expect(server.posted, isEmpty);
      await confirm(tester);
      expect(server.posted.single.body, {'sku': 'NJ-1M', 'published': false});
    });

    testWidgets('stops selling in one governorate, after being asked', (tester) async {
      final server = _server();
      await open(tester, server, page);
      await tap(tester, byKey('nojoom-card-options-NJ-1M'));
      await tap(tester, find.text('Stop selling in: Basra'));
      expect(server.posted, isEmpty, reason: 'nothing is sent before the answer');
      expect(find.textContaining('Shops stop seeing «Nojoom Alrabiaa 1 Month» in: Basra'), findsOneWidget);
      await confirm(tester);
      expect(server.posted.single, sent(Endpoints.supplierOfferUnmap, {'offerId': '1-bsr'}));
      expect(find.textContaining('is no longer sold in: Basra'), findsOneWidget);
    });

    testWidgets('moves to another company of the API, or to one of ours it does not name', (tester) async {
      final server = _server();
      await open(tester, server, page);
      await tap(tester, byKey('nojoom-card-options-NJ-6M'));
      await tap(tester, find.text('Move to another company'));
      await pick(tester, 'nojoom-move-to', 'نجوم الرابعة');
      await tap(tester, byKey('nojoom-move-confirm'));
      expect(server.posted.single, sent(Endpoints.nojoomCardCompany, {'sku': 'NJ-6M', 'key': '2'}));

      await tap(tester, byKey('nojoom-card-options-NJ-6M'));
      await tap(tester, find.text('Move to another company'));
      await pick(tester, 'nojoom-move-to', 'ALNAWARES');
      await tap(tester, byKey('nojoom-move-confirm'));
      expect(server.posted.last.body, {'sku': 'NJ-6M', 'companyId': 'c2'});
    });

    testWidgets('lets uploaded cards of the same kind sell first; only uploaded ones are offered', (tester) async {
      final server = _server();
      await open(tester, server, page);
      await tap(tester, byKey('nojoom-card-options-NJ-1M'));
      await tap(tester, find.text('Sell uploaded cards first'));
      expect(byKey('nojoom-stock-NJ-1M'), findsNothing, reason: 'it is bought when sold: it has no stock');
      await tap(tester, byKey('nojoom-stock-UP-1M'));
      expect(server.posted.single, sent(Endpoints.nojoomStockFirst, {'sku': 'NJ-1M', 'stockSku': 'UP-1M'}));

      final set = _server(cards: [_month({'stockSku': 'UP-1M', 'stockName': 'Alrabeaa 1 month'})]);
      await open(tester, set, const NojoomCompaniesView(supplier: Supplier.rabiaa, onOpenTab: _noTab, key: ValueKey('again')));
      expect(find.text('Sells first: Alrabeaa 1 month (uploaded)'), findsOneWidget);
      await tap(tester, byKey('nojoom-card-options-NJ-1M'));
      await tap(tester, find.text('Sell uploaded cards first'));
      await tap(tester, byKey('nojoom-stock-'));
      expect(set.posted.single.body, {'sku': 'NJ-1M', 'stockSku': ''});
    });

    testWidgets('without a company is listed apart, says what it waits for, and is given one there', (tester) async {
      final server = _server(companies: [_opened], cards: [_month(), _sixMonths({'companyKey': null})]);
      await open(tester, server, page);
      expect(find.text('Cards waiting for a company'), findsOneWidget);
      expect(texts(tester, byKey('nojoom-card-NJ-6M'))[1], 'Governorate', reason: 'no «company closed»: it has none');
      await tap(tester, byKey('nojoom-card-options-NJ-6M'));
      await tap(tester, find.text('Move to another company'));
      await pick(tester, 'nojoom-move-to', 'نجوم الرابعة');
      await tap(tester, byKey('nojoom-move-confirm'));
      expect(server.posted.single.body, {'sku': 'NJ-6M', 'key': '2'});
    });
  });

  group('what our shops do not sell', () {
    testWidgets('says why, and goes back where it was without looking anything up', (tester) async {
      final server = _server(unfiled: [
        {'offerId': 'x', 'title': 'Nojoom  Alrabiaa 1 Month ', 'provinceName': 'الرمادي (الانبار)', 'governorate': 'ANBAR',
          'vendorPrice': 16500, 'publicPrice': 20000, 'inStock': true, 'hqTookOff': true},
      ]);
      await open(tester, server, page);
      expect(texts(tester, byKey('nojoom-unsold-x')),
          ['Nojoom  Alrabiaa 1 Month', 'Anbar · Our cost 16,500 · Public 20,000 · In stock', 'Taken off by HQ', 'Sell in our shops']);
      await tap(tester, find.text('Sell in our shops'));
      await tap(tester, byKey('sell-confirm'));
      expect(server.posted.single, sent(Endpoints.supplierOfferMap, {'offerId': 'x', 'sku': 'NJ-1M', 'governorate': 'ANBAR'}));
      expect(find.text('«Nojoom Alrabiaa 1 Month» is now sold in: Anbar'), findsOneWidget);
    });

    testWidgets('an offer whose governorate is not known never goes on sale everywhere by itself', (tester) async {
      final server = _server(unfiled: [
        {'offerId': 'x', 'title': 'Something new', 'provinceName': 'محافظة جديدة', 'vendorPrice': 16500, 'inStock': true},
      ]);
      await open(tester, server, page);
      await tap(tester, find.text('Sell in our shops'));
      FilledButton confirm() => tester.widget(byKey('sell-confirm'));
      expect(confirm().onPressed, isNull, reason: 'neither the card nor the governorate is guessed');
      await pick(tester, 'sell-as', 'Nojoom Alrabiaa 6 Month');
      expect(confirm().onPressed, isNull);
      await pick(tester, 'sell-where', 'Every governorate');
      await tap(tester, byKey('sell-confirm'));
      expect(server.posted.single.body, {'offerId': 'x', 'sku': 'NJ-6M', 'governorate': null});
      expect(find.textContaining('once «Nojoom Alrabiaa 6 Month» is on sale'), findsOneWidget, reason: 'its company is closed');
    });

    testWidgets('a receiver cannot be sold, and a long list opens on request', (tester) async {
      await open(tester, _server(unfiled: [
        for (var i = 0; i < 9; i++) {'offerId': 'd$i', 'title': 'Receiver $i', 'category': 'device', 'vendorPrice': 40000},
      ]), page);
      expect(find.text('Sell in our shops'), findsNothing);
      expect(find.text('Receiver — not a card'), findsNWidgets(5));
      await tap(tester, find.text('Show all (9)'));
      expect(find.text('Receiver — not a card'), findsNWidgets(9));
    });
  });

  testWidgets('«Check now» reads Al-Rabiaa, says how much it has, and shows the page again', (tester) async {
    final server = _server();
    await open(tester, server, page);
    server.read.clear();
    await tap(tester, byKey('nojoom-sync-now'));
    expect(server.posted.single.path, Endpoints.supplierSync);
    expect(server.read.map((r) => r.path), containsAll([Endpoints.nojoomCompanies, Endpoints.nojoomCards]));
    expect(find.text('Al-Rabiaa answered: 7 offers'), findsOneWidget);
  });

  testWidgets('an HQ user without these sections reads the page and changes nothing', (tester) async {
    await open(tester, _server(unfiled: [{'offerId': 'x', 'title': 'Something new'}]), page,
        session: () => FakeSession(only: {Capability.CREATE_TRANSACTIONS}));
    expect(find.text('Nojoom Alrabiaa 1 Month'), findsOneWidget);
    for (final key in ['nojoom-sync-now', 'nojoom-company-open-', 'nojoom-company-change-2', 'nojoom-company-close-2', 'nojoom-card-options-NJ-1M']) {
      expect(byKey(key), findsNothing, reason: key);
    }
    expect(find.text('Sell in our shops'), findsNothing);
  });

  for (final (lang, width) in [('ar', 360.0), ('ar', 1280.0), ('en', 360.0), ('en', 1280.0)]) {
    testWidgets('fits in $lang at $width', (tester) async {
      await open(
          tester,
          _server(
            companies: [_opened, _company('own:c9', null, open: 'SOME', agents: ['m1'], ours: 'c9', byHand: true)],
            cards: [
              _month({'stockSku': 'UP-1M', 'stockName': 'ALRABEAA SPORT 1 MONTH'}),
              _sixMonths({'companyKey': '2'}), // hidden in an open company: the pill and the button side by side
              _sixMonths({'sku': 'NJ-9M', 'companyKey': null}),
            ],
            unfiled: [
              {'offerId': 'd', 'title': 'جهاز استقبال نجوم الرابعة HD', 'provinceName': 'بغداد', 'governorate': 'BAGHDAD', 'category': 'device', 'vendorPrice': 40000, 'publicPrice': 45000},
              {'offerId': 'p', 'title': 'BeIN Sport Premium 1 Month', 'provinceName': 'بغداد', 'governorate': 'BAGHDAD', 'packageType': 'premium', 'vendorPrice': 18500, 'inStock': true},
            ],
          ),
          page,
          lang: lang,
          width: width);
      expect(tester.takeException(), isNull);
      final (one, six) = (tester.getRect(byKey('nojoom-card-NJ-1M')), tester.getRect(byKey('nojoom-card-NJ-6M')));
      expect(one.top == six.top, width > 1000, reason: 'side by side on a computer, one under the other on a phone');
    });
  }
}
