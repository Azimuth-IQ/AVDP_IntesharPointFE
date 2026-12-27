import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_prices_editor.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_prices_view.dart';

import 'rabiaa_kit.dart';

/// PROD-133, the owner (25 Dec 2026): «the HQ sets the selling price for all levels … even main agents can't manage
/// sell prices for anyone, only HQ can manage integration prices». And of 24 Dec: «we set price for the 1 month card
/// for the main agent, then his children follow, or sub agent then his children follow». So HQ's prices are per agent
/// first. And of 26 Dec: «the main agents price and the shop price will always be the same»: a card has one price.
const _month = 'NJ-1M';

/// A card's price: [own] typed for this governorate, [all] for every governorate, else it [follows].
Map<String, dynamic> _price(double follows, {double? own, double? all, String? from}) =>
    {'own': own, 'ownAll': all, 'inherited': follows, 'from': from, 'now': own ?? all ?? follows};

Map<String, dynamic> _row(String gov, double public, double vendor, {Map<String, dynamic>? price}) {
  final p = price ?? _price(public);
  return {
    'sku': _month, 'name': 'شهر واحد', 'company': 'نجوم الرابعة', 'governorate': gov,
    'publicPrice': public, 'vendorPrice': vendor, 'price': p,
    'belowCost': (p['now'] as double) < vendor, 'published': true, 'inStock': true,
  };
}

/// Nothing typed: Baghdad sells at 25,000 and costs us 21,500; Basra 20,000 and 16,500.
final _plain = [_row('BAGHDAD', 25000, 21500), _row('BASRA', 20000, 16500)];

final _accounts = [
  {'entityId': 'm1', 'name': 'وكيل الكرادة', 'type': 'AGENT1', 'parentId': 'hq', 'own': [
    {'sku': _month, 'name': 'شهر واحد', 'governorate': null, 'price': 24000},
  ]},
  {'entityId': 'm2', 'name': 'وكيل البصرة', 'type': 'AGENT1', 'parentId': 'hq', 'own': const []},
  {'entityId': 's1', 'name': 'وكيل العرصات', 'type': 'AGENT2', 'parentId': 'm1', 'own': const []},
  {'entityId': 's2', 'name': 'وكيل الجادرية', 'type': 'AGENT2', 'parentId': 'm1', 'own': [
    {'sku': _month, 'name': 'شهر واحد', 'governorate': 'BAGHDAD', 'price': 24500},
  ]},
];

