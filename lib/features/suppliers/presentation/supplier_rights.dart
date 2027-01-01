import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';

/// The four parts HQ's page of a supplier is changed in, each behind a permission of its own. Whoever may open the page
/// reads all of it.
enum SupplierPart {
  cards(Capability.MANAGE_CATALOG),
  companies(Capability.MANAGE_COMPANIES),
  prices(Capability.MANAGE_PRICING),
  amounts(Capability.CREATE_TRANSACTIONS);

  const SupplierPart(this.needs);
  final Capability needs;
}

extension SupplierRights on WidgetRef {
  /// Whether whoever is signed in may change [part] of [supplier]'s page: the permission, and the button HQ opened to a
  /// user of its own (PROD-204: `hq.nojoom.cards`, `hq.masal.prices`…).
  bool mayChange(Supplier supplier, SupplierPart part) =>
      (read(authStateProvider).signedIn?.can({part.needs}) ?? false) && shows('${supplier.hqSection}.${part.name}');
}
