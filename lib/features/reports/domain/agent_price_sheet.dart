import 'package:inteshar/core/files/report_export.dart' show XlsxCell;
import 'package:inteshar/features/reports/domain/catalog_order.dart';

/// PROD-205 (the client, 31 Dec: «سحب اكسل بكل أسعار الوكلاء في صفحة الوكيل الرئيسي»): what every card costs the shops of an
/// account and of each agent right under it, as `/api/reports/prices/agents` answers it. It makes one Excel file.
class AgentPriceSheet {
  /// The cards the account itself may sell.
  final List<({String sku, String name, String companyId, String companyName})> cards;

  /// The account first, then its agents. A card hidden for one of them isn't in its `prices`; 0 = nobody set a price.
  final List<({String id, String name, Map<String, num> prices})> accounts;

  const AgentPriceSheet({required this.cards, required this.accounts});

  factory AgentPriceSheet.fromJson(Map<String, dynamic> j) => AgentPriceSheet(
        cards: [
          for (final c in (j['cards'] as List? ?? const []).cast<Map<String, dynamic>>())
            (
              sku: '${c['sku']}',
              name: c['name'] as String? ?? '${c['sku']}',
              companyId: c['companyId'] as String? ?? '',
              companyName: c['companyName'] as String? ?? '',
            ),
        ],
        accounts: [
          for (final a in (j['accounts'] as List? ?? const []).cast<Map<String, dynamic>>())
            (
              id: '${a['id']}',
              name: a['name'] as String? ?? '',
              prices: {
                for (final e in (a['prices'] as Map? ?? const {}).entries)
                  if (e.value is num) '${e.key}': e.value as num,
              },
            ),
        ],
      );

  /// The lines of the file: the company, the card, then its price for each of [accounts], in HQ's [order] of the cards.
  List<List<XlsxCell>> lines(CatalogOrder order,
          {required String noCompany, required String hidden, required String noPrice}) =>
      [
        for (final c in order.sort(cards, sku: (c) => c.sku, name: (c) => c.name, companyId: (c) => c.companyId))
          [
            c.companyName.isEmpty ? noCompany : c.companyName,
            c.name,
            for (final a in accounts)
              switch (a.prices[c.sku]) { null => hidden, final p when p > 0 => p, _ => noPrice },
          ],
      ];
}