/// [pages]: the rows of an account ('' = HQ's). [saved]: what the server answers a change with (else the same page).
FakeServer _server(Map<String, List<Map<String, dynamic>>> pages,
    {List<Map<String, dynamic>> losses = const [], List<Map<String, dynamic>>? saved}) {
  Map<String, dynamic> page(String id, [List<Map<String, dynamic>>? rows]) {
    final r = rows ?? pages[id] ?? const [];
    bool typed(Object? price) => (price as Map)['own'] != null || price['ownAll'] != null;
    return {
      'entityId': id.isEmpty ? 'hq' : id,
      'entityType': id.isEmpty ? 'INTESHAR' : id.startsWith('m') ? 'AGENT1' : 'AGENT2',
      'follows': !r.any((x) => typed(x['price'])),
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

/// The price's field in [gov]; `*` = everywhere.
Finder _field(String gov) => byKey('nojoom-price-$_month|$gov');

Future<void> _type(WidgetTester tester, Finder field, String text) async {
  await tester.ensureVisible(field);
  await tester.enterText(field, text);
  await tester.pumpAndSettle();
}

Future<void> _save(WidgetTester tester) => tap(tester, byKey('nojoom-prices-save'));

void main() {
  setUpAll(loadAppFonts);
  const view = NojoomPricesView(supplier: Supplier.rabiaa);

  Future<FakeServer> show(WidgetTester tester, FakeServer server, {String lang = 'ar', double width = 360, FakeSession Function()? session}) async {
    await open(tester, server, view, lang: lang, width: width, height: 1400, session: session);
    return server;
  }

  testWidgets('the agents: the price each one has, or whose it follows; sub-agents under their main agent', (tester) async {
    await show(tester, _server({'': _plain}));
    expect(texts(tester, _agent('m1')), containsAllInOrder(['وكيل الكرادة', 'وكيل رئيسي', 'شهر واحد', '24,000']));
    expect(find.descendant(of: _agent('m2'), matching: find.text('وكيل رئيسي · يتبع الأسعار للجميع')), findsOneWidget);
    expect(_agent('s1'), findsNothing, reason: 'closed until asked for');

    await tap(tester, byKey('nojoom-prices-subs-m1'));
    expect(find.descendant(of: _agent('s1'), matching: find.text('وكيل فرعي · يتبع وكيل الكرادة')), findsOneWidget);
    expect(texts(tester, _agent('s2')), containsAllInOrder(['شهر واحد · بغداد', '24,500']));
  });

  testWidgets('a search finds a sub-agent and opens its main agent', (tester) async {
    await show(tester, _server({'': _plain}));
    await _type(tester, find.byType(TextField).first, 'العرصات');
    expect(_agent('s1'), findsOneWidget);
    expect(_agent('m1'), findsOneWidget);
    expect(_agent('s2'), findsNothing);
    expect(_agent('m2'), findsNothing);
  });

  testWidgets('a main agent: one number typed once for the card everywhere, its effect shown before saving', (tester) async {
    final server = await show(tester, _server({'': _plain, 'm2': _plain},
        saved: [_row('BAGHDAD', 25000, 21500, price: _price(25000, all: 21000)), _row('BASRA', 20000, 16500, price: _price(20000, all: 21000))]));
    await tap(tester, _agent('m2'));
    expect(_field('*'), findsOneWidget);
    expect(find.descendant(of: find.byType(NojoomPricesEditor), matching: find.byType(TextField)), findsOneWidget,
        reason: 'one price, and no field per governorate unless asked for');
    expect(find.textContaining('وهو نفسه ما يُخصم من مبلغه'), findsOneWidget);
    expect(find.text('الإدارة تخسر هنا'), findsNothing);

    await _type(tester, _field('*'), '21000');
    expect(find.text('الإدارة تخسر هنا'), findsOneWidget, reason: 'Baghdad costs HQ 21,500');
    expect(find.text('أعلى من السعر العام'), findsOneWidget, reason: 'Basra\'s public price is 20,000');

    await _save(tester);
    expect(server.posted.single, sent(Endpoints.nojoomPrices, {
      'entityId': 'm2',
      'prices': [
        {'sku': _month, 'governorate': '*', 'value': 21000.0},
      ],
    }));
    expect(find.textContaining('حُفظت، لكن 1 من الأسعار خاسرة'), findsOneWidget, reason: 'the warning shows over the sheet');
  });

  testWidgets('a governorate can still have its own price, and an agent that has one opens on it', (tester) async {
    final all = _price(25000, all: 23000);
    final server = await show(tester, _server({
      '': _plain,
      'm1': [_row('BAGHDAD', 25000, 21500, price: all), _row('BASRA', 20000, 16500, price: all)],
      's2': [
        _row('BAGHDAD', 25000, 21500, price: _price(23000, own: 24500, from: 'وكيل الكرادة')),
        _row('BASRA', 20000, 16500, price: _price(23000, from: 'وكيل الكرادة')),
      ],
    }));
    await tap(tester, _agent('m1'));
    await tap(tester, byKey('nojoom-price-split-$_month'));
    await _type(tester, _field('BASRA'), '19000');
    await _save(tester);
    expect(server.posted.single.body['prices'], [
      {'sku': _month, 'governorate': 'BASRA', 'value': 19000.0},
    ]);
    await tap(tester, find.byIcon(Icons.close));

    await tap(tester, byKey('nojoom-prices-subs-m1'));
    await tap(tester, _agent('s2'));
    expect(tester.widget<TextField>(_field('BAGHDAD')).controller!.text, '24,500');
    expect(_field('BASRA'), findsOneWidget);
  });

  testWidgets('a sub-agent\'s price is held against what the card costs HQ, not against its main agent\'s', (tester) async {
    final server = await show(tester, _server({
      '': _plain,
      's1': [_row('BAGHDAD', 25000, 21500, price: _price(24000, from: 'وكيل الكرادة'))],
    }));
    await tap(tester, byKey('nojoom-prices-subs-m1'));
    await tap(tester, _agent('s1'));
    expect(find.textContaining('ما يُخصم من مبلغ وكيله الرئيسي'), findsOneWidget);
    await _type(tester, _field('*'), '22000');
    expect(find.byIcon(Icons.warning_amber_rounded), findsNothing, reason: 'under its main agent\'s 24,000, over the cost');
    await _type(tester, _field('*'), '21000');
    expect(find.text('الإدارة تخسر هنا'), findsOneWidget);
    await _save(tester);
    expect(server.posted.single.body['prices'], [
      {'sku': _month, 'governorate': '*', 'value': 21000.0},
    ]);
  });

  testWidgets('an agent of one governorate has one field, and saving moves an old per-governorate price into it', (tester) async {
    final server = await show(tester, _server({'': _plain, 'm2': [_row('BASRA', 20000, 16500, price: _price(20000, own: 19500))]}));
    await tap(tester, _agent('m2'));
    expect(tester.widget<TextField>(_field('*')).controller!.text, '19,500');
    expect(byKey('nojoom-price-split-$_month'), findsNothing);
    await _type(tester, _field('*'), '');
    await _save(tester);
    expect(server.posted.single.body['prices'], [
      {'sku': _month, 'governorate': '*', 'value': null},
      {'sku': _month, 'governorate': 'BASRA', 'value': null},
    ], reason: 'empty = follows the level above again');
  });

  testWidgets('HQ\'s numbers for everyone are per governorate, as Al-Rabiaa prices its cards', (tester) async {
    final server = await show(tester, _server({'': _plain}));
    await tap(tester, byKey('nojoom-prices-hq'));
    expect(_field('*'), findsNothing);
    await _type(tester, _field('BAGHDAD'), '23000');
    await _save(tester);
    expect(server.posted.single.body, {
      'entityId': 'hq',
      'prices': [
        {'sku': _month, 'governorate': 'BAGHDAD', 'value': 23000.0},
      ],
    });
    expect(find.text('تم حفظ الأسعار'), findsOneWidget);
  });

  testWidgets('nothing changed sends nothing; «follow» asks first, then clears the agent', (tester) async {
    final server = await show(tester, _server({'': _plain, 'm1': [_row('BAGHDAD', 25000, 21500, price: _price(25000, all: 23000))]}));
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
      {'sku': _month, 'name': 'شهر واحد', 'governorate': 'BAGHDAD', 'entityId': 'm2', 'entityName': 'وكيل البصرة', 'price': 21000, 'cost': 21500},
      {'sku': _month, 'name': 'شهر واحد', 'governorate': 'BASRA', 'entityId': null, 'price': 16000, 'cost': 16500},
    ]));
    final losses = byKey('nojoom-losses');
    expect(texts(tester, losses), containsAllInOrder([
      'شهر واحد · بغداد', 'وكيل البصرة: السعر 21,000، وكلفتنا 21,500',
      'شهر واحد · البصرة', 'الجميع: السعر 16,000، وكلفتنا 16,500',
    ]));
    await tap(tester, find.descendant(of: losses, matching: find.text('شهر واحد · بغداد')));
    expect(find.text('الأسعار · وكيل البصرة'), findsOneWidget);
  });

  testWidgets('without the prices section HQ\'s user reads them and cannot type', (tester) async {
    await show(tester, _server({'': _plain, 'm2': _plain}), session: () => FakeSession(only: {Capability.CREATE_TRANSACTIONS}));
    await tap(tester, _agent('m2'));
    expect(tester.widget<TextField>(_field('*')).enabled, isFalse);
    expect(byKey('nojoom-prices-save'), findsNothing);
    expect(byKey('nojoom-price-split-$_month'), findsNothing);
  });

  for (final (lang, width) in [('ar', 360.0), ('en', 360.0), ('ar', 1280.0), ('en', 1280.0)]) {
    testWidgets('fits in $lang at $width, the list and an agent\'s prices per governorate', (tester) async {
      final losing = [
        _row('BAGHDAD', 25000, 21500, price: _price(25000, own: 1234567, all: 16000)),
        _row('BASRA', 20000, 16500, price: _price(20000, all: 16000)),
      ];
      await show(tester, _server({'': _plain, 'm1': losing}, losses: [
        {'sku': _month, 'name': 'Nojoom Alrabiaa 1 Month', 'governorate': 'SALAHADDIN', 'entityId': 'm1', 'entityName': 'شركة الانتشار للتجارة العامة', 'price': 16000, 'cost': 16500},
      ]), lang: lang, width: width);
      await tap(tester, byKey('nojoom-prices-subs-m1'));
      expect(tester.takeException(), isNull);
      await tap(tester, _agent('m1'));
      expect(_field('BAGHDAD'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsNWidgets(2), reason: 'far over the public price, and under the cost');
      expect(tester.takeException(), isNull);
    });
  }
}
