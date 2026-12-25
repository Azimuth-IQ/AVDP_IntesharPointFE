import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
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
class NojoomPage extends ConsumerStatefulWidget {
  /// The tab a link opens (`/hq/nojoom?tab=prices`); none, or one there is not, opens the first.
  final String? tab;
  const NojoomPage({super.key, this.tab});

  @override
  ConsumerState<NojoomPage> createState() => _NojoomPageState();
}

class _NojoomPageState extends ConsumerState<NojoomPage> {
  late String? _tab = widget.tab;

  @override
  Widget build(BuildContext context) {
    final s = NojoomStrings.of(context);
    final on = ref.watch(authStateProvider).signedIn?.entity.suppliersEnabled ?? false;
    final tabs = [
      ('overview', s.tabOverview),
      ('companies', s.tabCompanies),
      ('prices', s.tabPrices),
      ('agents', s.tabAgents),
      ('accounts', s.tabAccounts),
    ];
    final tab = tabs.any((t) => t.$1 == _tab) ? _tab : tabs.first.$1;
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
                    onSelected: (_) => setState(() => _tab = name),
                  ),
              ]),
            ),
          ),
        Expanded(
          child: !on
              ? EmptyState(message: s.off, icon: Icons.power_off_outlined)
              : switch (tab) {
                  'companies' => const NojoomCompaniesView(),
                  'prices' => const NojoomPricesView(),
                  'agents' => const NojoomAgentsView(),
                  'accounts' => const NojoomAccountsView(),
                  _ => NojoomOverviewView(onOpenTab: (t) => setState(() => _tab = t)),
                },
        ),
      ]),
    );
  }
}
