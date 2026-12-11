import 'package:inteshar/features/companies/domain/company.dart';
import 'package:inteshar/features/inventory/domain/product_definition.dart';

/// PROD-103 (client, 11 Dec: «ترتيب الفئات مجاي ينعكس على التقارير … تقرير المخزون اريد يتاثر بالترتيب مال فئات»):
/// the catalogue-shaped reports (stock, prices, detailed) list the cards in the order HQ set, the same order the POS
/// shows them in:
/// 1. the companies' «الترتيب» (PROD-042), lowest first, ties by name; cards with no company after every company;
/// 2. inside a company, the categories' «الترتيب» (PROD-084): set ones first, lowest first; unset after;
/// 3. then by name.
///
/// The report feeds carry no order, so this joins the company list and the catalogue the page reads at start.
/// [CatalogOrder.byName] (nothing loaded) keeps the old A→Z order.
class CatalogOrder {
  final Map<String, int> _companyRank; // companyId -> position in HQ's company order
  final Map<String, String> _companyOfSku; // sku -> companyId
  final Map<String, int?> _orderOfSku; // sku -> the category's «الترتيب»

  const CatalogOrder._(this._companyRank, this._companyOfSku, this._orderOfSku);

  static const CatalogOrder byName = CatalogOrder._({}, {}, {});

  factory CatalogOrder.from({
    Iterable<Company> companies = const [],
    Iterable<ProductDefinition> definitions = const [],
  }) {
    final ranked = companies.toList()
      ..sort((a, b) {
        final byOrder = a.displayOrder.compareTo(b.displayOrder);
        return byOrder != 0 ? byOrder : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return CatalogOrder._(
      {for (var i = 0; i < ranked.length; i++) ranked[i].id: i},
      {for (final d in definitions) if (d.sku.isNotEmpty) d.sku: d.companyId},
      {for (final d in definitions) if (d.sku.isNotEmpty) d.sku: d.displayOrder},
    );
  }

  static const _last = 1 << 30;

  int _companyKey(String companyId) => _companyRank[companyId] ?? _last;

  /// The company a card belongs to: the report row's own when it carries one, else the catalogue's.
  String _companyOf(String sku, String companyId) => companyId.isNotEmpty ? companyId : (_companyOfSku[sku] ?? '');

  /// Compares two companies by HQ's order ([companyName] breaks ties between companies the list does not know).
  int compareCompanies(String idA, String nameA, String idB, String nameB) {
    final byRank = _companyKey(idA).compareTo(_companyKey(idB));
    return byRank != 0 ? byRank : nameA.toLowerCase().compareTo(nameB.toLowerCase());
  }

  /// Compares two cards: company, then the category's «الترتيب», then name.
  int compareCards(
    ({String sku, String name, String companyId}) a,
    ({String sku, String name, String companyId}) b,
  ) {
    final byCompany = _companyKey(_companyOf(a.sku, a.companyId)).compareTo(_companyKey(_companyOf(b.sku, b.companyId)));
    if (byCompany != 0) return byCompany;
    final byOrder = categoryOrderKey(_orderOfSku[a.sku]).compareTo(categoryOrderKey(_orderOfSku[b.sku]));
    return byOrder != 0 ? byOrder : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  /// [items] in HQ's order. [companyId] is the row's own company, when the row carries one.
  List<T> sort<T>(
    Iterable<T> items, {
    required String Function(T) sku,
    required String Function(T) name,
    String Function(T)? companyId,
  }) {
    ({String sku, String name, String companyId}) key(T t) =>
        (sku: sku(t), name: name(t), companyId: companyId?.call(t) ?? '');
    return items.toList()..sort((a, b) => compareCards(key(a), key(b)));
  }
}
