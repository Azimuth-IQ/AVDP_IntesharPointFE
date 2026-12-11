import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/companies/domain/company.dart';
import 'package:inteshar/features/inventory/domain/product_definition.dart';
import 'package:inteshar/features/inventory/domain/sku_summary.dart';
import 'package:inteshar/features/pricing/domain/pricing_models.dart';
import 'package:inteshar/features/reports/domain/catalog_order.dart';
import 'package:inteshar/features/reports/domain/report_filters.dart';

/// PROD-103 (client, 11 Dec): «ترتيب الفئات مجاي ينعكس على التقارير — تقرير المخزون اريد يتاثر بالترتيب مال فئات».
/// The stock, prices and detailed reports follow HQ's company «الترتيب», then the categories' «الترتيب», then
/// the name — the order the POS shows. Data shaped like production on 12 Dec: Asiacell 1–27, Zain 28–52,
/// one Aljazeera card numbered 55, most other cards unnumbered.
void main() {
  const companies = [
    Company(id: 'c-aljazeera', name: 'Aljazeera', displayOrder: 9),
    Company(id: 'c-watani', name: 'AL-WATANI', displayOrder: 8),
    Company(id: 'c-zain', name: 'ZAIN', displayOrder: 1),
    Company(id: 'c-asia', name: 'ASIACELL', displayOrder: 0),
    Company(id: 'c-yalla', name: 'YALLA LUDO', displayOrder: 5),
    Company(id: 'c-google', name: 'Google IQ', displayOrder: 5),
  ];
  ProductDefinition def(String sku, String company, [int? order]) =>
      ProductDefinition(id: 'd-$sku', name: sku, defaultPrice: '0', sku: sku, companyId: company, displayOrder: order);
  final defs = [
    def('Aljazeera 100000', 'c-aljazeera'),
    def('Aljazeera 35000', 'c-aljazeera', 55),
    def('Aljazeera 45000', 'c-aljazeera'),
    def('ALwatani_35MB', 'c-watani'),
    def('ZAIN_2000IQD', 'c-zain', 28),
    def('ZAIN_5000IQD', 'c-zain', 30),
    def('Asiacell_1000', 'c-asia', 3),
    def('Asiacell_500', 'c-asia', 1),
    def('Asiacell_DATA_5G', 'c-asia', 0), // 0 = unset
    def('YALLA 2 Diamonds', 'c-yalla'),
    def('Google5000IQD', 'c-google'),
  ];
  final order = CatalogOrder.from(companies: companies, definitions: defs);

  SkuSummary stock(String sku, {int available = 5}) => SkuSummary(sku: sku, name: sku, available: available, total: available);
  // The server's order is not the catalogue's: A→Z here, as in the client's screenshot.
  final summary = [for (final d in defs) stock(d.sku)]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  test('the stock report follows the companies, then the categories\' «الترتيب», then the name', () {
    expect(visibleStock(summary, '', order: order).map((k) => k.sku), [
      'Asiacell_500', // ASIACELL 0: 1
      'Asiacell_1000', // 3
      'Asiacell_DATA_5G', // unset → after the numbered ones
      'ZAIN_2000IQD', // ZAIN 1: 28
      'ZAIN_5000IQD', // 30
      'Google5000IQD', // Google IQ 5 — tie with YALLA LUDO 5, by name
      'YALLA 2 Diamonds',
      'ALwatani_35MB', // AL-WATANI 8
      'Aljazeera 35000', // Aljazeera 9: 55
      'Aljazeera 100000', // unset, by name
      'Aljazeera 45000',
    ]);
  });

  test('without the catalogue it stays A→Z (the old order)', () {
    expect(visibleStock(summary, '').map((k) => k.sku).take(3), ['Aljazeera 100000', 'Aljazeera 35000', 'Aljazeera 45000']);
  });

  test('a card the catalogue does not know comes last; the governorate filter still drops empty cards', () {
    final withUnknown = [...summary, stock('Old_card'), stock('Asiacell_750', available: 0)];
    final shown = visibleStock(withUnknown, '', order: order).map((k) => k.sku).toList();
    expect(shown.first, 'Asiacell_500');
    expect(shown.last, 'Old_card');
    expect(shown, isNot(contains('Asiacell_750')));
  });

  test('if the company list cannot be read, the categories\' «الترتيب» still applies', () {
    final onlyDefs = CatalogOrder.from(definitions: defs);
    expect(visibleStock(summary, '', order: onlyDefs).map((k) => k.sku).take(5),
        ['Asiacell_500', 'Asiacell_1000', 'ZAIN_2000IQD', 'ZAIN_5000IQD', 'Aljazeera 35000']);
  });

  test('the stock sheet has the same order as the grid', () {
    expect(stockExportLines(summary, '', order: order).map((l) => l.sku).toList(),
        visibleStock(summary, '', order: order).map((k) => k.sku).toList());
  });

  test('prices and detailed: companies and cards in HQ\'s order, using the row\'s own company', () {
    CategoryPriceRow row(String sku, String company) => CategoryPriceRow(sku: sku, name: sku, companyId: company);
    final rows = [
      row('ZAIN_5000IQD', 'c-zain'),
      row('Aljazeera 45000', 'c-aljazeera'),
      row('Asiacell_1000', 'c-asia'),
      row('Asiacell_500', 'c-asia'),
      row('Uncategorized card', ''),
      row('ZAIN_2000IQD', 'c-zain'),
    ];
    expect(orderPriceRows(rows, order).map((r) => r.sku), [
      'Asiacell_500',
      'Asiacell_1000',
      'ZAIN_2000IQD',
      'ZAIN_5000IQD',
      'Aljazeera 45000',
      'Uncategorized card',
    ]);
  });
}
