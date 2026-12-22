import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_report_view.dart';

/// PROD-133: the Nojoom balance, prices, card list and report as the server sends them (`NojoomController`).
void main() {
  test('/me: a shop gets its balance, HQ its room to give, and a switched-off system neither', () {
    final shop = NojoomMe.fromJson({
      'enabled': true,
      'entityId': 's1',
      'type': 'STORE',
      'account': {'entityId': 's1', 'received': 100000, 'grantedOut': 0, 'spent': 26000, 'available': 74000},
    });
    expect(shop.account!.available, 74000);
    expect(shop.hq, isNull);

    final hq = NojoomMe.fromJson({
      'enabled': true,
      'entityId': 'hq',
      'type': 'INTESHAR',
      'hq': {
        'mode': 'WALLET',
        'walletType': 'limited',
        'walletBalance': 483500,
        'walletUnreadable': false,
        'ceiling': 0,
        'base': 483500,
        'grantedOut': 200000,
        'networkSpent': 52000,
        'outstanding': 148000,
        'canGive': 335500,
      },
    });
    expect(hq.hq!.usesWallet, isTrue);
    expect(hq.hq!.canGive, 335500);
    expect(hq.account, isNull);

    expect(NojoomMe.fromJson({'enabled': false, 'entityId': 's1'}).enabled, isFalse);
    expect(NojoomHqAccount.fromJson({'mode': 'CEILING', 'ceiling': 1000000}).usesWallet, isFalse);
  });

  test('a child without a balance document reads as zero', () {
    final c = NojoomChild.fromJson({'entityId': 'a1', 'name': 'وكيل', 'type': 'AGENT1', 'account': null});
    expect(c.account.available, 0);
  });

  test('a price row follows the level above until it has its own price', () {
    final page = NojoomPricePage.fromJson({
      'entityId': 'a2',
      'entityType': 'AGENT2',
      'synced': false,
      'rows': [
        {'sku': 'NJ-1M', 'name': 'شهر', 'governorate': 'BAGHDAD', 'publicPrice': 25000, 'vendorPrice': 21500,
          'inherited': 25000, 'own': 26000, 'price': 26000, 'belowVendorPrice': false, 'published': true},
        {'sku': 'NJ-6M', 'governorate': 'BASRA', 'publicPrice': 90000, 'vendorPrice': 85000,
          'inherited': 84000, 'own': null, 'price': 84000, 'belowVendorPrice': true, 'published': false},
      ],
    });
    expect(page.synced, isFalse);
    expect(page.rows.first.own, 26000);
    expect(page.rows.last.own, isNull);
    expect(page.rows.last.belowVendorPrice, isTrue);
    expect(page.rows.last.published, isFalse);
    expect(const NojoomPriceIn('NJ-6M', 'BASRA', null).toJson(), {'sku': 'NJ-6M', 'governorate': 'BASRA', 'price': null},
        reason: 'a null price puts the card back to following');
  });

  test('the card list reads published cards, their offers and what was left out', () {
    final c = NojoomCards.fromJson({
      'cards': [
        {'sku': 'NJ-3M', 'name': 'إنترنت 3 أشهر', 'published': false, 'addedBySync': true, 'offers': [
          {'offerId': 'o1', 'catalogId': '71', 'governorate': 'BAGHDAD', 'publicPrice': 60000, 'vendorPrice': 55000,
            'hqPrice': null, 'price': 60000, 'inStock': true, 'autoMapped': true},
        ]},
      ],
      'unfiled': [
        {'offerId': 'o9', 'title': ' جهاز ', 'category': 'device', 'inStock': true, 'hqTookOff': false},
      ],
      'lastSyncedAt': '2026-12-22T13:00:00Z',
    });
    expect(c.cards.single.published, isFalse);
    expect(c.cards.single.offers.single.autoMapped, isTrue);
    expect(c.unfiled.single.title, 'جهاز');
    expect(c.lastSyncedAt, isNotNull);
  });

  test('a report adds own and network sales; only HQ carries cost and margin', () {
    final r = NojoomReport.fromJson({
      'entityId': 'a1',
      'type': 'AGENT1',
      'showsCost': false,
      'ownCards': 1,
      'ownPaid': 24500,
      'networkCards': 2,
      'networkPaid': 52000,
      'cost': null,
      'margin': null,
      'inDoubt': 1,
      'lines': [
        {'sku': 'NJ-1M', 'name': 'شهر', 'governorate': 'BAGHDAD', 'cards': 3, 'paid': 76500},
      ],
      'children': [
        {'entityId': 'a2', 'name': 'فرعي', 'type': 'AGENT2', 'cards': 2, 'paid': 52000},
      ],
      'moves': {'received': 100000, 'gaveOut': 60000, 'spent': 24500},
      'balance': {'entityId': 'a1', 'available': 15500},
    });
    expect(r.cards, 3);
    expect(r.paid, 76500);
    expect(r.cost, isNull);
    expect(r.children.single.cards, 2);
    expect(r.moves.gaveOut, 60000);
    expect(r.balance!.available, 15500);
    expect(NojoomReport.fromJson({'showsCost': true, 'cost': 47000, 'margin': 5000}).margin, 5000);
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
