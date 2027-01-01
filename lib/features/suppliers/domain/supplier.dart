import 'package:flutter/material.dart';
import 'package:inteshar/features/entities/domain/entity.dart';

/// Whom we buy from at the moment of sale: Al-Rabiaa's cards (PROD-133), and Asiacell's top-ups and bundles through
/// Masal (PROD-057). Each has its own wallet, amounts, prices, items and sales, which never mix.
///
/// The screens (`nojoom_*`, named after the first of them) are the same for both. Every one of them, and both
/// repositories, must be told which supplier it is for: there is no default, so that a page of one can never read or
/// change the other's.
enum Supplier {
  rabiaa(id: 'NOJOOM', page: 'nojoom', icon: Icons.satellite_alt_outlined, selectedIcon: Icons.satellite_alt),
  asiacell(id: 'MASAL', page: 'asiacell', icon: Icons.sim_card_outlined, selectedIcon: Icons.sim_card);

  const Supplier({required this.id, required this.page, required this.icon, required this.selectedIcon});

  /// The server's name for it, on a category (`ProductDefinition.supplierId`) and in the price log.
  final String id;

  /// Its page in the app's addresses: `/hq/<page>` and `/agent1/<page>`.
  final String page;

  /// Its mark in the menu and on its pages, and the same one while its page is open.
  final IconData icon;
  final IconData selectedIcon;

  String get hqPage => '/hq/$page';
  String get agentPage => '/agent1/$page';

  /// Its line among the sections HQ opens to its users (`kHqSections`).
  String get hqSection => 'hq.${id.toLowerCase()}';

  /// The one the server calls [id]; null = none we know.
  static Supplier? byId(String? id) => values.where((s) => s.id == id).firstOrNull;

  /// The same call under this supplier's address. [rabiaas] is Al-Rabiaa's, as `Endpoints` has it.
  String at(String rabiaas) => switch (this) {
        rabiaa => rabiaas,
        asiacell => rabiaas
            .replaceFirst('/api/nojoom/', '/api/masal/')
            .replaceFirst(RegExp('^/api/supplier/(nojoom/)?'), '/api/supplier/masal/'),
      };

  /// Its list has a price and a stock for each governorate. Asiacell sells the same everywhere.
  bool get byGovernorate => this == rabiaa;

  /// It sells cards with a code. Asiacell's items go straight to the customer's number.
  bool get sellsCards => this == rabiaa;

  /// Whether the server sells this supplier's items at all; off, nothing of it is shown.
  bool onFor(Entity entity) => switch (this) {
        rabiaa => entity.suppliersEnabled,
        asiacell => entity.topUpsEnabled,
      };
}

/// The suppliers that are switched on for this account, in the order the pages show them.
List<Supplier> suppliersOf(Entity? entity) =>
    entity == null ? const [] : [for (final s in Supplier.values) if (s.onFor(entity)) s];
