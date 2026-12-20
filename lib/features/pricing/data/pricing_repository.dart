import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/pricing/domain/pricing_models.dart';

/// Pricing + virtual-balance reads/writes. The backend enforces the capability +
/// own-entity / direct-child rules; this layer is a thin client.
class PricingRepository {
  final ApiClient _api;
  PricingRepository(this._api);

  Future<PricingCatalog> catalog({String? entityId}) async {
    final r = await _api.get(Endpoints.pricingCatalog,
        params: {if (entityId != null && entityId.isNotEmpty) 'entityId': entityId});
    return _api.unwrap(r, (d) => PricingCatalog.fromJson(d as Map<String, dynamic>));
  }

  /// Sets the entity's price for a category, optionally scoped to a [governorate]
  /// (the voucher subcategory). Null/'' governorate = the SKU-wide base price.
  ///
  /// UX-09: **currently unreferenced.** The price grid's Save used to call this
  /// once per changed row — up to 180 serial round trips for one screenful, and
  /// non-atomic — and now builds the same payload for a single [setBulk]. Kept
  /// because `/api/pricing/set` is a live single-row endpoint; if you reach for
  /// it from a multi-row flow, use [setBulk] instead.
  Future<void> setPrice({required String entityId, required String sku, required num price, String? governorate}) async {
    await _api.post(Endpoints.pricingSet, data: {
      'entityId': entityId,
      'sku': sku,
      'price': price,
      'governorate': ?governorate,
    });
  }

  /// PROD-026: a Main Agent opens pricing with their authenticator [code]. Throws the
  /// server's refusal (403 wrong code, 429 too many tries) as an [ApiException].
  Future<void> unlockPricing(String code) async {
    final r = await _api.post(Endpoints.pricingUnlock, data: {'totp': code});
    _api.unwrap(r, (_) => null);
  }

  /// PROD-026: the pricing page was left — the next visit asks for the code again.
  Future<void> lockPricing() async {
    await _api.post(Endpoints.pricingLock);
  }

  /// B-059: apply the same price list to one or more agents (Excel re-upload).
  /// [entityIds] empty = the caller itself. Each row = {sku, governorate?, price}.
  /// Returns per-agent applied counts.
  ///
  /// PROD-040: [source] tells the price-change log how the prices came in — 'PAGE' (the
  /// page's Save) or 'SHEET' (an Excel sheet).
  Future<Map<String, int>> setBulk({
    required List<Map<String, dynamic>> prices,
    List<String> entityIds = const [],
    String? source,
  }) async {
    final r = await _api.post(Endpoints.pricingSetBulk, data: {
      if (entityIds.isNotEmpty) 'entityIds': entityIds,
      'prices': prices,
      'source': ?source,
    });
    return _api.unwrap(r, (d) {
      final m = (d as Map).cast<String, dynamic>();
      return m.map((k, v) => MapEntry(k, (v as num).toInt()));
    });
  }

  Future<AgentBalance> balance({String? entityId}) async {
    final r = await _api.get(Endpoints.balance,
        params: {if (entityId != null && entityId.isNotEmpty) 'entityId': entityId});
    return _api.unwrap(r, (d) => AgentBalance.fromJson(d as Map<String, dynamic>));
  }

  /// PROD-137: what each of [ids] has left — the rows a page is showing. An account outside the caller's network (or
  /// unknown) is simply absent from the answer. The server answers for 200 accounts a call, so a longer list is
  /// asked in parts.
  Future<Map<String, num>> balancesOf(Iterable<String> ids) async {
    final wanted = ids.where((id) => id.isNotEmpty).toSet().toList();
    final out = <String, num>{};
    for (var i = 0; i < wanted.length; i += bulkBalanceLimit) {
      final end = i + bulkBalanceLimit > wanted.length ? wanted.length : i + bulkBalanceLimit;
      final r = await _api.post(Endpoints.balanceBulk, data: {'ids': wanted.sublist(i, end)});
      final part = _api.unwrap(r, (d) => ((d as Map?) ?? const {}).cast<String, dynamic>());
      part.forEach((id, v) {
        if (v is num) out[id] = v;
      });
    }
    return out;
  }

  /// The most accounts one [balancesOf] call asks the server about.
  static const bulkBalanceLimit = 200;

  /// PROD-137: the credit of the accounts directly under the caller, in one answer — see [ChildrenCredit].
  Future<ChildrenCredit> childrenCredit({int limit = 8}) async {
    final r = await _api.get(Endpoints.balanceChildrenCredit, params: {'limit': limit});
    return _api.unwrap(r, (d) => ChildrenCredit.fromJson((d as Map).cast<String, dynamic>()));
  }

  Future<void> grant({required String destId, required num amount}) async {
    await _api.post(Endpoints.balanceGrant, data: {'destId': destId, 'amount': amount});
  }

  /// B-034: takes UNSPENT credit back from a direct child — the inverse a grant
  /// never had. The server refuses more than the child still holds and says how
  /// much that is, since money already turned into stock or sales cannot return.
  Future<void> reclaim({required String destId, required num amount}) async {
    await _api.post(Endpoints.balanceReclaim, data: {'destId': destId, 'amount': amount});
  }

  /// B-060 HQ oversight: Main Agents with unpriced stock.
  Future<List<UnpricedAgent>> unpricedAgents() async {
    final r = await _api.get(Endpoints.pricingUnpricedAgents);
    return _api.unwrap(r, (d) {
      final list = (d as List<dynamic>?) ?? const [];
      return list.map((e) => UnpricedAgent.fromJson(e as Map<String, dynamic>)).toList();
    });
  }

  Future<List<GrantRow>> grants({String? entityId}) async {
    final r = await _api.get(Endpoints.balanceGrants,
        params: {if (entityId != null && entityId.isNotEmpty) 'entityId': entityId});
    return _api.unwrap(r, (d) {
      final list = (d as List<dynamic>?) ?? const [];
      return list.map((e) => GrantRow.fromJson(e as Map<String, dynamic>)).toList();
    });
  }
}
