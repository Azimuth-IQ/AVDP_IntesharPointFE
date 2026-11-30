import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart';
import 'package:inteshar/features/pos/presentation/pos_home_page.dart';

/// PROD-042: the POS shows its companies in the order HQ sets («الترتيب» on الشركات, lower first — the same rule as
/// HQ's companies list), then by name. It used to sort by name only, so HQ's order never reached a shop.
void main() {
  SellableSku card(String company, int order) =>
      SellableSku(sku: '$company-5', name: '$company 5', companyName: company, companyOrder: order);

  test('HQ\'s order first, then the name', () {
    final groups = {
      'Amazon': [card('Amazon', 3)],
      'Asiacell': [card('Asiacell', 1)],
      'Zain': [card('Zain', 2)],
      'Korek': [card('Korek', 3)],
    };
    expect(orderCompanies(groups, (k) => k), ['Asiacell', 'Zain', 'Amazon', 'Korek']);
  });

  test('companies with no order set (0) come first, among themselves by name — like HQ\'s list', () {
    final groups = {
      'Zain': [card('Zain', 1)],
      'bigo': [card('bigo', 0)],
      'Amazon': [card('Amazon', 0)],
    };
    expect(orderCompanies(groups, (k) => k), ['Amazon', 'bigo', 'Zain']);
  });

  test('an older server (no order on the cards) keeps the old A→Z', () {
    final groups = {
      'Zain': [const SellableSku(sku: 'z', name: 'z', companyName: 'Zain')],
      'Asiacell': [const SellableSku(sku: 'a', name: 'a', companyName: 'Asiacell')],
    };
    expect(orderCompanies(groups, (k) => k), ['Asiacell', 'Zain']);
  });

  test('the wire carries the order', () {
    expect(SellableSku.fromJson({'sku': 'a', 'name': 'a', 'companyOrder': 4}).companyOrder, 4);
    expect(SellableSku.fromJson({'sku': 'a', 'name': 'a'}).companyOrder, 0);
  });
}
