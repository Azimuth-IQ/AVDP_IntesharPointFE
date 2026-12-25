import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_prices_view.dart';

import 'rabiaa_kit.dart';

/// PROD-133, the owner (25 Dec 2026): «the HQ sets the selling price for all levels … even main agents can't manage
/// sell prices for anyone, only HQ can manage integration prices». And of 24 Dec: «we set price for the 1 month card
/// for the main agent, then his children follow, or sub agent then his children follow». So HQ's prices are per agent
/// first, and a card has two: what the main agent pays HQ, and what the shops pay.
const _month = 'NJ-1M';

/// One side of a row: [own] typed for this governorate, [all] for every governorate, else [follows].
Map<String, dynamic> _side(double follows, {double? own, double? all, String? from}) =>
    {'own': own, 'ownAll': all, 'inherited': follows, 'from': from, 'now': own ?? all ?? follows};

Map<String, dynamic> _row(String gov, double public, double vendor, {Map<String, dynamic>? cost, Map<String, dynamic>? price}) => {
      'sku': _month, 'name': 'شهر واحد', 'company': 'نجوم الرابعة', 'governorate': gov,
      'publicPrice': public, 'vendorPrice': vendor,
      'cost': cost ?? _side(public), 'price': price ?? _side(public),
      'costBelowVendor': false, 'priceBelowCost': false, 'published': true, 'inStock': true,
    };

/// Nothing typed: Baghdad sells at 25,000 and costs us 21,500; Basra 20,000 and 16,500.
final _plain = [_row('BAGHDAD', 25000, 21500), _row('BASRA', 20000, 16500)];

final _accounts = [
  {'entityId': 'm1', 'name': 'وكيل الكرادة', 'type': 'AGENT1', 'parentId': 'hq', 'own': [
    {'sku': _month, 'name': 'شهر واحد', 'governorate': null, 'cost': 23000, 'price': 24000},
  ]},
  {'entityId': 'm2', 'name': 'وكيل البصرة', 'type': 'AGENT1', 'parentId': 'hq', 'own': const []},
  {'entityId': 's1', 'name': 'وكيل العرصات', 'type': 'AGENT2', 'parentId': 'm1', 'own': const []},
  {'entityId': 's2', 'name': 'وكيل الجادرية', 'type': 'AGENT2', 'parentId': 'm1', 'own': [
    {'sku': _month, 'name': 'شهر واحد', 'governorate': 'BAGHDAD', 'cost': null, 'price': 24500},
  ]},
];

/// [pages]: the rows of an account ('' = HQ's). [saved]: what the server answers a change with (else the same page).
FakeServer _server(Map<String, List<Map<String, dynamic>>> pages,
    {List<Map<String, dynamic>> losses = const [], List<Map<String, dynamic>>? saved}) {
  Map<String, dynamic> page(String id, [List<Map<String, dynamic>>? rows]) {
    final r = rows ?? pages[id] ?? const [];
    bool typed(Object? side) => (side as Map)['own'] != null || side['ownAll'] != null;
    return {
      'entityId': id.isEmpty ? 'hq' : id,
      'entityType': id.isEmpty ? 'INTESHAR' : id.startsWith('m') ? 'AGENT1' : 'AGENT2',
      'follows': !r.any((x) => typed(x['cost']) || typed(x['price'])),
      'rows': r,
    };
  }

  String of(Object? id) => id == 'hq' ? '' : id as String;
  return FakeServer(data: {
    Endpoints.nojoomPrices: (p) => page(p['entityId'] as String? ?? ''),
    Endpoints.nojoomPriceAccounts: (_) => _accounts,
    Endpoints.nojoomPriceLosses: (_) => losses,
  }, answer: {
    Endpoints.nojoomPrices: (b) => page(of(b['entityId']), saved),
    Endpoints.nojoomPricesSync: (b) => page(of(b['entityId'])),
  });
}

Finder _agent(String id) => byKey('nojoom-prices-$id');

/// The field of what is paid to HQ (`cost`) or by shops (`price`) in [gov]; `*` = everywhere.
Finder _field(String gov, String side) => byKey('nojoom-price-$_month|$gov|$side');

Future<void> _type(WidgetTester tester, Finder field, String text) async {
  await tester.ensureVisible(field);
  await tester.enterText(field, text);
  await tester.pumpAndSettle();
}

Future<void> _save(WidgetTester tester) => tap(tester, byKey('nojoom-prices-save'));

