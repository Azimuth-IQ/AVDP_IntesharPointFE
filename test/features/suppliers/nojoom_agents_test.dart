import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_agents_view.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_report_view.dart';

import 'rabiaa_kit.dart';

/// PROD-133, the owner (25 Dec 2026): «main agents get their balance from HQ which is equal to uploading vouchers».
/// HQ gives each main agent an amount of its wallet, takes back what is not used, or lets it sell from all of it.
Map<String, dynamic> _agent(String id, String name, {double given = 0, double used = 0, bool whole = false, double handDown = 0}) => {
      'entityId': id, 'name': name, 'governorates': ['BAGHDAD', 'BASRA'],
      'amount': {'entityId': id, 'given': given, 'used': used, 'left': given - used, 'wholeWallet': whole},
      'handDown': handDown,
    };

/// A server that keeps what each agent has, as ours does: giving is refused over what is left of the wallet.
class _Wallet {
  _Wallet({this.worth = 483500, this.unreadable = false});
  final double worth;
  final bool unreadable;
  final given = <String, double>{'m1': 100000, 'm2': 0};
  final whole = <String>{};

  /// No moves in the period that is asked for.
  bool quiet = false;
  double get left => unreadable ? 0 : worth - given.values.fold<double>(0, (a, b) => a + b) + 23000;

  Map<String, dynamic> _row(String id) =>
      _agent(id, id == 'm1' ? 'الانتشار' : 'تجريبي', given: given[id]!, used: id == 'm1' ? 23000 : 0, whole: whole.contains(id), handDown: 642903323);

  late final server = FakeServer(data: {
    Endpoints.nojoomMe: (_) => {
          'enabled': true,
          'type': 'INTESHAR',
          'hq': {'typed': !unreadable, 'typedLeft': worth, 'walletType': 'limited', 'walletUnreadable': unreadable, 'worth': worth, 'canGive': left},
        },
    Endpoints.nojoomAgents: (_) => [_row('m1'), _row('m2')],
    Endpoints.nojoomMoves: (_) => quiet
        ? const []
        : [
            {'id': '7', 'type': 'SOMETHING_NEW', 'byPhone': '0770', 'at': '2026-12-26T18:15:00Z'},
            {'id': '6', 'type': 'USE_SUPPLIER', 'leftAfter': 483500, 'byPhone': '0770', 'at': '2026-12-26T18:10:00Z'},
            {'id': '5', 'type': 'WALLET_OFF', 'amount': 1000000, 'leftAfter': 9000000, 'byPhone': '0770', 'at': '2026-12-26T18:05:00Z'},
            {'id': '4', 'type': 'WALLET_ADD', 'amount': 10000000, 'leftAfter': 10000000, 'byPhone': '0770', 'at': '2026-12-26T18:00:00Z'},
            {'id': '3', 'type': 'WHOLE_ON', 'agentId': 'm2', 'agentName': 'تجريبي', 'byPhone': '0770', 'at': '2026-12-25T18:10:00Z'},
            {'id': '2', 'type': 'TAKE_BACK', 'agentId': 'm1', 'agentName': 'الانتشار', 'amount': 5000, 'leftAfter': 77000, 'byPhone': '0770', 'at': '2026-12-25T18:05:00Z'},
            {'id': '1', 'type': 'GIVE', 'agentId': 'm1', 'agentName': 'الانتشار', 'amount': 100000, 'leftAfter': 100000, 'byPhone': '0770', 'at': '2026-12-25T18:00:00Z'},
          ],
  }, answer: {
    Endpoints.nojoomGive: (b) {
      final amount = b['amount'] as double;
      if (amount > left) throw ApiException('HQ can give at most ${left.round()} more from the wallet', 402);
      given.update(b['entityId'] as String, (v) => v + amount);
      return _row(b['entityId'] as String)['amount'];
    },
    Endpoints.nojoomTakeBack: (b) {
      given.update(b['entityId'] as String, (v) => v - (b['amount'] as double));
      return _row(b['entityId'] as String)['amount'];
    },
    Endpoints.nojoomWhole: (b) {
      final id = b['entityId'] as String;
      b['on'] == true ? whole.add(id) : whole.remove(id);
      return _row(id)['amount'];
    },
  });
}

