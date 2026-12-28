import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_inventory_card.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_mine_page.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_page.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_prices_editor.dart';

import 'rabiaa_kit.dart';

/// PROD-057 (the owner, 27 Dec 2026): Asiacell's top-ups and bundles, sent to the customer's number through Masal. HQ
/// runs them from a page of its own with the same five tabs as Al-Rabiaa's: our wallet at Masal, what is on sale, one
/// price per item, the main agents' amounts and the accounts. Nothing on it is a card, and nothing on it asks or
/// changes anything of Al-Rabiaa's.
const _x = Supplier.asiacell;
String _at(String rabiaas) => _x.at(rabiaas);

/// Our wallet at Masal as the owner was shown it: a million, half of it with a main agent.
const _wallet = {
  'typed': false, 'typedLeft': 0, 'walletType': 'limited', 'walletBalance': 1000000, 'walletReadAt': '2026-12-27T12:00:00Z',
  'walletUnreadable': false, 'worth': 1000000, 'withAgents': 520000, 'canGive': 480000,
};

Map<String, dynamic> _status([Map<String, dynamic> more = const {}]) => {
      'enabled': true, 'mode': 'sandbox', 'keySet': true, 'connected': true,
      'checkedAt': '2026-12-27T12:00:00Z', 'okAt': '2026-12-27T12:00:00Z', 'latencyMs': 480,
      'amount': _wallet, 'offers': 4, 'cardsOnSale': 1, 'soldLastDay': 1, 'failedLastDay': 0, 'orders': const <String, int>{},
      ...more,
    };

typedef _Item = ({String sku, String name, String type, String? group, int amount, int cost, int? price, bool stopped});

/// Two top-ups and a bundle of each of two families; Asiacell stopped the last one. One of them has a price.
const _items = <_Item>[
  (sku: 'MA-TOPUP-10000', name: 'تعبئة 10,000', type: 'recharge', group: null, amount: 10000, cost: 10000, price: null, stopped: false),
  (sku: 'MA-TOPUP-5000', name: 'تعبئة 5,000', type: 'recharge', group: null, amount: 5000, cost: 5000, price: 5200, stopped: false),
  (sku: 'MA-W6', name: 'فري سوشيال 6 GB أسبوعية', type: 'bundle', group: 'فري سوشيال', amount: 5000, cost: 4800, price: null, stopped: false),
  (sku: 'MA-ROAM', name: 'التجوال 1 GB', type: 'bundle', group: 'التجوال', amount: 25000, cost: 25000, price: null, stopped: true),
];

Map<String, dynamic> _cards({bool open = true, Set<String> hidden = const {}}) => {
      'cards': [
        for (final i in _items)
          {
            'sku': i.sku, 'name': i.name, 'companyKey': 'asiacell', 'companyName': open ? 'آسياسيل' : null,
            'published': open && !hidden.contains(i.sku), 'onSale': open && !hidden.contains(i.sku),
            'offers': [{'offerId': i.sku, 'governorate': null, 'vendorPrice': i.cost, 'inStock': !i.stopped}],
            'kind': {'type': i.type, 'group': i.group, 'amount': i.amount},
          },
      ],
      'unfiled': const [], 'lastSyncedAt': '2026-12-27T12:00:00Z',
    };

const _groups = [
  {'key': 'فري سوشيال', 'name': 'سوشيال مجاني', 'place': 1, 'items': 1, 'published': 1},
  {'key': 'التجوال', 'name': null, 'place': 2, 'items': 1, 'published': 1},
];

/// The price page of HQ, or of an [agent] that follows it but for its [own] prices.
Map<String, dynamic> _prices({bool agent = false, Map<String, num> own = const {}, Map<String, num> hq = const {}}) => {
      'entityId': agent ? 'm1' : 'hq', 'entityType': agent ? 'AGENT1' : 'INTESHAR', 'name': agent ? 'الانتشار' : 'HQ',
      'follows': own.isEmpty,
      'rows': [
        for (final i in _items)
          () {
            final all = hq[i.sku] ?? i.price;
            final mine = own[i.sku];
            final now = agent ? mine ?? all : all;
            return {
              'sku': i.sku, 'name': i.name, 'company': 'آسياسيل', 'governorate': null, 'publicPrice': null, 'vendorPrice': i.cost,
              'price': agent
                  ? {'own': null, 'ownAll': mine, 'inherited': all, 'from': null, 'now': now}
                  : {'own': all, 'ownAll': null, 'inherited': null, 'from': null, 'now': now},
              'belowCost': now != null && now < i.cost, 'published': true, 'inStock': !i.stopped,
              'kind': i.type, 'group': i.group, 'amount': i.amount,
            };
          }(),
      ],
    };

