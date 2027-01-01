import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/paged.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart';
import 'package:inteshar/features/inventory/domain/sku_summary.dart';
import 'package:inteshar/features/pricing/data/pricing_repository.dart';
import 'package:inteshar/features/pricing/domain/pricing_models.dart';
import 'package:inteshar/features/reports/domain/agent_price_sheet.dart';
import 'package:inteshar/features/reports/domain/report_rows.dart';

/// Read-only aggregator for the Reports section.
///
/// Phase 1 (prices / stock / detailed) reuses the existing pricing-catalog and
/// inventory-summary endpoints — no new backend. Later phases add the
/// `/api/reports/*` aggregations (balances, transfers, sales, uploads); those
/// methods land here so every report screen has a single data entry point.
/// See `Docs/plans/REPORTING-MODULE-BUILD-MAP.md`.
class ReportsRepository {
  final ApiClient _api;
  ReportsRepository(this._api);

  /// #7 Card prices + #9 Detailed: per (category × governorate) base/agent/effective
  /// price + available count + line value + the `inventoryWorth` grand total.
  /// `entityId` null/'' = the caller's own entity (backend resolves).
  ///
  /// PROD-053: read from the reports' own endpoint. The pricing page's `/api/pricing/catalog` is locked behind the
  /// authenticator code for a Main Agent (PROD-026), so a Main Agent's «الأسعار» and «مفصل» reports failed with
  /// «قُفلت الأسعار». A server from before has no `/api/reports/prices` (404): then the old call, as before.
  Future<PricingCatalog> priceCatalog({String? entityId}) async {
    try {
      final r = await _api.get(Endpoints.reportsPrices,
          params: {if (entityId != null && entityId.isNotEmpty) 'entityId': entityId});
      return _api.unwrap(r, (d) => PricingCatalog.fromJson(d as Map<String, dynamic>));
    } catch (e) {
      if (ApiException.from(e)?.statusCode != 404) rethrow;
    }
    return PricingRepository(_api).catalog(entityId: entityId);
  }

  /// PROD-205: every card's price for [entityId] and for each agent right under it.
  Future<AgentPriceSheet> agentPrices(String entityId) async {
    final r = await _api.get(Endpoints.reportsAgentPrices, params: {'entityId': entityId});
    return _api.unwrap(r, (d) => AgentPriceSheet.fromJson(d as Map<String, dynamic>));
  }

  /// #8 Card stock: per-SKU counts by status, broken down per governorate bucket.
  Future<List<SkuSummary>> stockSummary({required String entityId}) =>
      ProductRepository(_api).summaryByEntity(entityId);

  /// #1 POS balances (type STORE) / #2 agent balances (type AGENT1/AGENT2): a roster
  /// of the caller's subtree with each entity's virtual balance + the "who" columns.
  /// `rootId` null/'' = the caller's own entity (backend scopes to the subtree).
  /// B-097: paged. `Paged.from` also accepts a bare array, so this still works
  /// against a backend that predates the page envelope.
  Future<Paged<BalanceRosterRow>> balancesRoster(
      {String? rootId, String? type, bool direct = false, int page = 0, int size = 100}) async {
    final r = await _api.get(Endpoints.reportsBalances, params: {
      if (rootId != null && rootId.isNotEmpty) 'rootId': rootId,
      if (type != null && type.isNotEmpty) 'type': type,
      if (direct) 'direct': true, // PROD-054: «أنا» = own shops only
      'page': page,
      'size': size,
    });
    return _api.unwrap(r, (d) => Paged.from(d, BalanceRosterRow.fromJson, size: size));
  }

  /// #3 financial transfers: balance grants in the subtree within [from,to]
  /// (ISO yyyy-MM-dd), newest-first, with a per-dest running credit total.
  /// B-097: paged, and [allDates] is EXPLICIT. Omitting from/to used to fall through
  /// to the backend's 30-day default while the UI said "All dates" — the flag is what
  /// makes that label true.
  Future<Paged<TransferRow>> transfers({
    String? rootId,
    String? from,
    String? to,
    bool allDates = false,
    bool direct = false,
    int page = 0,
    int size = 100,
  }) async {
    final r = await _api.get(Endpoints.reportsTransfers, params: {
      if (rootId != null && rootId.isNotEmpty) 'rootId': rootId,
      if (from != null && from.isNotEmpty) 'from': from,
      if (to != null && to.isNotEmpty) 'to': to,
      if (allDates) 'allDates': true,
      if (direct) 'direct': true,
      'page': page,
      'size': size,
    });
    return _api.unwrap(r, (d) => Paged.from(d, TransferRow.fromJson, size: size));
  }

  /// #4 sold cards (per store×company×category×gov) in the subtree + date window.
  /// The FE rolls these up to #5 (total sold per agent×gov×company×category).
  Future<List<SalesRow>> sales(
      {String? rootId, String? from, String? to, bool allDates = false, bool direct = false}) async {
    final r = await _api.get(Endpoints.reportsSales, params: {
      if (rootId != null && rootId.isNotEmpty) 'rootId': rootId,
      if (from != null && from.isNotEmpty) 'from': from,
      if (to != null && to.isNotEmpty) 'to': to,
      if (allDates) 'allDates': true,
      if (direct) 'direct': true,
    });
    return _api.unwrap(r, (d) {
      final list = (d as List<dynamic>?) ?? const [];
      return list.map((e) => SalesRow.fromJson(e as Map<String, dynamic>)).toList();
    });
  }

  /// #6 uploaded cards (per main-agent×company×category×gov) in the subtree + date window.
  /// PROD-045: one row per upload, newest first. A server from before has no per-upload list (404): then the
  /// sums per agent × company × category × governorate, as before.
  Future<List<UploadsRow>> uploads(
      {String? rootId, String? from, String? to, bool allDates = false}) async {
    final params = <String, dynamic>{
      if (rootId != null && rootId.isNotEmpty) 'rootId': rootId,
      if (from != null && from.isNotEmpty) 'from': from,
      if (to != null && to.isNotEmpty) 'to': to,
      if (allDates) 'allDates': true,
    };
    try {
      final r = await _api.get(Endpoints.reportsUploadBatches, params: params);
      return _api.unwrap(r, (d) {
        final list = (d as List<dynamic>?) ?? const [];
        return list.map((e) => UploadsRow.fromJson(e as Map<String, dynamic>)).toList();
      });
    } catch (e) {
      if (ApiException.from(e)?.statusCode != 404) rethrow;
    }
    final r = await _api.get(Endpoints.reportsUploads, params: {
      if (rootId != null && rootId.isNotEmpty) 'rootId': rootId,
      if (from != null && from.isNotEmpty) 'from': from,
      if (to != null && to.isNotEmpty) 'to': to,
      if (allDates) 'allDates': true,
    });
    return _api.unwrap(r, (d) {
      final list = (d as List<dynamic>?) ?? const [];
      return list.map((e) => UploadsRow.fromJson(e as Map<String, dynamic>)).toList();
    });
  }
}
