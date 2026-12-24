import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/suppliers/domain/supplier_models.dart';

/// HQ supplier desk (`/api/supplier/**`). HQ-only server-side.
class SupplierRepository {
  final ApiClient _api;
  SupplierRepository(this._api);

  Future<SupplierStatus> status() async {
    final r = await _api.get(Endpoints.supplierStatus);
    return _api.unwrap(r, (d) => SupplierStatus.fromJson((d as Map).cast<String, dynamic>()));
  }

  /// Pulls the supplier's catalog now; returns how many offers it saw.
  Future<int> sync() async {
    final r = await _api.post(Endpoints.supplierSync);
    return _api.unwrap(r, (d) => (d as num?)?.toInt() ?? 0);
  }

  /// Sells one of Nojoom's offers as our card [sku] in [governorate] (null = in every governorate).
  Future<void> map(String offerId, String sku, String? governorate) async {
    final r = await _api.post(Endpoints.supplierOfferMap, data: {
      'offerId': offerId,
      'sku': sku,
      'governorate': governorate,
    });
    _api.unwrap(r, (_) => null);
  }

  /// Our shops stop selling this offer; the catalog sync does not put it back.
  Future<void> unmap(String offerId) async {
    final r = await _api.post(Endpoints.supplierOfferUnmap, data: {'offerId': offerId});
    _api.unwrap(r, (_) => null);
  }

  /// [status] null = all, `REVIEW` = everything that needs HQ.
  Future<List<SupplierOrder>> orders({String? status}) async {
    final r = await _api.get(Endpoints.supplierOrders, params: {
      'status': ?status,
      'limit': 200,
    });
    return _api.unwrap(r, (d) => ((d as List?) ?? const [])
        .map((e) => SupplierOrder.fromJson((e as Map).cast<String, dynamic>()))
        .toList());
  }

  /// DELIVER with the code the supplier gave HQ, or REFUND once the supplier refunded.
  Future<void> resolve(String orderId, {required String action, String? code, String? note}) async {
    final r = await _api.post(Endpoints.supplierOrderResolve(orderId), data: {
      'action': action,
      'code': ?code,
      if (note != null && note.isNotEmpty) 'note': note,
    });
    _api.unwrap(r, (_) => null);
  }

  /// [month] yyyy-MM (Baghdad); null = this month.
  Future<SupplierStatement> statement({String? month}) async {
    final r = await _api.get(Endpoints.supplierStatement, params: {'month': ?month});
    return _api.unwrap(r, (d) => SupplierStatement.fromJson((d as Map).cast<String, dynamic>()));
  }

  /// Reads the month's days from Nojoom again in the background; returns the statement as it stands.
  Future<SupplierStatement> refreshStatement({String? month}) async {
    final r = await _api.post(Endpoints.supplierStatementRefresh, params: {'month': ?month});
    return _api.unwrap(r, (d) => SupplierStatement.fromJson((d as Map).cast<String, dynamic>()));
  }

  /// Asks Nojoom again about every unconfirmed sale. The server does the same by itself every minute.
  Future<SupplierCheck> reconcile() async {
    final r = await _api.post(Endpoints.supplierReconcile);
    return _api.unwrap(r, (d) => SupplierCheck.fromJson(((d as Map?) ?? const {}).cast<String, dynamic>()));
  }

  Future<SimulatorState> simulator() async {
    final r = await _api.get(Endpoints.supplierSimulator);
    return _api.unwrap(r, (d) => SimulatorState.fromJson((d as Map).cast<String, dynamic>()));
  }

  Future<SimulatorState> setFaults({
    String hold = 'NONE',
    String purchase = 'NONE',
    String bein = 'NONE',
    int remaining = 1,
    int latencyMs = 0,
  }) async {
    final r = await _api.post(Endpoints.supplierSimulatorFaults, data: {
      'hold': hold,
      'purchase': purchase,
      'bein': bein,
      'remaining': remaining,
      'latencyMs': latencyMs,
    });
    return _api.unwrap(r, (d) => SimulatorState.fromJson((d as Map).cast<String, dynamic>()));
  }

  /// Simulator: Nojoom's team refunds a card (a refund row in their list).
  Future<SimulatorState> simulateRefund(String cardId) async {
    final r = await _api.post(Endpoints.supplierSimulatorRefund, data: {'cardId': cardId});
    return _api.unwrap(r, (d) => SimulatorState.fromJson((d as Map).cast<String, dynamic>()));
  }

  /// Simulator (PROD-133): give the test account a prepaid wallet — `limited` | `open` — or none.
  Future<SimulatorState> setSimulatorWallet({required String type, double balance = 0}) async {
    final r = await _api.post(Endpoints.supplierSimulatorWallet, data: {'type': type, 'balance': balance});
    return _api.unwrap(r, (d) => SimulatorState.fromJson((d as Map).cast<String, dynamic>()));
  }

  Future<SimulatorState> resetSimulator() async {
    final r = await _api.post(Endpoints.supplierSimulatorReset);
    return _api.unwrap(r, (d) => SimulatorState.fromJson((d as Map).cast<String, dynamic>()));
  }
}