const _company = {'key': 'asiacell', 'name': 'آسياسيل', 'byHand': false, 'cards': 4, 'published': 4};

Map<String, dynamic> _sale(String id, String status, [Map<String, dynamic> more = const {}]) => {
      'id': id, 'status': status, 'sku': 'MA-TOPUP-5000', 'governorate': null, 'createdAt': '2026-12-27T10:00:00Z',
      'sellerName': 'متجر الكرادة', 'subscriberPhone': '+9647•••••1234', 'vendorPrice': 5000,
      'charges': [{'entityId': 's1', 'creditorId': 'm1', 'amount': 5200}, {'entityId': 'm1', 'creditorId': 'hq', 'amount': 5200}],
      ...more,
    };

FakeServer _server({
  Map<String, dynamic>? status,
  List<Map<String, dynamic>> waiting = const [],
  List<Map<String, dynamic>> recent = const [],
  bool open = true,
}) {
  Map<String, dynamic> pricesOf(Object? id) => _prices(agent: id == 'm1');
  return FakeServer(data: {
    _at(Endpoints.nojoomMe): (_) => {'enabled': true, 'type': 'INTESHAR', 'hq': _wallet},
    _at(Endpoints.supplierStatus): (_) => status ?? _status(),
    _at(Endpoints.supplierOrders): (p) => p['status'] == 'REVIEW' ? waiting : (p['status'] == null ? recent : const []),
    _at(Endpoints.nojoomCards): (_) => _cards(open: open),
    _at(Endpoints.nojoomMoves): (_) => const [],
    _at(Endpoints.nojoomCompanies): (_) => [
          open
              ? {..._company, 'companyId': 'c1', 'companyName': 'آسياسيل', 'open': 'ALL'}
              : {..._company, 'open': 'NONE'},
        ],
    Endpoints.masalGroups: (_) => _groups,
    _at(Endpoints.nojoomPrices): (p) => pricesOf(p['entityId']),
    _at(Endpoints.nojoomPriceAccounts): (_) => [
          {'entityId': 'm1', 'name': 'الانتشار', 'type': 'AGENT1', 'own': const []},
        ],
    _at(Endpoints.nojoomPriceLosses): (_) => const [],
    _at(Endpoints.nojoomAgents): (_) => [
          {'entityId': 'm1', 'name': 'الانتشار', 'governorates': ['BAGHDAD'], 'handDown': 520000,
            'amount': {'entityId': 'm1', 'given': 520000, 'used': 5200, 'left': 514800, 'wholeWallet': false}},
        ],
    _at(Endpoints.nojoomReport): (_) => {
          'type': 'INTESHAR', 'cards': 1, 'paid': 5200, 'charged': 5000, 'difference': 200,
          'lines': [
            {'sku': 'MA-TOPUP-5000', 'name': 'تعبئة 5,000', 'governorate': null, 'cards': 1, 'price': 5200, 'cost': 5000, 'paid': 5200, 'difference': 200},
          ],
          'accounts': [
            {'entityId': 'm1', 'name': 'الانتشار', 'type': 'AGENT1', 'cards': 1, 'paid': 5200, 'charged': 5000, 'difference': 200, 'lines': const []},
          ],
        },
  }, answer: {
    _at(Endpoints.nojoomPublish): (b) => _cards(hidden: {if (b['published'] != true) '${b['sku']}'}),
    Endpoints.masalGroups: (_) => _groups,
    _at(Endpoints.nojoomPrices): (b) {
      final typed = {
        for (final p in b['prices'] as List)
          if ((p as Map)['value'] != null) '${p['sku']}': p['value'] as num,
      };
      return b['entityId'] == 'm1' ? _prices(agent: true, own: typed) : _prices(hq: typed);
    },
  });
}

