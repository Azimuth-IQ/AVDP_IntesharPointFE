import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/suppliers/domain/supplier_models.dart';

/// Post-paid credit (Nojoom). Every account may owe up to the limit its parent set;
/// a Nojoom sale adds to the debt at every level, a payment the parent records lowers it.
class CreditRepository {
  final ApiClient _api;
  CreditRepository(this._api);

  /// [entityId] null = the caller's own account.
  Future<CreditAccount> account({String? entityId}) async {
    final r = await _api.get(Endpoints.credit, params: {
      'entityId': ?entityId,
    });
    return _api.unwrap(r, (d) => CreditAccount.fromJson((d as Map).cast<String, dynamic>()));
  }

  /// The caller's direct sub-accounts with their limits and debts.
  Future<List<CreditAccount>> children() async {
    final r = await _api.get(Endpoints.creditChildren);
    return _api.unwrap(r, (d) => ((d as List?) ?? const [])
        .map((e) => CreditAccount.fromJson((e as Map).cast<String, dynamic>()))
        .toList());
  }

  Future<CreditAccount> setLimit(String childId, double limit) async {
    final r = await _api.post(Endpoints.creditLimit, data: {'childId': childId, 'amount': limit});
    return _api.unwrap(r, (d) => CreditAccount.fromJson((d as Map).cast<String, dynamic>()));
  }

  Future<CreditAccount> recordPayment(String childId, double amount, {String? note}) async {
    final r = await _api.post(Endpoints.creditPayment, data: {
      'childId': childId,
      'amount': amount,
      if (note != null && note.isNotEmpty) 'note': note,
    });
    return _api.unwrap(r, (d) => CreditAccount.fromJson((d as Map).cast<String, dynamic>()));
  }

  /// Defaults to the current month on the server.
  Future<CreditStatement> statement({String? entityId}) async {
    final r = await _api.get(Endpoints.creditStatement, params: {
      'entityId': ?entityId,
    });
    return _api.unwrap(r, (d) => CreditStatement.fromJson((d as Map).cast<String, dynamic>()));
  }
}
