import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_agents_view.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_companies_view.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_overview_view.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_prices_view.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_report_view.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/empty_state.dart';
import 'package:inteshar/shared/widgets/responsive.dart';

/// HQ's page for Al-Rabiaa's cards (`/hq/nojoom`) — PROD-133, the owner's model of 25 Dec 2026: HQ's wallet there is
/// its inventory of these cards, main agents get amounts of it, a shop pays from its normal balance, and only HQ sets
/// the prices. Five tabs: the wallet and the connection, the companies and their cards, the prices, the main agents'
/// amounts, the accounts.
///
/// Asiacell's top-ups and bundles (`/hq/asiacell`, PROD-057) have the same page over their own wallet, prices and items.
class NojoomPage extends ConsumerStatefulWidget {
  final Supplier supplier;

  /// The tab a link opens (`/hq/nojoom?tab=prices`); none, or one there is not, opens the first.
  final String? tab;
  const NojoomPage({super.key, required this.supplier, this.tab});

  @override
  ConsumerState<NojoomPage> createState() => _NojoomPageState();
}

class _NojoomPageState extends ConsumerState<NojoomPage> {
  late String? _tab = widget.tab;

  @override
  Widget build(BuildContext context) {
    final s = NojoomStrings.of(context, widget.supplier);
    final supplier = widget.supplier;
    final on = suppliersOf(ref.watch(authStateProvider).signedIn?.entity).contains(supplier);
    final tabs = [
      ('overview', s.tabOverview),
      ('companies', s.tabCompanies),
      ('prices', s.tabPrices),
      ('agents', s.tabAgents),
      ('accounts', s.tabAccounts),
    ];
    final tab = tabs.any((t) => t.$1 == _tab) ? _tab : tabs.first.$1;
    void show(String t) => setState(() => _tab = t);
    return MaxWidthBox(
      child: Column(children: [
        PageHeader(eyebrow: s.eyebrow, title: s.title, subtitle: s.subtitle),
        if (on)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final (name, label) in tabs)
                  ChoiceChip(
                    key: ValueKey('nojoom-tab-$name'),
                    label: Text(label),
                    selected: name == tab,
                    onSelected: (_) => show(name),
                  ),
              ]),
            ),
          ),
        Expanded(
          child: !on
              ? EmptyState(message: s.off, icon: Icons.power_off_outlined)
              : switch (tab) {
                  'companies' => NojoomCompaniesView(supplier: supplier, onOpenTab: show),
                  'prices' => NojoomPricesView(supplier: supplier),
                  'agents' => NojoomAgentsView(supplier: supplier),
                  'accounts' => NojoomAccountsView(supplier: supplier),
                  _ => NojoomOverviewView(supplier: supplier, onOpenTab: show),
                },
        ),
      ]),
    );
  }
}
