import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';

/// The Nojoom balance (PROD-133, 22 Dec 2026). Nojoom cards are paid from a balance handed down the network —
/// HQ → main agent → sub-agent → shop, each to its own direct accounts — and a sale takes its price from the
/// selling shop's own balance. Only HQ sets Nojoom prices, publishes cards and takes balance back.
class NojoomRepository {
  final ApiClient _api;
  NojoomRepository(this._api);

  Map<String, dynamic> _map(Object? d) => ((d as Map?) ?? const {}).cast<String, dynamic>();

  Future<NojoomMe> me() async {
    final r = await _api.get(Endpoints.nojoomMe);
    return _api.unwrap(r, (d) => NojoomMe.fromJson(_map(d)));
  }

  /// The direct accounts of the caller ([entityId] null) or of one under it, with their balances.
  Future<List<NojoomChild>> children({String? entityId}) async {
    final r = await _api.get(Endpoints.nojoomChildren, params: {'entityId': ?entityId});
    return _api.unwrap(r, (d) => ((d as List?) ?? const [])
        .map((e) => NojoomChild.fromJson((e as Map).cast<String, dynamic>()))
        .toList());
  }

  Future<void> grant(String destId, double amount) async {
    final r = await _api.post(Endpoints.nojoomGrant, data: {'destId': destId, 'amount': amount});
    _api.unwrap(r, (_) {});
  }

  /// HQ only: unspent balance goes back to the account's own parent.
  Future<void> takeBack(String destId, double amount) async {
    final r = await _api.post(Endpoints.nojoomTakeBack, data: {'destId': destId, 'amount': amount});
    _api.unwrap(r, (_) {});
  }

  Future<NojoomHqAccount> setCeiling(double amount) async {
    final r = await _api.post(Endpoints.nojoomCeiling, data: {'amount': amount});
    return _api.unwrap(r, (d) => NojoomHqAccount.fromJson(_map(d)));
  }

  /// [from] / [to] are Baghdad days (yyyy-MM-dd); the server defaults to this month.
  Future<List<NojoomMoveRow>> moves({String? entityId, String? from, String? to}) async {
    final r = await _api.get(Endpoints.nojoomMoves, params: {'entityId': ?entityId, 'from': ?from, 'to': ?to});
    return _api.unwrap(r, (d) => ((d as List?) ?? const [])
        .map((e) => NojoomMoveRow.fromJson((e as Map).cast<String, dynamic>()))
        .toList());
  }

  Future<NojoomPricePage> prices({String? entityId}) async {
    final r = await _api.get(Endpoints.nojoomPrices, params: {'entityId': ?entityId});
    return _api.unwrap(r, (d) => NojoomPricePage.fromJson(_map(d)));
  }

  /// HQ: every main agent and sub-agent with the prices HQ gave it.
  Future<List<NojoomPricedAccount>> priceAccounts() async {
    final r = await _api.get(Endpoints.nojoomPriceAccounts);
    return _api.unwrap(r, (d) => ((d as List?) ?? const [])
        .map((e) => NojoomPricedAccount.fromJson((e as Map).cast<String, dynamic>()))
        .toList());
  }

  /// Returns how many of the saved prices are below what Nojoom charges us, and the page as it is now.
  Future<({int below, NojoomPricePage page})> setPrices(String entityId, List<NojoomPriceIn> prices) async {
    final r = await _api.post(Endpoints.nojoomPrices, data: {
      'entityId': entityId,
      'prices': [for (final p in prices) p.toJson()],
    });
    return _api.unwrap(r, (d) {
      final m = _map(d);
      return (
        below: (m['belowVendorPrice'] as num?)?.toInt() ?? 0,
        page: NojoomPricePage.fromJson(((m['page'] as Map?) ?? const {}).cast<String, dynamic>()),
      );
    });
  }

  /// The account follows the level above again for every card (HQ: Nojoom's public prices).
  Future<NojoomPricePage> syncPrices(String entityId) async {
    final r = await _api.post(Endpoints.nojoomPricesSync, data: {'entityId': entityId});
    return _api.unwrap(r, (d) => NojoomPricePage.fromJson(_map(d)));
  }

  Future<NojoomCards> cards() async {
    final r = await _api.get(Endpoints.nojoomCards);
    return _api.unwrap(r, (d) => NojoomCards.fromJson(_map(d)));
  }

  Future<void> publish(String sku, bool published) async {
    final r = await _api.post(Endpoints.nojoomPublish, data: {'sku': sku, 'published': published});
    _api.unwrap(r, (_) {});
  }

  Future<NojoomReport> report({String? entityId, String? from, String? to}) async {
    final r = await _api.get(Endpoints.nojoomReport, params: {'entityId': ?entityId, 'from': ?from, 'to': ?to});
    return _api.unwrap(r, (d) => NojoomReport.fromJson(_map(d)));
  }
}
