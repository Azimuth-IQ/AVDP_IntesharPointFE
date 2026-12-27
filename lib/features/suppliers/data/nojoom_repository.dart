import 'package:dio/dio.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';

/// Al-Rabiaa's cards (PROD-133, the owner's model of 25 Dec 2026). HQ gives main agents amounts of its wallet, opens
/// the API's companies and sets every price; a main agent only reads its own part. Shops and sub-agents have nothing
/// here: they pay from their normal balance.
///
/// Asiacell's top-ups and bundles (PROD-057) have the same calls under their own address: see [Supplier.at].
class NojoomRepository {
  final ApiClient _api;
  final Supplier supplier;
  NojoomRepository(this._api, this.supplier);

  Future<Response<dynamic>> _get(String path, {Map<String, dynamic>? params}) => _api.get(supplier.at(path), params: params);
  Future<Response<dynamic>> _post(String path, {dynamic data}) => _api.post(supplier.at(path), data: data);

  static Map<String, dynamic> _map(Object? d) => ((d as Map?) ?? const {}).cast<String, dynamic>();
  static List<T> _list<T>(Object? d, T Function(Map<String, dynamic>) f) =>
      ((d as List?) ?? const []).map((e) => f((e as Map).cast<String, dynamic>())).toList();

  Future<NojoomMe> me() async {
    final r = await _get(Endpoints.nojoomMe);
    return _api.unwrap(r, (d) => NojoomMe.fromJson(_map(d)));
  }

  // ── A main agent, reading its own part ─────────────────────────────────────

  Future<List<NojoomMove>> myMoves({String? from, String? to}) async {
    final r = await _get(Endpoints.nojoomMyMoves, params: {'from': ?from, 'to': ?to});
    return _api.unwrap(r, (d) => _list(d, NojoomMove.fromJson));
  }

  Future<List<NojoomMyPrice>> myPrices() async {
    final r = await _get(Endpoints.nojoomMyPrices);
    return _api.unwrap(r, (d) => _list(d, NojoomMyPrice.fromJson));
  }

  Future<NojoomReport> myReport({String? from, String? to}) async {
    final r = await _get(Endpoints.nojoomMyReport, params: {'from': ?from, 'to': ?to});
    return _api.unwrap(r, (d) => NojoomReport.fromJson(_map(d)));
  }

  // ── HQ: the main agents' amounts ───────────────────────────────────────────

  Future<List<NojoomAgent>> agents() async {
    final r = await _get(Endpoints.nojoomAgents);
    return _api.unwrap(r, (d) => _list(d, NojoomAgent.fromJson));
  }

  Future<NojoomAmount> give(String entityId, double amount) =>
      _amount(Endpoints.nojoomGive, {'entityId': entityId, 'amount': amount});

  /// Only what the agent has not used comes back.
  Future<NojoomAmount> takeBack(String entityId, double amount) =>
      _amount(Endpoints.nojoomTakeBack, {'entityId': entityId, 'amount': amount});

  /// Whether the agent's shops sell from the whole wallet, with no amount to give.
  Future<NojoomAmount> setWholeWallet(String entityId, bool on) =>
      _amount(Endpoints.nojoomWhole, {'entityId': entityId, 'on': on});

  Future<NojoomAmount> _amount(String path, Map<String, dynamic> body) async {
    final r = await _post(path, data: body);
    return _api.unwrap(r, (d) => NojoomAmount.fromJson(_map(d)));
  }

  /// [from] / [to] are Baghdad days (yyyy-MM-dd); the server defaults to this month. No [entityId] = every agent.
  Future<List<NojoomMove>> moves({String? entityId, String? from, String? to}) async {
    final r = await _get(Endpoints.nojoomMoves, params: {'entityId': ?entityId, 'from': ?from, 'to': ?to});
    return _api.unwrap(r, (d) => _list(d, NojoomMove.fromJson));
  }

  // ── HQ: prices ─────────────────────────────────────────────────────────────

  /// No [entityId] = HQ's own page: the numbers for everyone.
  Future<NojoomPricePage> prices({String? entityId}) async {
    final r = await _get(Endpoints.nojoomPrices, params: {'entityId': ?entityId});
    return _api.unwrap(r, (d) => NojoomPricePage.fromJson(_map(d)));
  }

