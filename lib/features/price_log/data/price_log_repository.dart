import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/price_log/domain/price_change.dart';

/// PROD-040: HQ reads the price-change log. Read-only: the server has no route that edits or
/// deletes a row, so neither does this.
class PriceLogRepository {
  final ApiClient _api;
  PriceLogRepository(this._api);

  /// [from] / [to] are `yyyy-MM-dd` (Baghdad days, both included). [entityId] = whose price;
  /// [kind] = one of the [PriceChange] kinds.
  Future<PriceChangePage> read({
    String? from,
    String? to,
    String? entityId,
    String? companyId,
    String? kind,
    int page = 0,
    int size = 50,
  }) async {
    final r = await _api.get(Endpoints.priceChanges, params: {
      'from': ?from,
      'to': ?to,
      if (entityId != null && entityId.isNotEmpty) 'entityId': entityId,
      if (companyId != null && companyId.isNotEmpty) 'companyId': companyId,
      if (kind != null && kind.isNotEmpty) 'kind': kind,
      'page': page,
      'size': size,
    });
    return _api.unwrap(r, (d) => PriceChangePage.fromJson((d as Map<String, dynamic>?) ?? const {}));
  }

  /// Every row for these filters, for the Excel file (pages of 200, at most [maxRows]).
  Future<(List<PriceChange>, bool)> readAll({
    String? from,
    String? to,
    String? entityId,
    String? companyId,
    String? kind,
    int maxRows = 20000,
  }) async {
    final out = <PriceChange>[];
    var page = 0;
    while (true) {
      final p = await read(
          from: from, to: to, entityId: entityId, companyId: companyId, kind: kind, page: page, size: 200);
      out.addAll(p.items);
      if (!p.hasMore) return (out, false);
      if (out.length >= maxRows) return (out, true);
      page++;
    }
  }
}