FakeSession _hq() => FakeSession(on: false, topUps: true);
FakeSession _mainAgent() => FakeSession(type: 'AGENT1', on: false, topUps: true);

const _page = NojoomPage(supplier: _x);

Future<void> _open(WidgetTester tester, FakeServer server, {String? tab, String lang = 'en', double width = 360, FakeSession Function()? session}) =>
    open(tester, server, NojoomPage(key: ValueKey('$tab $lang $width'), supplier: _x, tab: tab), lang: lang, width: width, session: session ?? _hq);

/// Every word on the screen.
List<String> _words(WidgetTester tester) => tester
    .widgetList<RichText>(find.byType(RichText))
    .map((t) => t.text.toPlainText())
    .where((t) => t.trim().isNotEmpty)
    .toList();

void main() {
  setUpAll(loadAppFonts);

  group('the first tab', () {
    testWidgets('is our wallet at Masal, read from them, and says that nothing there is real yet', (tester) async {
      final server = _server();
      await open(tester, server, _page, session: _hq, lang: 'ar');
      expect(find.text('تعبئة آسياسيل'), findsOneWidget);
      expect(find.text('نظام ماسال التجريبي'), findsOneWidget);
      expect(tester.widget<Text>(byKey('nojoom-worth')).data, '1,000,000 د.ع');
      expect(find.text('ماسال تجيب'), findsOneWidget);
      final counting = tester.widget<RadioGroup<bool>>(find.byType(RadioGroup<bool>)).groupValue;
      expect(tester.widget<RadioListTile<bool>>(byKey('nojoom-use-theirs')).value, counting, reason: 'Masal says how much we have');
      expect(tester.widget<RadioListTile<bool>>(byKey('nojoom-use-typed')).enabled, isTrue, reason: 'HQ may go by its own amount instead');
      expect(server.read.map((r) => r.path), everyElement(anyOf(startsWith('/api/masal/'), startsWith('/api/supplier/masal/'))),
          reason: 'nothing of Al-Rabiaa\'s is asked for');
    });

    testWidgets('a sale Masal records differently: HQ says the number got it, and is asked for Masal\'s number only when we lack it',
        (tester) async {
      const other = 'Masal\'s sale under this number is not the one we asked for: another amount';
      final server = _server(waiting: [_sale('a', 'NEEDS_REVIEW', {'responseMessage': other})]);
      await open(tester, server, _page, session: _hq);
      expect(find.text('+9647•••••1234'), findsOneWidget);
      expect(find.text('Reference for Masal: a'), findsOneWidget);
      expect(find.text('Masal\'s record is not of this sale: another amount'), findsOneWidget);
      await tap(tester, find.text('The number got it'));
      final yes = find.descendant(of: find.byType(AlertDialog), matching: find.text('The number got it'));
      await tester.enterText(byKey('asiacell-sale-number'), '900123');
      await tap(tester, yes);
      expect(server.posted.single, sent(_at(Endpoints.supplierOrderResolve('a')), {'action': 'DELIVER', 'serial': '900123'}));

      final known = _server(waiting: [_sale('b', 'NEEDS_REVIEW', {'transactionId': '900124', 'responseMessage': other})]);
      await open(tester, known, const NojoomPage(key: ValueKey('known'), supplier: _x), session: _hq);
      expect(find.text('Reference for Masal: 900124'), findsOneWidget);
      await tap(tester, find.text('The number got it'));
      expect(byKey('asiacell-sale-number'), findsNothing);
      await tap(tester, yes);
      expect(known.posted.single, sent(_at(Endpoints.supplierOrderResolve('b')), {'action': 'DELIVER'}));
    });

    testWidgets('one that went through after the money went back is only marked as settled with the shop', (tester) async {
      final server = _server(waiting: [_sale('late', 'FAILED', {'lateSaleAt': '2026-12-27T10:05:00Z', 'transactionId': '900125'})]);
      await open(tester, server, _page, session: _hq);
      expect(find.text('Went through after the refund'), findsOneWidget);
      expect(find.text('The number got it'), findsNothing);
      await tap(tester, find.widgetWithText(OutlinedButton, 'Settled'));
      await confirm(tester);
      expect(server.posted.single, sent(_at(Endpoints.supplierOrderResolve('late')), {'action': 'SETTLED'}));
    });
  });

  testWidgets('while Masal is silent, HQ reads why in its own language', (tester) async {
    final silent = _server(status: _status({'downSince': '2026-12-27T12:00:00Z', 'okAt': '2026-12-27T11:59:00Z', 'lastError': 'No answer from Masal'}));
    await open(tester, silent, _page, session: _hq, lang: 'ar');
    expect(find.text('لم تجب ماسال'), findsOneWidget);
    expect(find.textContaining('No answer'), findsNothing);
  });

  testWidgets('why a sale did not go through is said in words; a code Masal does not document stays readable', (tester) async {
    const codes = [
      ('INSUFFICIENT_FUNDS', 'Our wallet at Masal did not cover it', 'لم تغطّها محفظتنا لدى ماسال'),
      ('PRICE_CHANGED', 'Its price at Masal has changed', 'تغيّر سعرها لدى ماسال'),
      ('BUNDLE_PAUSED', 'Masal does not offer it now', 'لا تعرضها ماسال الآن'),
      ('NOT_ELIGIBLE', 'Asiacell does not accept it for this number', 'لا تقبلها آسياسيل لهذا الرقم'),
      ('HTTP 403', 'Masal does not allow our account to sell', 'لا تسمح ماسال لحسابنا بالبيع'),
      ('SOMETHING_NEW', 'Masal answered with the code SOMETHING_NEW', 'أجابت ماسال بالرمز SOMETHING_NEW'),
    ];
    for (final lang in ['en', 'ar']) {
      await _open(tester, _server(recent: [for (final (code, _, _) in codes) _sale(code, 'FAILED', {'responseMessage': 'Masal: $code'})]), lang: lang);
      for (final (code, en, arT) in codes) {
        expect(find.text(lang == 'en' ? en : arT), findsOneWidget, reason: code);
      }
    }
  });

  group('the top-ups and bundles', () {
    List<String> part(WidgetTester tester, String key) => texts(tester, byKey('asiacell-part-$key'));

    testWidgets('stand in the parts the shops see; before Asiacell is opened there is nothing to switch', (tester) async {
      await _open(tester, _server(open: false), tab: 'companies');
      expect(part(tester, 'top-ups'), ['Top-ups', '2 items · No price for everyone: 1']);
      expect(part(tester, 'فري سوشيال'), ['سوشيال مجاني', '1 item · No price for everyone: 1'], reason: 'HQ\'s own name for the family');
      expect(part(tester, 'التجوال').first, 'التجوال');
      expect(find.byType(Switch), findsNothing);
      expect(byKey('asiacell-unpriced'), findsNothing);
      expect(texts(tester, byKey('asiacell-item-MA-TOPUP-5000')), ['تعبئة 5,000', 'Our cost 5,000 · Price 5,200']);
      final five = tester.getTopLeft(byKey('asiacell-item-MA-TOPUP-5000')).dy;
      expect(five, lessThan(tester.getTopLeft(byKey('asiacell-item-MA-TOPUP-10000')).dy), reason: 'by amount');
    });

    testWidgets('are opened under the company of their uploaded cards, however HQ spelled it', (tester) async {
      for (final (ours, found) in [('اسياسل', true), ('ASIACELL', true), ('آسيا سيل', true), ('Asia Sport', false)]) {
        final server = _server(open: false);
        server.data[Endpoints.companyReadAll] = (_) => [{'id': 'c1', 'name': 'Zain'}, {'id': 'c2', 'name': ours}];
        await _open(tester, server, tab: 'companies');
        await tap(tester, byKey('nojoom-company-open-asiacell'));
        await tap(tester, byKey('nojoom-open-confirm'));
        expect(server.posted.single.body, found ? containsPair('companyId', 'c2') : containsPair('newName', 'آسياسيل'), reason: ours);
      }
    });

    testWidgets('once open, says what has no price and leads to the prices', (tester) async {
      final server = _server();
      await _open(tester, server, tab: 'companies');
      expect(part(tester, 'top-ups'), ['Top-ups', 'On sale: 2 of 2 · No price for everyone: 1']);
      expect(texts(tester, byKey('asiacell-unpriced')).first, '3 items on sale have no price under «Prices for everyone». Only agents with their own price sell them.');
      await tap(tester, byKey('asiacell-see-prices'));
      expect(byKey('nojoom-prices-m1'), findsOneWidget, reason: 'the prices tab');
    });

    testWidgets('one switch takes an item off sale at once', (tester) async {
      final server = _server();
      await _open(tester, server, tab: 'companies');
      await tap(tester, byKey('asiacell-publish-MA-TOPUP-5000'));
      expect(server.posted.single, sent(_at(Endpoints.nojoomPublish), {'sku': 'MA-TOPUP-5000', 'published': false}));
      expect(tester.widget<Switch>(byKey('asiacell-publish-MA-TOPUP-5000')).value, isFalse);
      expect(part(tester, 'top-ups').last, 'On sale: 1 of 2 · No price for everyone: 1');
    });

    testWidgets('an item Asiacell stopped says so', (tester) async {
      await _open(tester, _server(), tab: 'companies');
      await tap(tester, byKey('asiacell-part-التجوال'));
      expect(texts(tester, byKey('asiacell-item-MA-ROAM')), ['التجوال 1 GB', 'Our cost 25,000', 'No price for everyone', 'Stopped by Asiacell']);
    });

    testWidgets('HQ names a family and moves it; only what changed is sent', (tester) async {
      final server = _server();
      await _open(tester, server, tab: 'companies');
      await tap(tester, byKey('asiacell-family-التجوال'));
      await tester.enterText(byKey('asiacell-family-name'), 'باقات السفر');
      await tap(tester, byKey('asiacell-family-save'));
      expect(server.posted.single, sent(Endpoints.masalGroups, {'key': 'التجوال', 'name': 'باقات السفر'}));

      await tap(tester, byKey('asiacell-family-فري سوشيال'));
      await tester.enterText(byKey('asiacell-family-name'), '');
      await tap(tester, byKey('asiacell-family-place'));
      await tap(tester, find.text('2').last);
      await tap(tester, byKey('asiacell-family-save'));
      expect(server.posted.last, sent(Endpoints.masalGroups, {'key': 'فري سوشيال', 'name': '', 'place': 2}),
          reason: 'an empty name goes back to Masal\'s');

      server.posted.clear();
      await tap(tester, byKey('asiacell-family-التجوال'));
      await tap(tester, byKey('asiacell-family-save'));
      expect(server.posted, isEmpty, reason: 'nothing was changed');
    });

    testWidgets('whoever may not change the catalog reads them and changes nothing', (tester) async {
      await _open(tester, _server(), tab: 'companies',
          session: () => FakeSession(on: false, topUps: true, only: {Capability.CREATE_TRANSACTIONS}));
      expect(tester.widgetList<Switch>(find.byType(Switch)).map((w) => w.onChanged), everyElement(isNull));
      expect(byKey('asiacell-family-التجوال'), findsNothing);
      expect(byKey('nojoom-sync-now'), findsNothing);
      expect(byKey('nojoom-company-close-asiacell'), findsNothing);
    });
  });

  group('prices', () {
    Finder field(String sku, [String gov = '']) => byKey('nojoom-price-$sku|$gov');
    Future<void> type(WidgetTester tester, Finder f, String text) async {
      await tester.ensureVisible(f);
      await tester.enterText(f, text);
      await tester.pumpAndSettle();
    }

    testWidgets('HQ\'s: one number for each item; one left empty is not sold', (tester) async {
      final server = _server();
      await _open(tester, server, tab: 'prices');
      await tap(tester, byKey('nojoom-prices-hq'));
      final sheet = find.byType(NojoomPricesEditor);
      Finder says(String text) => find.descendant(of: sheet, matching: find.text(text));
      expect(says('Without a price: 3'), findsOneWidget);
      expect(byKey('nojoom-prices-follow'), findsNothing, reason: 'there is no public price to follow: it would empty them all');
      expect(tester.widget<TextField>(field('MA-TOPUP-10000')).decoration?.helperText, 'Not sold');
      await type(tester, field('MA-TOPUP-10000'), '10350');
      expect(says('Without a price: 2'), findsOneWidget);
      expect(says('With a price: 2 of 2'), findsOneWidget);
      await tap(tester, byKey('nojoom-prices-save'));
      expect(server.posted.single, sent(_at(Endpoints.nojoomPrices), {
        'entityId': 'hq',
        'prices': [{'sku': 'MA-TOPUP-10000', 'governorate': null, 'value': 10350.0}],
      }));
    });

    testWidgets('a price under our cost says so before it is saved', (tester) async {
      await _open(tester, _server(), tab: 'prices');
      await tap(tester, byKey('nojoom-prices-hq'));
      await type(tester, field('MA-TOPUP-5000'), '4900');
      expect(find.text('HQ loses here'), findsOneWidget);
    });

    testWidgets('a main agent\'s: HQ\'s number until it has its own', (tester) async {
      final server = _server();
      await _open(tester, server, tab: 'prices');
      await tap(tester, byKey('nojoom-prices-m1'));
      expect(tester.widget<TextField>(field('MA-TOPUP-5000', '*')).decoration?.hintText, '5,200');
      await type(tester, field('MA-TOPUP-5000', '*'), '5250');
      expect(find.text('Own price: 1 of 2'), findsOneWidget);
      await tap(tester, byKey('nojoom-prices-save'));
      expect(server.posted.single, sent(_at(Endpoints.nojoomPrices), {
        'entityId': 'm1',
        'prices': [{'sku': 'MA-TOPUP-5000', 'governorate': '*', 'value': 5250.0}],
      }));
    });
  });

  testWidgets('a main agent is given an amount of Asiacell\'s, and nothing of Al-Rabiaa\'s moves', (tester) async {
    final server = _server();
    await _open(tester, server, tab: 'agents');
    expect(find.text('514,800 IQD'), findsWidgets);
    await tap(tester, byKey('nojoom-give-m1'));
    await tester.enterText(byKey('nojoom-amount'), '100000');
    await tap(tester, byKey('nojoom-amount-save'));
    expect(server.posted.single, sent('/api/masal/give', {'entityId': 'm1', 'amount': 100000.0}));
  });

  testWidgets('the accounts are Masal\'s: what the shops paid, what we paid them, and the difference', (tester) async {
    await _open(tester, _server(), tab: 'accounts');
    expect(texts(tester, byKey('nojoom-report')), containsAll(['5,200 IQD', '5,000 IQD', '200 IQD', 'Paid to Masal']));
    expect(find.textContaining('Monthly check'), findsNothing, reason: 'Al-Rabiaa\'s own');
  });

  group('a main agent\'s own page', () {
    FakeServer server({bool priced = true}) => FakeServer(data: {
          _at(Endpoints.nojoomMe): (_) => {
                'enabled': true, 'type': 'AGENT1',
                'agent': {'entityId': 'me', 'given': 520000, 'used': 5200, 'left': 514800, 'wholeWallet': false},
              },
          _at(Endpoints.nojoomMyPrices): (_) => [
                if (priced) ...[
                  {'sku': 'MA-TOPUP-5000', 'name': 'تعبئة 5,000', 'governorate': null, 'price': 5200, 'inStock': true, 'kind': 'recharge', 'group': null, 'amount': 5000},
                  {'sku': 'MA-ROAM', 'name': 'التجوال 1 GB', 'governorate': null, 'price': 26000, 'inStock': false, 'kind': 'bundle', 'group': 'التجوال', 'amount': 25000},
                ],
              ],
          Endpoints.masalGroups: (_) => _groups,
          _at(Endpoints.nojoomMyReport): (_) => {'type': 'AGENT1', 'cards': 0, 'paid': 0, 'lines': const [], 'accounts': const []},
        });
    const mine = NojoomMinePage(supplier: _x);

    testWidgets('what is left for its shops, and the price of each item in the parts they see', (tester) async {
      await open(tester, server(), mine, session: _mainAgent);
      expect(tester.widget<Text>(byKey('nojoom-mine-left')).data, '514,800 IQD');
      expect(texts(tester, byKey('nojoom-mine-MA-TOPUP-5000')), ['تعبئة 5,000', '5,200']);
      await tap(tester, byKey('asiacell-part-التجوال'));
      expect(texts(tester, byKey('nojoom-mine-MA-ROAM')), ['التجوال 1 GB', 'Stopped by Asiacell', '26,000']);
      expect(find.byType(TextField), findsNothing);
      for (final hqs in ['Difference', 'Our cost', 'Paid to Masal']) {
        expect(find.textContaining(hqs), findsNothing, reason: 'HQ\'s to know: $hqs');
      }
    });

    testWidgets('nothing priced or opened yet: it says that HQ has to', (tester) async {
      await open(tester, server(priced: false), mine, session: _mainAgent);
      expect(find.text('HQ has not opened Asiacell\'s top-ups for you yet.'), findsOneWidget);
    });

    testWidgets('its line on the inventory page', (tester) async {
      await open(tester, server(), const NojoomInventoryCard(supplier: _x), session: _mainAgent, lang: 'ar');
      expect(texts(tester, byKey('asiacell-inventory-card')).take(2), ['مخزون تعبئة آسياسيل', '514,800 د.ع']);
      await tap(tester, byKey('asiacell-inventory-card'));
      expect(find.text('at /agent1/asiacell'), findsOneWidget);
    });
  });

  // The words of Al-Rabiaa's pages are the start of these: one that was not said again for Asiacell would be wrong here.
  for (final lang in ['ar', 'en']) {
    testWidgets('no tab calls anything Al-Rabiaa\'s, a card, or something with governorates ($lang)', (tester) async {
      final wrong = RegExp('الرابعة|نجوم|بطاق|كارت|الكود|كل المحافظات|Rabiaa|Nojoom|Every governorate|\\b[Cc]ards?\\b|\\bcodes?\\b');
      final sales = [
        _sale('a', 'UNKNOWN'), _sale('b', 'NEEDS_REVIEW'),
        _sale('c', 'FAILED', {'lateSaleAt': '2026-12-27T10:05:00Z'}),
      ];
      for (final tab in ['overview', 'companies', 'prices', 'agents', 'accounts']) {
        await _open(
            tester,
            _server(
                waiting: sales,
                recent: [_sale('d', 'SUCCEEDED'), _sale('e', 'FAILED', {'responseMessage': 'Not sold by the supplier: INSUFFICIENT_BALANCE'})],
                status: _status({
                  'losses': 1, 'orders': {'UNKNOWN': 1, 'NEEDS_REVIEW': 1, 'LATE': 1}, 'walletLow': true, 'failedLastDay': 1,
                })),
            tab: tab,
            lang: lang);
        for (final w in _words(tester)) {
          expect(wrong.hasMatch(w), isFalse, reason: '$tab says «$w»');
        }
        if (tab == 'prices') {
          for (final who in ['hq', 'm1']) {
            await tap(tester, byKey('nojoom-prices-$who'));
            for (final w in _words(tester)) {
              expect(wrong.hasMatch(w), isFalse, reason: 'the prices of $who say «$w»');
            }
            await tap(tester, find.byIcon(Icons.close));
          }
        }
      }
    });
  }

  for (final (lang, width) in [('ar', 360.0), ('en', 360.0), ('ar', 1280.0), ('en', 1280.0)]) {
    testWidgets('every tab fits in $lang at $width', (tester) async {
      for (final tab in ['overview', 'companies', 'prices', 'agents', 'accounts']) {
        await _open(tester, _server(waiting: [_sale('a', 'UNKNOWN'), _sale('b', 'NEEDS_REVIEW')], recent: [_sale('d', 'SUCCEEDED')]),
            tab: tab, lang: lang, width: width);
        for (final p in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
          expect(p.didExceedMaxLines, isFalse, reason: '$tab: «${p.text.toPlainText()}» is cut');
        }
        expect(tester.takeException(), isNull, reason: tab);
      }
    });
  }

  testWidgets('switched off on the server, the page says so and asks nothing', (tester) async {
    final server = _server();
    await open(tester, server, _page, session: FakeSession.new);
    expect(find.text('Asiacell\'s top-ups are switched off on this server.'), findsOneWidget);
    expect(server.read, isEmpty);
  });
}