  /// Every main agent and sub-agent with the prices HQ gave it.
  Future<List<NojoomPricedAccount>> priceAccounts() async {
    final r = await _get(Endpoints.nojoomPriceAccounts);
    return _api.unwrap(r, (d) => _list(d, NojoomPricedAccount.fromJson));
  }

  /// Every price that loses money now.
  Future<List<NojoomLoss>> losses() async {
    final r = await _get(Endpoints.nojoomPriceLosses);
    return _api.unwrap(r, (d) => _list(d, NojoomLoss.fromJson));
  }

  Future<NojoomPricePage> setPrices(String entityId, List<NojoomPriceIn> prices) async {
    final r = await _post(Endpoints.nojoomPrices, data: {
      'entityId': entityId,
      'prices': [for (final p in prices) p.toJson()],
    });
    return _api.unwrap(r, (d) => NojoomPricePage.fromJson(_map(d)));
  }

  /// The account follows the level above again for every card (HQ: the public prices).
  Future<NojoomPricePage> syncPrices(String entityId) async {
    final r = await _post(Endpoints.nojoomPricesSync, data: {'entityId': entityId});
    return _api.unwrap(r, (d) => NojoomPricePage.fromJson(_map(d)));
  }

  // ── HQ: companies and cards ────────────────────────────────────────────────

  Future<List<NojoomCompany>> companies() async {
    final r = await _get(Endpoints.nojoomCompanies);
    return _api.unwrap(r, (d) => _list(d, NojoomCompany.fromJson));
  }

  /// Opens the company [key] to every main agent (`ALL`), to [agentIds] (`SOME`) or to none (`NONE`), under our company
  /// [companyId] — or a new one named [newName].
  Future<List<NojoomCompany>> openCompany(
    String key, {
    required String open,
    List<String> agentIds = const [],
    String? companyId,
    String? newName,
  }) async {
    final r = await _post(Endpoints.nojoomCompanyOpen, data: {
      'key': key,
      'open': open,
      'agentIds': agentIds,
      'companyId': ?companyId,
      'newName': ?newName,
    });
    return _api.unwrap(r, (d) => _list(d, NojoomCompany.fromJson));
  }

  Future<NojoomCards> cards() async {
    final r = await _get(Endpoints.nojoomCards);
    return _api.unwrap(r, (d) => NojoomCards.fromJson(_map(d)));
  }

  Future<NojoomCards> publish(String sku, bool published) =>
      _cards(Endpoints.nojoomPublish, {'sku': sku, 'published': published});

  /// Moves a card to one of the API's companies ([key]), or to one of ours by hand ([companyId], or a new [newName]).
  Future<NojoomCards> moveCard(String sku, {String? key, String? companyId, String? newName}) =>
      _cards(Endpoints.nojoomCardCompany, {'sku': sku, 'key': ?key, 'companyId': ?companyId, 'newName': ?newName});

  /// Our uploaded card [stockSku] is sold first, until it runs out; '' = none.
  Future<NojoomCards> setStockFirst(String sku, String stockSku) =>
      _cards(Endpoints.nojoomStockFirst, {'sku': sku, 'stockSku': stockSku});

  /// Asiacell only: the families its bundles come in, in the order the shops see them.
  Future<List<NojoomGroup>> groups() async {
    final r = await _get(Endpoints.masalGroups);
    return _api.unwrap(r, (d) => _list(d, NojoomGroup.fromJson));
  }

  /// HQ names a family, gives it a picture or moves it. What is left out stays as it is; an empty text goes back to
  /// the supplier's own name, or to no picture.
  Future<List<NojoomGroup>> setGroup(String key, {String? name, String? imageUrl, int? place}) async {
    final r = await _post(Endpoints.masalGroups, data: {'key': key, 'name': ?name, 'imageUrl': ?imageUrl, 'place': ?place});
    return _api.unwrap(r, (d) => _list(d, NojoomGroup.fromJson));
  }

  Future<NojoomCards> _cards(String path, Map<String, dynamic> body) async {
    final r = await _post(path, data: body);
    return _api.unwrap(r, (d) => NojoomCards.fromJson(_map(d)));
  }

  /// No [entityId] = HQ's own report.
  Future<NojoomReport> report({String? entityId, String? from, String? to}) async {
    final r = await _get(Endpoints.nojoomReport, params: {'entityId': ?entityId, 'from': ?from, 'to': ?to});
    return _api.unwrap(r, (d) => NojoomReport.fromJson(_map(d)));
  }
}
