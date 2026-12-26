import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/inventory/domain/product_definition.dart';
import 'package:inteshar/features/suppliers/domain/supplier_models.dart';

void main() {
  test('a sale carries what the shop and its main agent paid, and says when HQ must act', () {
    final o = SupplierOrder.fromJson({
      'id': 'o1',
      'status': 'NEEDS_REVIEW',
      'sku': 'NJ-NET1',
      'governorate': 'BAGHDAD',
      'charges': [
        {'entityId': 's1', 'creditorId': 'm1', 'amount': 25000},
        {'entityId': 'm1', 'creditorId': 'hq', 'amount': 23000},
      ],
      'createdAt': '2026-10-25T10:00:00Z',
    });
    expect(o.needsHq, isTrue);
    expect(o.sellerCharge, 25000, reason: 'the shop\'s price');
    expect(o.charges.last.amount, 23000);
    expect(SupplierOrder.fromJson({'id': 'o2', 'status': 'SUCCEEDED'}).needsHq, isFalse);
  });

  test('the connection: HQ\'s switch, whether Al-Rabiaa answers, our key, the sales that need someone', () {
    final s = SupplierStatus.fromJson({
      'enabled': true,
      'mode': 'live',
      'keySet': true,
      'connected': false,
      'connectionChangedBy': '0770',
      'connectionChangedAt': '2026-12-25T18:00:00Z',
      'downSince': '2026-12-25T17:58:00Z',
      'latencyMs': 240,
      'key': {'apiKeyPrefix': 'nj_live_ab', 'lastUsedAt': '2026-12-25T17:57:00Z'},
      'amount': {'walletType': 'limited', 'walletBalance': 40000.0, 'worth': 40000.0},
      'walletHeld': 85000.0,
      'walletHeldCards': 1,
      'walletLow': true,
      'lowBelow': 50000.0,
      'losses': 2,
      'orders': {'UNKNOWN': 2, 'NEEDS_REVIEW': 1, 'SUCCEEDED': 9},
    });
    expect((s.simulated, s.connected, s.connectionChangedBy, s.down), (false, false, '0770', true));
    expect((s.keyPrefix, s.latencyMs, s.losses, s.lowBelow), ('nj_live_ab', 240, 2, 50000));
    expect((s.waiting, s.needsHq), (2, 1));
    expect((s.walletHeld, s.walletHeldCards), (85000, 1));
    expect(SupplierStatus.fromJson({'enabled': true}).connected, isTrue, reason: 'connected unless HQ disconnected it');
    expect(SupplierStatus.fromJson({'enabled': true}).down, isFalse);
  });

  test('an empty wallet stops every sale: the one HQ goes by, not the other', () {
    bool stops(Map<String, dynamic> amount, {bool connected = true}) =>
        SupplierStatus.fromJson({'connected': connected, 'amount': amount}).walletStopsSales;
    expect(stops({'typed': true, 'worth': 0.0, 'walletType': 'limited', 'walletBalance': 90000.0}), isTrue);
    expect(stops({'typed': true, 'worth': 40000.0, 'walletType': 'limited', 'walletBalance': 0.0}), isFalse);
    expect(stops({'typed': false, 'worth': 0.0, 'walletType': 'limited', 'walletBalance': 0.0}), isTrue);
    expect(stops({'typed': true, 'worth': 0.0}, connected: false), isFalse, reason: 'HQ stopped the sales itself');
  });

  test('a category sends its fulfilment only when set, so the server keeps what it has', () {
    const plain = ProductDefinition(id: 'd', name: 'n', defaultPrice: '1', sku: 'S');
    expect(plain.toJson().containsKey('fulfilment'), isFalse);
    final live = ProductDefinition.fromJson({'id': 'd', 'sku': 'S', 'fulfilment': 'LIVE', 'supplierId': 'NOJOOM'});
    expect(live.isLive, isTrue);
    expect(live.toJson()['fulfilment'], 'LIVE');
    expect(live.copyWith(name: 'x').toJson()['supplierId'], 'NOJOOM', reason: 'an edit keeps it');
  });

  test('the signed-in account says whether supplier cards are on', () {
    expect(Entity.fromJson({'id': 'e', 'type': 'STORE', 'suppliersEnabled': true}).suppliersEnabled, isTrue);
    expect(Entity.fromJson({'id': 'e', 'type': 'STORE'}).suppliersEnabled, isFalse);
  });

  test('a premium order carries its BeIN result and only a masked phone', () {
    final o = SupplierOrder.fromJson({
      'id': 'o3',
      'status': 'SUCCEEDED',
      'packageType': 'premium',
      'beinStatus': 'failed',
      'subscriberPhone': '+9647•••••4567',
    });
    expect(o.beinStatus, 'failed');
    expect(o.subscriberPhone, '+9647•••••4567');
    expect(o.canPassRefundDown, isTrue);
    expect(SupplierOrder.fromJson({'id': 'o4', 'status': 'REFUNDED'}).canPassRefundDown, isFalse);
  });

  test('the monthly statement reads totals, coverage and differences', () {
    final st = SupplierStatement.fromJson({
      'month': '2026-10',
      'cards': 2,
      'cost': 47000,
      'income': 48000,
      'margin': 1000,
      'owedToSupplier': 47000,
      'supplierNet': 47000,
      'daysInPeriod': 25,
      'daysSynced': 25,
      'daysMissing': [],
      'lines': [
        {'sku': 'NJ-NET1', 'category': 'إنترنت شهر', 'governorate': 'BAGHDAD', 'cards': 2, 'cost': 47000, 'income': 48000, 'margin': 1000},
      ],
      'differences': [
        {'kind': 'SUPPLIER_REFUND', 'orderId': 'o1', 'cardId': '1001', 'status': 'SUCCEEDED', 'ourPrice': 23500},
        {'kind': 'NOT_OURS', 'cardId': '1002', 'theirPrice': 23500},
        {'kind': 'SUPPLIER_REFUND', 'orderId': 'o2', 'cardId': '1003', 'status': 'NEEDS_REVIEW'},
      ],
      'differenceCount': 3,
    });
    expect(st.complete, isTrue);
    expect(st.gap, 0);
    expect(st.lines.single.margin, 1000);
    expect(st.differences.map((d) => d.canPassRefundDown), [true, false, false],
        reason: 'only a sold card can be passed down; one still in review is refunded from the review list');

    final partial = SupplierStatement.fromJson({'daysMissing': ['2026-10-01'], 'owedToSupplier': 100, 'supplierNet': 0});
    expect(partial.complete, isFalse);
    expect(partial.gap, 100);

    final newer = SupplierStatement.fromJson(
        {'owedToSupplier': 129000.0, 'supplierNet': 107500.0, 'soldSinceList': 1, 'soldSinceListCost': 21500.0});
    expect(newer.soldSinceList, 1);
    expect(newer.gap, 0, reason: 'their list was read before that card was sold');
  });

  test('the test supplier: its faults and its wallet', () {
    final on = SimulatorState.fromJson({
      'faults': {'hold': 'WALLET_EMPTY', 'bein': 'PENDING', 'down': true},
      'wallet': {'type': 'limited', 'balance': 10000},
    });
    expect((on.holdFault, on.beinFault, on.down, on.walletType, on.walletBalance), ('WALLET_EMPTY', 'PENDING', true, 'limited', 10000));
    final off = SimulatorState.fromJson({'wallet': null});
    expect((off.beinFault, off.down, off.walletType), ('NONE', false, null));
  });
}
