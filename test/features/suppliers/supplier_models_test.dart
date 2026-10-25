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

  test('status counts what needs attention', () {
    final s = SupplierStatus.fromJson({
      'enabled': true,
      'nojoomMode': 'simulator',
      'orders': {'UNKNOWN': 2, 'NEEDS_REVIEW': 1, 'SUCCEEDED': 9},
    });
    expect(s.simulated, isTrue);
    expect(s.needsAttention, 3);
  });

  test('a credit statement parses its totals and rows', () {
    final st = CreditStatement.fromJson({
      'account': {'entityId': 's1', 'limit': 300000, 'owed': 52000, 'available': 248000},
      'rows': [
        {'type': 'SALE', 'amount': 26000, 'at': '2026-10-25T10:00:00Z'},
        {'type': 'PAYMENT', 'amount': -10000, 'note': 'cash'},
      ],
      'sales': 52000,
      'payments': 10000,
    });
    expect(st.account.available, 248000);
    expect(st.rows.first.type, 'SALE');
    expect(st.payments, 10000);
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
}