void main() {
  setUpAll(loadAppFonts);
  const page = NojoomAgentsView(supplier: Supplier.rabiaa);

  /// Types [amount] in the amount box and says yes; the dots are the app's own.
  Future<void> amount(WidgetTester tester, String amount) async {
    await tester.enterText(byKey('nojoom-amount'), amount);
    await tap(tester, byKey('nojoom-amount-save'));
  }

  String canGive(WidgetTester tester) => tester.widget<Text>(byKey('nojoom-can-give')).data!;
  String left(WidgetTester tester, String id) => texts(tester, byKey('nojoom-left-$id')).last;

  testWidgets('HQ gives a main agent an amount: its inventory grows by it, the wallet has that much less to give', (tester) async {
    final wallet = _Wallet();
    await open(tester, wallet.server, page);
    expect((canGive(tester), left(tester, 'm2')), ('406,500 IQD', '0 IQD'));

    await tap(tester, byKey('nojoom-give-m2'));
    expect(find.textContaining('Up to 406,500 IQD'), findsOneWidget);
    await amount(tester, '50000');
    expect(wallet.server.posted.single, sent(Endpoints.nojoomGive, {'entityId': 'm2', 'amount': 50000.0}));
    expect(find.text('50,000 IQD given to تجريبي'), findsOneWidget);
    expect((canGive(tester), left(tester, 'm2')), ('356,500 IQD', '50,000 IQD'));
  });

  testWidgets('more than the wallet has left is refused, and the reason is shown', (tester) async {
    final wallet = _Wallet();
    await open(tester, wallet.server, page);
    await tap(tester, byKey('nojoom-give-m2'));
    await amount(tester, '500000');
    expect(find.textContaining('HQ can give at most 406500'), findsOneWidget);
    expect(left(tester, 'm2'), '0 IQD');
  });

  testWidgets('an empty or zero amount sends nothing', (tester) async {
    final wallet = _Wallet();
    await open(tester, wallet.server, page);
    await tap(tester, byKey('nojoom-give-m2'));
    await amount(tester, '');
    await amount(tester, '0');
    expect(byKey('nojoom-amount'), findsOneWidget, reason: 'the box waits for an amount');
    await tap(tester, find.text('Cancel'));
    expect(wallet.server.posted, isEmpty);
  });

  testWidgets('what is not used comes back; nothing to take back = no button', (tester) async {
    final wallet = _Wallet();
    await open(tester, wallet.server, page);
    expect(tester.widget<OutlinedButton>(byKey('nojoom-take-back-m2')).onPressed, isNull);
    await tap(tester, byKey('nojoom-take-back-m1'));
    expect(tester.widget<TextField>(byKey('nojoom-amount')).controller!.text, '77,000', reason: 'all of it, unless HQ types less');
    await tap(tester, byKey('nojoom-amount-save'));
    expect(wallet.server.posted.single, sent(Endpoints.nojoomTakeBack, {'entityId': 'm1', 'amount': 77000.0}));
    expect(left(tester, 'm1'), '0 IQD');
  });

  testWidgets('selling from the whole wallet is off until HQ turns it on, and both ways ask first', (tester) async {
    final wallet = _Wallet();
    await open(tester, wallet.server, page);
    SwitchListTile whole() => tester.widget(byKey('nojoom-whole-m1'));
    expect(whole().value, isFalse);
    await tap(tester, byKey('nojoom-whole-m1'));
    expect(find.text('Let الانتشار sell from the whole wallet?'), findsOneWidget);
    expect(wallet.server.posted, isEmpty);
    await confirm(tester);
    expect(wallet.server.posted.single, sent(Endpoints.nojoomWhole, {'entityId': 'm1', 'on': true}));
    expect(whole().value, isTrue);

    await tap(tester, byKey('nojoom-whole-m1'));
    await confirm(tester);
    expect(wallet.server.posted.last.body, {'entityId': 'm1', 'on': false});
  });

  testWidgets('while the wallet cannot be read nothing is given, and the page says why', (tester) async {
    await open(tester, _Wallet(unreadable: true).server, page);
    expect(byKey('nojoom-not-answering'), findsOneWidget);
    expect(tester.widget<FilledButton>(byKey('nojoom-give-m1')).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(byKey('nojoom-take-back-m1')).onPressed, isNotNull, reason: 'HQ can still take back');
  });

  testWidgets('who gave what: every main agent\'s moves and the wallet\'s own, by period', (tester) async {
    final wallet = _Wallet();
    await open(tester, wallet.server, page);
    await tap(tester, byKey('nojoom-moves-all'));
    expect(find.text('Sells from the whole wallet · تجريبي'), findsOneWidget);
    expect(find.text('Taken back · الانتشار'), findsOneWidget);
    expect(find.text('−5,000'), findsOneWidget);
    expect(find.text('Given · الانتشار'), findsOneWidget);
    expect(find.text('+100,000'), findsOneWidget);
    expect(find.textContaining('0770 · Left after it: 100,000'), findsOneWidget);
    expect(find.text('Added to HQ\'s amount'), findsOneWidget);
    expect(find.text('+10,000,000'), findsOneWidget);
    expect(find.text('Taken off HQ\'s amount'), findsOneWidget);
    expect(find.text('−1,000,000'), findsOneWidget);
    expect(find.text('The wallet that counts: Al-Rabiaa\'s wallet'), findsOneWidget);
    expect(find.text('SOMETHING_NEW'), findsOneWidget, reason: 'a newer server\'s word is still a line, not a crash');
    expect(wallet.server.read.last.params.containsKey('entityId'), isFalse, reason: 'of every agent');
    wallet.quiet = true; // not told by the dates: on the 1st of a month «this month» is today too
    await tap(tester, byKey('nojoom-period-today'));
    expect(find.text('No moves in this period.'), findsOneWidget);
    expect(wallet.server.read.last.params['from'], wallet.server.read.last.params['to'], reason: 'one day');
  });

  testWidgets('without the transactions section HQ\'s user reads the amounts and moves nothing', (tester) async {
    final wallet = _Wallet()..whole.add('m2');
    await open(tester, wallet.server, page, session: () => FakeSession(only: {Capability.MANAGE_PRICING}));
    expect(left(tester, 'm1'), '77,000 IQD');
    for (final key in ['nojoom-give-m1', 'nojoom-take-back-m1', 'nojoom-whole-m1']) {
      expect(byKey(key), findsNothing, reason: key);
    }
    expect(find.text('Sells from the whole wallet'), findsOneWidget, reason: 'still said of the agent that does');
  });

  // ── Accounts ─────────────────────────────────────────────────────────────

  /// [cards] of one kind at [price] each, that cost HQ [cost] each.
  Map<String, dynamic> sold(String name, int cards, double price, double cost) => {
        'sku': 'NJ', 'name': name, 'governorate': 'BAGHDAD', 'cards': cards, 'price': price, 'cost': cost, 'paid': cards * price,
        'difference': cards * (price - cost),
      };

  Map<String, dynamic> total(String id, String name, String type, List<Map<String, dynamic>> lines) {
    double sum(double Function(Map<String, dynamic>) of) => lines.fold(0, (a, l) => a + of(l));
    return {
      'entityId': id, 'name': name, 'type': type, 'lines': lines,
      'cards': sum((l) => (l['cards'] as int).toDouble()),
      'paid': sum((l) => l['paid'] as double),
      'charged': sum((l) => (l['cards'] as int) * (l['cost'] as double)),
      'difference': sum((l) => l['difference'] as double),
    };
  }

  /// The owner's own example (26 Dec 2026): HQ's cost 20,000, the price 23,000, five cards.
  final m1 = total('m1', 'الانتشار', 'AGENT1', [sold('1 Month', 5, 23000, 20000), sold('3 Months', 2, 49000, 47000)]);
  final m2 = total('m2', 'تجريبي', 'AGENT1', [sold('1 Month', 5, 24000, 20000)]);

  FakeServer accounts() => FakeServer(data: {
        Endpoints.nojoomReport: (p) => p['entityId'] == null
            ? {
                ...total('hq', 'HQ', 'INTESHAR', [...(m1['lines'] as List).cast(), ...(m2['lines'] as List).cast()]),
                'needsReview': 1, 'refunded': 2, 'accounts': [m1, m2],
              }
            : {...m1, 'accounts': [total('s1', 'وكيل الكرادة', 'AGENT2', (m1['lines'] as List).cast())]},
        Endpoints.supplierStatement: (p) => {
              'month': p['month'], 'daysSynced': 25, 'daysInPeriod': 25, 'complete': true,
              'cards': 12, 'cost': 258000, 'income': 276000, 'margin': 18000, 'owedToSupplier': 258000, 'supplierNet': 236500,
              'lines': [
                {'sku': 'NJ-1M', 'category': '1 Month', 'governorate': 'BAGHDAD', 'cards': 11, 'cost': 236500, 'direct': 1, 'directCost': 21500},
              ],
              'differenceCount': 1,
              'differences': [
                {'kind': 'SUPPLIER_REFUND', 'orderId': 'o1', 'cardId': '172966', 'sku': 'NJ-1M', 'governorate': 'BAGHDAD', 'status': 'SUCCEEDED', 'theirPrice': 21500},
              ],
            },
        ..._Wallet().server.data,
      });

  testWidgets('HQ\'s accounts: for each main agent how many of each card it sold, and the difference on them', (tester) async {
    await open(tester, accounts(), const NojoomAccountsView(supplier: Supplier.rabiaa), width: 1280);
    expect(texts(tester, byKey('nojoom-report')), [
      'Cards sold', '12', 'Paid by the shops', '333,000 IQD', 'Paid to Al-Rabiaa', '294,000 IQD', 'Difference', '39,000 IQD',
      'What the shops paid, less what was paid to Al-Rabiaa. HQ settles it with the main agent outside the system.',
      'Need HQ: 1', 'Refunded: 2',
    ]);
    expect(texts(tester, byKey('nojoom-report-m1')), [
      'الانتشار', 'Difference', '19,000 IQD', 'Cards sold', '7', 'Paid by the shops', '213,000 IQD',
      '1 Month · Baghdad', '5 cards × 3,000 = 15,000', 'Price 23,000 · Our cost 20,000',
      '3 Months · Baghdad', '2 cards × 2,000 = 4,000', 'Price 49,000 · Our cost 47,000',
    ]);
    expect(texts(tester, byKey('nojoom-report-m2')), containsAllInOrder(['تجريبي', '20,000 IQD', '5 cards × 4,000 = 20,000']));

    await open(tester, accounts(), const NojoomAccountsView(supplier: Supplier.rabiaa, key: ValueKey('ar')), lang: 'ar');
    expect(find.text('5 بطاقات × 3,000 = 15,000'), findsOneWidget);
  });

  testWidgets('one main agent\'s report says the same of it alone, and a price under the cost stands in red', (tester) async {
    await open(tester, accounts(), page);
    await tap(tester, find.descendant(of: byKey('nojoom-agent-m1'), matching: find.text('Report')));
    expect(texts(tester, byKey('nojoom-report')), containsAllInOrder(['Paid to Al-Rabiaa', '194,000 IQD', 'Difference', '19,000 IQD']));
    expect(texts(tester, byKey('nojoom-report-cards')), containsAllInOrder(['5 cards × 3,000 = 15,000', '2 cards × 2,000 = 4,000']));
    expect(find.text('7 cards · Paid by the shops 213,000 · Difference 19,000'), findsOneWidget, reason: 'by account');

    final losing = FakeServer(data: {Endpoints.nojoomReport: (_) => {...total('m1', 'الانتشار', 'AGENT1', [sold('1 Month', 2, 19500, 20000)]), 'accounts': const []}});
    await open(tester, losing, const NojoomReportSection(supplier: Supplier.rabiaa, entityId: 'm1'));
    final line = find.text('2 cards × -500 = -1,000');
    expect(tester.widget<Text>(line).style!.color, tester.element(line).status.danger);
  });

  testWidgets('the monthly check: a card sold after their list was read is named, not an alarm', (tester) async {
    final server = FakeServer(data: {
      ...accounts().data,
      Endpoints.supplierStatement: (p) => {
            'month': p['month'], 'daysSynced': 26, 'daysInPeriod': 26, 'cards': 6, 'cost': 129000.0, 'income': 138000.0,
            'margin': 9000.0, 'owedToSupplier': 129000.0, 'supplierNet': 107500.0,
            'soldSinceList': 1, 'soldSinceListCost': 21500.0,
          },
    });
    await open(tester, server, const NojoomAccountsView(supplier: Supplier.rabiaa));
    expect(find.text('Sold since their list was read: 1 (21,500 IQD)'), findsOneWidget);
    expect(find.text('Match'), findsOneWidget);
    expect(find.textContaining('Differs by'), findsNothing);
  });

  testWidgets('HQ\'s totals stand side by side on a wide screen, two on a phone\'s line', (tester) async {
    double y(String label) => tester.getTopLeft(find.descendant(of: byKey('nojoom-report'), matching: find.text(label))).dy;
    await open(tester, accounts(), const NojoomAccountsView(supplier: Supplier.rabiaa), width: 1280);
    expect(y('Difference'), y('Cards sold'));
    await open(tester, accounts(), const NojoomAccountsView(supplier: Supplier.rabiaa));
    expect(y('Paid by the shops'), y('Cards sold'));
  });

  testWidgets('the monthly check: a card Al-Rabiaa refunded gives the shop its money back, after being asked', (tester) async {
    final server = accounts();
    await open(tester, server, const NojoomAccountsView(supplier: Supplier.rabiaa));
    expect(find.text('Differs by 21,500 IQD'), findsOneWidget);
    expect(find.text('12 cards · Al-Rabiaa charged 258,000 IQD'), findsOneWidget, reason: 'by category, as on their invoice');
    await tap(tester, find.text('Give the shop its money back'));
    expect(find.textContaining('goes back to the shop\'s balance and to the main agent\'s amount'), findsOneWidget);
    expect(server.posted, isEmpty);
    server.read.clear();
    await confirm(tester);
    expect(server.posted.single.path, Endpoints.supplierOrderResolve('o1'));
    expect(server.posted.single.body, {'action': 'REFUND_SOLD'}, reason: 'its mark says who refunded it; no note is made up');
    expect(server.read.map((r) => r.path), containsAll([Endpoints.nojoomReport, Endpoints.supplierStatement]),
        reason: 'the report above changes with it');
  });

  for (final (lang, width) in [('ar', 360.0), ('en', 360.0), ('ar', 1280.0), ('en', 1280.0)]) {
    testWidgets('fits in $lang at $width', (tester) async {
      final wallet = _Wallet(worth: 9999999999)..whole.add('m2');
      wallet.given['m1'] = 1234567890;
      await open(tester, wallet.server, page, lang: lang, width: width);
      expect(tester.takeException(), isNull);
      final (one, two) = (tester.getRect(byKey('nojoom-agent-m1')), tester.getRect(byKey('nojoom-agent-m2')));
      expect(one.top == two.top, width > 1000);
      await tap(tester, byKey('nojoom-moves-all'));
      expect(tester.takeException(), isNull);

      await open(tester, accounts(), NojoomAccountsView(supplier: Supplier.rabiaa, key: ValueKey('$lang $width')), lang: lang, width: width);
      expect(tester.takeException(), isNull);
    });
  }
}