void main() {
  setUpAll(loadAppFonts);
  const view = NojoomPricesView();

  Future<FakeServer> show(WidgetTester tester, FakeServer server, {String lang = 'ar', double width = 360, FakeSession Function()? session}) async {
    await open(tester, server, view, lang: lang, width: width, height: 1400, session: session);
    return server;
  }

  testWidgets('the agents: the prices each one has, or whose it follows; sub-agents under their main agent', (tester) async {
    await show(tester, _server({'': _plain}));
    expect(find.descendant(of: _agent('m1'), matching: find.text('شهر واحد: الوكيل يدفع للإدارة 23,000 · المتجر يدفع 24,000')), findsOneWidget);
    expect(find.descendant(of: _agent('m2'), matching: find.text('وكيل رئيسي · يتبع الأسعار للجميع')), findsOneWidget);
    expect(_agent('s1'), findsNothing, reason: 'closed until asked for');

    await tap(tester, byKey('nojoom-prices-subs-m1'));
    expect(find.descendant(of: _agent('s1'), matching: find.text('وكيل فرعي · يتبع وكيل الكرادة')), findsOneWidget);
    expect(find.descendant(of: _agent('s2'), matching: find.text('شهر واحد · بغداد: المتجر يدفع 24,500')), findsOneWidget);
  });

  testWidgets('a search finds a sub-agent and opens its main agent', (tester) async {
    await show(tester, _server({'': _plain}));
    await _type(tester, find.byType(TextField).first, 'العرصات');
    expect(_agent('s1'), findsOneWidget);
    expect(_agent('m1'), findsOneWidget);
    expect(_agent('s2'), findsNothing);
    expect(_agent('m2'), findsNothing);
  });

  testWidgets('a main agent: two numbers typed once for the card everywhere, their effect shown before saving', (tester) async {
    final server = await show(tester, _server({'': _plain, 'm2': _plain},
        saved: [{..._row('BAGHDAD', 25000, 21500, cost: _side(25000, all: 21000)), 'costBelowVendor': true}]));
    await tap(tester, _agent('m2'));
    expect(_field('*', 'cost'), findsOneWidget);
    expect(_field('*', 'price'), findsOneWidget);
    expect(_field('BAGHDAD', 'price'), findsNothing, reason: 'no field per governorate unless asked for');
    expect(find.text('الإدارة تخسر هنا'), findsNothing);

    await _type(tester, _field('*', 'cost'), '21000');
    expect(find.text('الإدارة تخسر هنا'), findsOneWidget, reason: 'Baghdad costs HQ 21,500');
    expect(find.text('الوكيل يخسر هنا'), findsOneWidget, reason: 'Basra\'s shops still pay 20,000');
    await _type(tester, _field('*', 'price'), '24000');
    expect(find.text('الوكيل يخسر هنا'), findsNothing);
    expect(find.text('أعلى من السعر العام'), findsOneWidget, reason: 'Basra\'s public price is 20,000');

    await _save(tester);
    expect(server.posted.single.path, Endpoints.nojoomPrices);
    expect(server.posted.single.body, {
      'entityId': 'm2',
      'prices': [
        {'sku': _month, 'governorate': '*', 'side': 'COST', 'value': 21000.0},
        {'sku': _month, 'governorate': '*', 'side': 'PRICE', 'value': 24000.0},
      ],
    });
    expect(find.textContaining('حُفظت، لكن 1 من الأسعار خاسرة'), findsOneWidget, reason: 'the warning shows over the sheet');
  });

  testWidgets('a governorate can still have its own price, and an agent that has one opens on it', (tester) async {
    final all = _side(25000, all: 23000);
    final server = await show(tester, _server({
      '': _plain,
      'm1': [_row('BAGHDAD', 25000, 21500, price: all), _row('BASRA', 20000, 16500, price: all)],
      's2': [
        _row('BAGHDAD', 25000, 21500, price: _side(23000, own: 24500, from: 'وكيل الكرادة')),
        _row('BASRA', 20000, 16500, price: _side(23000, from: 'وكيل الكرادة')),
      ],
    }));
    await tap(tester, _agent('m1'));
    await tap(tester, byKey('nojoom-price-split-$_month'));
    await _type(tester, _field('BASRA', 'price'), '19000');
    await _save(tester);
    expect(server.posted.single.body['prices'], [
      {'sku': _month, 'governorate': 'BASRA', 'side': 'PRICE', 'value': 19000.0},
    ]);
    await tap(tester, find.byIcon(Icons.close));

    await tap(tester, byKey('nojoom-prices-subs-m1'));
    await tap(tester, _agent('s2'));
    expect(tester.widget<TextField>(_field('BAGHDAD', 'price')).controller!.text, '24,500');
    expect(_field('BASRA', 'price'), findsOneWidget);
  });

  testWidgets('a sub-agent has one number, what its shops pay; the main agent\'s cost still tells who loses', (tester) async {
    final server = await show(tester, _server({
      '': _plain,
      's1': [_row('BAGHDAD', 25000, 21500, cost: _side(23000, from: 'وكيل الكرادة'), price: _side(24000, from: 'وكيل الكرادة'))],
    }));
    await tap(tester, byKey('nojoom-prices-subs-m1'));
    await tap(tester, _agent('s1'));
    expect(_field('*', 'cost'), findsNothing);
    await _type(tester, _field('*', 'price'), '22000');
    expect(find.text('الوكيل يخسر هنا'), findsOneWidget, reason: 'its main agent pays HQ 23,000');
    await _save(tester);
    expect(server.posted.single.body['prices'], [
      {'sku': _month, 'governorate': '*', 'side': 'PRICE', 'value': 22000.0},
    ]);
  });

  testWidgets('an agent of one governorate has one field, and saving moves an old per-governorate price into it', (tester) async {
    final server = await show(tester, _server({'': _plain, 'm2': [_row('BASRA', 20000, 16500, price: _side(20000, own: 19500))]}));
    await tap(tester, _agent('m2'));
    expect(tester.widget<TextField>(_field('*', 'price')).controller!.text, '19,500');
    expect(byKey('nojoom-price-split-$_month'), findsNothing);
    await _type(tester, _field('*', 'price'), '');
    await _save(tester);
    expect(server.posted.single.body['prices'], [
      {'sku': _month, 'governorate': '*', 'side': 'PRICE', 'value': null},
      {'sku': _month, 'governorate': 'BASRA', 'side': 'PRICE', 'value': null},
    ], reason: 'empty = follows the level above again');
  });

  testWidgets('HQ\'s numbers for everyone are per governorate, as Al-Rabiaa prices its cards', (tester) async {
    final server = await show(tester, _server({'': _plain}));
    await tap(tester, byKey('nojoom-prices-hq'));
    expect(_field('*', 'cost'), findsNothing);
    await _type(tester, _field('BAGHDAD', 'cost'), '23000');
    await _save(tester);
    expect(server.posted.single.body, {
      'entityId': 'hq',
      'prices': [
        {'sku': _month, 'governorate': 'BAGHDAD', 'side': 'COST', 'value': 23000.0},
      ],
    });
    expect(find.text('تم حفظ الأسعار'), findsOneWidget);
  });

  testWidgets('nothing changed sends nothing; «follow» asks first, then clears the agent', (tester) async {
    final server = await show(tester, _server({'': _plain, 'm1': [_row('BAGHDAD', 25000, 21500, price: _side(25000, all: 23000))]}));
    await tap(tester, _agent('m1'));
    await _save(tester);
    expect(server.posted, isEmpty);
    await tap(tester, byKey('nojoom-prices-follow'));
    expect(server.posted, isEmpty, reason: 'asks first');
    await confirm(tester);
    expect(server.posted.single, sent(Endpoints.nojoomPricesSync, {'entityId': 'm1'}));
  });

  testWidgets('prices that lose money stand on top, and open where they are set', (tester) async {
    await show(tester, _server({'': _plain, 'm2': _plain}, losses: [
      {'kind': 'COST_BELOW_VENDOR', 'sku': _month, 'name': 'شهر واحد', 'governorate': 'BAGHDAD', 'entityId': 'm2', 'entityName': 'وكيل البصرة', 'pays': 21000, 'costs': 21500},
      {'kind': 'PRICE_BELOW_COST', 'sku': _month, 'name': 'شهر واحد', 'governorate': 'BASRA', 'entityId': null, 'pays': 19000, 'costs': 20000},
    ]));
    final losses = byKey('nojoom-losses');
    expect(texts(tester, losses), containsAllInOrder([
      'شهر واحد · بغداد', 'وكيل البصرة: يدفع للإدارة 21,000، والإدارة تدفع للرابعة 21,500',
      'شهر واحد · البصرة', 'الجميع: يدفع المتجر 19,000، ويدفع الوكيل للإدارة 20,000',
    ]));
    await tap(tester, find.descendant(of: losses, matching: find.text('شهر واحد · بغداد')));
    expect(find.text('الأسعار · وكيل البصرة'), findsOneWidget);
  });

  testWidgets('without the prices section HQ\'s user reads them and cannot type', (tester) async {
    await show(tester, _server({'': _plain, 'm2': _plain}), session: () => FakeSession(only: {Capability.CREATE_TRANSACTIONS}));
    await tap(tester, _agent('m2'));
    expect(tester.widget<TextField>(_field('*', 'price')).enabled, isFalse);
    expect(byKey('nojoom-prices-save'), findsNothing);
    expect(byKey('nojoom-price-split-$_month'), findsNothing);
  });

  for (final (lang, width) in [('ar', 360.0), ('en', 360.0), ('ar', 1280.0), ('en', 1280.0)]) {
    testWidgets('fits in $lang at $width, the list and an agent\'s prices per governorate', (tester) async {
      final losing = [
        _row('BAGHDAD', 25000, 21500, cost: _side(25000, own: 21000), price: _side(25000, own: 1234567)),
        _row('BASRA', 20000, 16500, cost: _side(20000, all: 23000), price: _side(20000, all: 19000)),
      ];
      await show(tester, _server({'': _plain, 'm1': losing}, losses: [
        {'kind': 'PRICE_BELOW_COST', 'sku': _month, 'name': 'Nojoom Alrabiaa 1 Month', 'governorate': 'SALAHADDIN', 'entityId': 'm1', 'entityName': 'شركة الانتشار للتجارة العامة', 'pays': 19000, 'costs': 23000},
      ]), lang: lang, width: width);
      await tap(tester, byKey('nojoom-prices-subs-m1'));
      expect(tester.takeException(), isNull);
      await tap(tester, _agent('m1'));
      expect(_field('BAGHDAD', 'cost'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
