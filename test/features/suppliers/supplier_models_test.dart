import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/inventory/domain/product_definition.dart';
import 'package:inteshar/features/suppliers/domain/supplier_models.dart';

void main() {
  test('a supplier order reads its chain and knows when HQ must act', () {
    final o = SupplierOrder.fromJson({
      'id': 'o1',
      'status': 'NEEDS_REVIEW',
      'sku': 'NJ-NET1',
      'governorate': 'BAGHDAD',
      'charges': [
        {'entityId': 's1', 'creditorId': 'a2', 'amount': 26000},
        {'entityId': 'a2', 'creditorId': 'a1', 'amount': 25000},
      ],
      'createdAt': '2026-10-25T10:00:00Z',
    });
    expect(o.needsHq, isTrue);
    expect(o.sellerCharge, 26000);
    expect(o.charges, hasLength(2));
    expect(SupplierOrder.fromJson({'id': 'o2', 'status': 'SUCCEEDED'}).needsHq, isFalse);
  });

  test('status tells the sales Nojoom still has to answer from those only HQ can settle', () {
    final s = SupplierStatus.fromJson({
      'enabled': true,
      'nojoomMode': 'simulator',
      'orders': {'UNKNOWN': 2, 'NEEDS_REVIEW': 1, 'SUCCEEDED': 9},
    });
    expect(s.simulated, isTrue);
    expect((s.waiting, s.needsHq), (2, 1));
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
  });

  test('the simulator state reads the BeIN fault', () {
    expect(SimulatorState.fromJson({'faults': {'bein': 'PENDING'}}).beinFault, 'PENDING');
    expect(SimulatorState.fromJson({}).beinFault, 'NONE');
  });
}
