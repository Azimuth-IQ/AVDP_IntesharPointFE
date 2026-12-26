import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_widgets.dart';

/// PROD-133: the amounts, prices, companies, cards and reports of Al-Rabiaa as the server sends them
/// (`NojoomController`).
void main() {
  test('/me: HQ gets its wallet, a main agent its amount, a shop neither', () {
    final hq = NojoomMe.fromJson({
      'enabled': true,
      'type': 'INTESHAR',
      'hq': {
        'typed': true,
        'typedLeft': 483500.0,
        'walletType': null,
        'walletBalance': null,
        'walletReadAt': '2026-12-26T12:00:00Z',
        'walletUnreadable': false,
        'worth': 483500.0,
        'withAgents': 100000.0,
        'canGive': 383500.0,
      },
      'agent': null,
    });
    expect((hq.hq!.worth, hq.hq!.withAgents, hq.hq!.canGive), (483500, 100000, 383500));
    expect((hq.hq!.typed, hq.hq!.typedLeft, hq.hq!.isLimited), (true, 483500, false));
    expect(hq.agent, isNull);

    final agent = NojoomMe.fromJson({
      'enabled': true,
      'type': 'AGENT1',
      'agent': {'entityId': 'm1', 'given': 100000.0, 'used': 23000.0, 'left': 77000.0, 'wholeWallet': false},
    });
    expect((agent.agent!.given, agent.agent!.used, agent.agent!.left), (100000, 23000, 77000));
    expect(agent.hq, isNull);

    final shop = NojoomMe.fromJson({'enabled': true, 'type': 'STORE', 'hq': null, 'agent': null});
    expect((shop.hq, shop.agent), (null, null));
  });

  test('the wallet HQ goes by: empty, or not known because Al-Rabiaa is silent or stopped giving an amount', () {
    NojoomHq of(Map<String, dynamic> j) => NojoomHq.fromJson(j);
    expect((of({'typed': true}).isEmpty, of({'typed': true, 'worth': 10.0}).isEmpty), (true, false));
    expect(of({'typed': false, 'walletType': 'limited', 'worth': 0.0}).isEmpty, isTrue);
    final silent = of({'typed': false, 'walletType': 'limited', 'walletBalance': 9.0, 'walletUnreadable': true, 'worth': 9.0});
    final gone = of({'typed': false, 'walletType': null, 'walletUnreadable': true});
    final noLimitAnyMore = of({'typed': false, 'walletType': 'open', 'walletBalance': -5.0, 'walletUnreadable': true});
    expect((silent.walletGone, gone.walletGone, noLimitAnyMore.walletGone), (false, true, true));
    expect(gone.isEmpty, isFalse, reason: 'not known is not empty');
    expect(of({'typed': true, 'walletType': null}).walletGone, isFalse, reason: 'HQ does not go by it');
  });

  test('a price page: a card\'s price in each governorate, and how many are under what it costs HQ', () {
    final page = NojoomPricePage.fromJson({
      'entityId': 'x',
      'entityType': 'AGENT1',
      'follows': false,
      'rows': [
        {
          'sku': 'NJ-1M', 'name': 'شهر', 'governorate': 'BAGHDAD', 'publicPrice': 25000.0, 'vendorPrice': 21500.0,
          'price': {'own': 21000.0, 'ownAll': 24500.0, 'inherited': 25000.0, 'from': 'وكيل', 'now': 21000.0},
          'belowCost': true, 'published': true, 'inStock': true,
        },
        {'sku': 'NJ-1M', 'governorate': 'BASRA'},
      ],
    });
    final p = page.rows.first.price;
    expect((p.own, p.ownAll, p.inherited, p.from, p.now), (21000, 24500, 25000, 'وكيل', 21000));
    expect((page.isHq, page.losing), (false, 1));
  });

  test('a price goes out with where it holds; no value puts the card back to following', () {
    expect(const NojoomPriceIn('NJ-6M', NojoomPriceIn.everywhere, 100000).toJson(),
        {'sku': 'NJ-6M', 'governorate': '*', 'value': 100000.0});
    expect(const NojoomPriceIn('NJ-6M', 'BASRA', null).toJson(), {'sku': 'NJ-6M', 'governorate': 'BASRA', 'value': null});
  });

  test('a company is closed until it is opened to all or to some', () {
    NojoomCompany of(String? open) => NojoomCompany.fromJson({'key': '2', 'name': 'نجوم', 'open': open});
    expect((of('NONE').isOpen, of(null).isOpen), (false, false));
    expect((of('ALL').isOpen, of('ALL').openToAll), (true, true));
    expect((of('SOME').isOpen, of('SOME').openToAll), (true, false));
  });

  test('the cards, those that wait for a company, and what our shops do not sell', () {
    final c = NojoomCards.fromJson({
      'cards': [
        {
          'sku': 'NJ-3M', 'name': '3 أشهر', 'companyKey': '2', 'published': true, 'onSale': true, 'stockSku': 'UP-3M',
          'offers': [
            {'offerId': 'o1', 'governorate': 'BAGHDAD', 'publicPrice': 60000.0, 'vendorPrice': 55000.0, 'inStock': true},
          ],
        },
        {'sku': 'NJ-9M', 'companyKey': null, 'published': false},
      ],
      'unfiled': [
        {'offerId': 'o9', 'title': ' جهاز ', 'category': 'device'},
        {'offerId': 'o8', 'title': 'BeIN', 'packageType': 'Premium'},
      ],
      'lastSyncedAt': '2026-12-25T18:00:00Z',
    });
    expect((c.cards.first.onSale, c.cards.first.stockSku, c.cards.first.offers.single.vendorPrice), (true, 'UP-3M', 55000));
    expect((c.cards.last.companyKey, c.cards.last.title), (null, 'NJ-9M'), reason: 'its code when it has no name');
    expect((c.unfiled.first.title, c.unfiled.first.isReceiver), ('جهاز', true));
    expect(c.unfiled.last.isPremium, isTrue);
    expect(c.lastSyncedAt, isNotNull);
  });

  test('a report: the difference on each card and for each main agent, in HQ\'s only', () {
    Map<String, dynamic> report(String type, {double? charged, double? cost, double? difference}) {
      final line = {
        'sku': 'NJ-1M', 'name': 'شهر', 'governorate': 'BAGHDAD', 'cards': 5, 'price': 23000.0, 'cost': cost, 'paid': 115000.0,
        'difference': difference,
      };
      return {
        'entityId': 'x', 'type': type, 'cards': 5, 'paid': 115000.0, 'charged': charged, 'difference': difference, 'inDoubt': 1,
        'lines': [line],
        'accounts': [
          {'entityId': 'm1', 'name': 'وكيل', 'type': 'AGENT1', 'cards': 5, 'paid': 115000.0, 'charged': charged, 'difference': difference, 'lines': [line]},
        ],
      };
    }

    final hq = NojoomReport.fromJson(report('INTESHAR', charged: 100000, cost: 20000, difference: 15000));
    expect((hq.isHq, hq.paid, hq.charged, hq.difference, hq.inDoubt), (true, 115000, 100000, 15000, 1));
    final m1 = hq.accounts.single;
    expect((m1.title, m1.cards, m1.difference), ('وكيل', 5, 15000));
    final line = m1.lines.single;
    expect((line.title, line.cards, line.price, line.cost, line.difference), ('شهر', 5, 23000, 20000, 15000));

    final agent = NojoomReport.fromJson(report('AGENT1'));
    expect((agent.isHq, agent.charged, agent.difference), (false, null, null));
    expect((agent.lines.single.price, agent.lines.single.cost, agent.lines.single.difference), (23000, null, null));
  });

  test('report periods are Baghdad days, also across a new year', () {
    // 22:30 UTC on 31 Dec is already 01:30 on 1 Jan in Baghdad.
    final now = DateTime.utc(2026, 12, 31, 22, 30);
    expect(nojoomPeriodDays(NojoomPeriod.today, now: now), (from: '2027-01-01', to: '2027-01-01'));
    expect(nojoomPeriodDays(NojoomPeriod.thisMonth, now: now), (from: '2027-01-01', to: '2027-01-01'));
    expect(nojoomPeriodDays(NojoomPeriod.lastMonth, now: now), (from: '2026-12-01', to: '2026-12-31'));
    final midMonth = DateTime.utc(2026, 3, 15, 9);
    expect(nojoomPeriodDays(NojoomPeriod.lastMonth, now: midMonth), (from: '2026-02-01', to: '2026-02-28'));
  });
}
