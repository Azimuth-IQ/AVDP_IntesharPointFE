import 'package:dio/dio.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/suppliers/domain/supplier_models.dart';

/// HQ's connection to the supplier (`/api/supplier/**`). HQ-only server-side.
///
/// Asiacell's (PROD-057) has the same calls under its own address ([Supplier.at]), without the offers by governorate,
/// the monthly check against the supplier's list, and the simulator.
class SupplierRepository {
  final ApiClient _api;
  final Supplier supplier;
  SupplierRepository(this._api, this.supplier);

  Future<Response<dynamic>> _get(String path, {Map<String, dynamic>? params}) => _api.get(supplier.at(path), params: params);
  Future<Response<dynamic>> _post(String path, {dynamic data, Map<String, dynamic>? params}) =>
      _api.post(supplier.at(path), data: data, params: params);

  static SupplierStatus _status(Object? d) => SupplierStatus.fromJson((d as Map).cast<String, dynamic>());

  Future<SupplierStatus> status() async {
    final r = await _get(Endpoints.supplierStatus);
    return _api.unwrap(r, _status);
  }

  /// Off = no shop sees the supplier's cards; every amount and price stays.
  Future<SupplierStatus> setConnected(bool on) => _set(Endpoints.supplierConnection, {'connected': on});

  /// Asks the supplier now; the answer also carries the start of our key.
  Future<SupplierStatus> test() => _set(Endpoints.supplierTest, null);

  /// HQ adds to the wallet it keeps by hand.
  Future<SupplierStatus> addToWallet(double amount) => _set(Endpoints.supplierWalletAdd, {'amount': amount});

  /// HQ takes off the wallet it keeps by hand; refused under what its main agents hold.
  Future<SupplierStatus> takeOffWallet(double amount) => _set(Endpoints.supplierWalletTakeOff, {'amount': amount});

  /// Which wallet HQ goes by: the amount it types, or ours at the supplier.
  Future<SupplierStatus> useWallet({required bool typed}) => _set(Endpoints.supplierWalletUse, {'typed': typed});

  /// HQ is told when the wallet falls below [amount]; null removes it.
  Future<SupplierStatus> setLowBelow(double? amount) => _set(Endpoints.supplierLowBelow, {'amount': amount});

  Future<SupplierStatus> _set(String path, Map<String, dynamic>? body) async {
    final r = await _post(path, data: body);
    return _api.unwrap(r, _status);
  }

  /// Pulls the supplier's catalog now; returns how many offers it saw.
  Future<int> sync() async {
    final r = await _post(Endpoints.supplierSync);
    return _api.unwrap(r, (d) => (d as num?)?.toInt() ?? 0);
  }

  /// Sells one of the supplier's offers as our card [sku] in [governorate] (null = in every governorate).
  Future<void> map(String offerId, String sku, String? governorate) async {
    final r = await _post(Endpoints.supplierOfferMap, data: {
      'offerId': offerId,
      'sku': sku,
      'governorate': governorate,
    });
    _api.unwrap(r, (_) => null);
  }

  /// Our shops stop selling this offer; the catalog sync does not put it back.
  Future<void> unmap(String offerId) async {
    final r = await _post(Endpoints.supplierOfferUnmap, data: {'offerId': offerId});
    _api.unwrap(r, (_) => null);
  }

  /// [status] null = all, `REVIEW` = everything that needs HQ.
  Future<List<SupplierOrder>> orders({String? status}) async {
    final r = await _get(Endpoints.supplierOrders, params: {
      'status': ?status,
      'limit': 200,
    });
    return _api.unwrap(r, (d) => ((d as List?) ?? const [])
        .map((e) => SupplierOrder.fromJson((e as Map).cast<String, dynamic>()))
        .toList());
  }

  /// DELIVER with the [code] the supplier gave HQ (Asiacell has none: [serial] is Masal's number for the sale), REFUND
  /// once the supplier refunded, or SETTLED: HQ put right a sale that went through after its money had gone back.
  Future<void> resolve(String orderId, {required String action, String? code, String? serial, String? note}) async {
    final r = await _post(Endpoints.supplierOrderResolve(orderId), data: {
      'action': action,
      'code': ?code,
      'serial': ?serial,
      if (note != null && note.isNotEmpty) 'note': note,
    });
    _api.unwrap(r, (_) => null);
  }

  /// [month] yyyy-MM (Baghdad); null = this month.
  Future<SupplierStatement> statement({String? month}) async {
    final r = await _get(Endpoints.supplierStatement, params: {'month': ?month});
    return _api.unwrap(r, (d) => SupplierStatement.fromJson((d as Map).cast<String, dynamic>()));
  }

  /// Reads the month's days from the supplier again in the background; returns the statement as it stands.
  Future<SupplierStatement> refreshStatement({String? month}) async {
    final r = await _post(Endpoints.supplierStatementRefresh, params: {'month': ?month});
    return _api.unwrap(r, (d) => SupplierStatement.fromJson((d as Map).cast<String, dynamic>()));
  }

  /// Asks the supplier again about every unconfirmed sale. The server does the same by itself every minute.
  Future<SupplierCheck> reconcile() async {
    final r = await _post(Endpoints.supplierReconcile);
    return _api.unwrap(r, (d) => SupplierCheck.fromJson(((d as Map?) ?? const {}).cast<String, dynamic>()));
  }

  Future<SimulatorState> simulator() async {
    final r = await _get(Endpoints.supplierSimulator);
    return _api.unwrap(r, (d) => SimulatorState.fromJson((d as Map).cast<String, dynamic>()));
  }

  Future<SimulatorState> setFaults({
    String hold = 'NONE',
    String purchase = 'NONE',
    String bein = 'NONE',
    int remaining = 1,
    int latencyMs = 0,
    bool down = false,
  }) async {
    final r = await _post(Endpoints.supplierSimulatorFaults, data: {
      'hold': hold,
      'purchase': purchase,
      'bein': bein,
      'remaining': remaining,
      'latencyMs': latencyMs,
      'down': down,
    });
    return _api.unwrap(r, (d) => SimulatorState.fromJson((d as Map).cast<String, dynamic>()));
  }

  /// Simulator: the supplier's team refunds a card (a refund row in their list).
  Future<SimulatorState> simulateRefund(String cardId) async {
    final r = await _post(Endpoints.supplierSimulatorRefund, data: {'cardId': cardId});
    return _api.unwrap(r, (d) => SimulatorState.fromJson((d as Map).cast<String, dynamic>()));
  }

  /// Simulator (PROD-133): give the test account a prepaid wallet — `limited` | `open` — or none.
  Future<SimulatorState> setSimulatorWallet({required String type, double balance = 0}) async {
    final r = await _post(Endpoints.supplierSimulatorWallet, data: {'type': type, 'balance': balance});
    return _api.unwrap(r, (d) => SimulatorState.fromJson((d as Map).cast<String, dynamic>()));
  }

  Future<SimulatorState> resetSimulator() async {
    final r = await _post(Endpoints.supplierSimulatorReset);
    return _api.unwrap(r, (d) => SimulatorState.fromJson((d as Map).cast<String, dynamic>()));
  }
}
