import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/suppliers/data/nojoom_repository.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/suppliers/presentation/asiacell_items.dart';
import 'package:inteshar/features/suppliers/presentation/asiacell_strings.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_moves_sheet.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_report_view.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_widgets.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/empty_state.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';
import 'package:inteshar/shared/widgets/responsive.dart';

/// A main agent's Al-Rabiaa page (`/agent1/nojoom`, PROD-133), read only: what HQ gave it and what is left, each card's
/// price, and what was sold. HQ alone changes any of it. Asiacell's top-ups and bundles (`/agent1/asiacell`, PROD-057)
/// have the same page.
class NojoomMinePage extends ConsumerStatefulWidget {
  final Supplier supplier;
  const NojoomMinePage({super.key, required this.supplier});

  @override
  ConsumerState<NojoomMinePage> createState() => _NojoomMinePageState();
}

class _NojoomMinePageState extends ConsumerState<NojoomMinePage> {
  NojoomMe? _me;
  List<NojoomMyPrice> _prices = const [];

  /// Asiacell's families, in the order the shops see them.
  List<NojoomGroup> _groups = const [];
  Object? _error;
  bool _loading = true;

  /// Pulling to refresh reads the report again too.
  int _round = 0;

  NojoomRepository get _repo => NojoomRepository(ref.read(apiClientProvider), widget.supplier);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final me = await _repo.me();
      final prices = me.enabled ? await _repo.myPrices() : const <NojoomMyPrice>[];
      final groups =
          me.enabled && widget.supplier == Supplier.asiacell ? await _repo.groups() : const <NojoomGroup>[];
      if (!mounted) return;
      setState(() {
        _me = me;
        _prices = prices;
        _groups = groups;
        _loading = false;
        _round++;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = NojoomStrings.of(context, widget.supplier);
    final me = _me;
    return MaxWidthBox(
      child: Column(children: [
        PageHeader(eyebrow: s.eyebrow, title: s.title, subtitle: s.mineSubtitle),
        Expanded(
          child: me == null
              ? (_loading ? const Center(child: CircularProgressIndicator()) : ErrorState(error: _error!, onRetry: _load))
              : !me.enabled
                  ? EmptyState(message: s.off, icon: Icons.power_off_outlined)
                  : RefreshIndicator(onRefresh: _load, child: _body(s, me.agent ?? const NojoomAmount())),
        ),
      ]),
    );
  }

  Widget _body(NojoomStrings s, NojoomAmount a) {
    final cards = <String, List<NojoomMyPrice>>{};
    for (final p in _prices) {
      cards.putIfAbsent(p.sku, () => []).add(p);
    }
    final reports = ref.watch(authStateProvider).signedIn?.can({Capability.VIEW_REPORTS}) ?? false;
    return ListView(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 32),
      children: [
        _amountCard(s, a),
        const SizedBox(height: 16),
        if (s is AsiacellStrings && _prices.isNotEmpty) ...[
          SectionLabel(s.minePrices),
          AsiacellParts<NojoomMyPrice>(
            parts: asiacellSections(_prices, kindOf: (p) => p.kind, groups: _groups, words: s),
            line: (p) => s.itemsN(p.items.length),
            item: (p) => _item(s, p),
          ),
        ] else
          InkCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SectionLabel(s.minePrices, padding: const EdgeInsets.only(bottom: 4)),
              if (cards.isEmpty)
                Text(s.notOpened, style: IntesharType.sans(14, color: Theme.of(context).colorScheme.onSurface))
              else
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: AdaptiveColumns(
                    minColumnWidth: 400,
                    maxColumns: 2,
                    spacing: 32,
                    children: [for (final rows in cards.values) _card(s, rows)],
                  ),
                ),
            ]),
          ),
        if (reports) ...[
          const SizedBox(height: 24),
          SectionLabel(s.report),
          NojoomReportSection(key: ValueKey(_round), supplier: widget.supplier, mine: true),
        ],
      ],
    );
  }

  Widget _amountCard(NojoomStrings s, NojoomAmount a) {
    final cs = Theme.of(context).colorScheme;
    String money(double v) => Formatters.iqdOf(context, v);
    return InkCard(
      key: const ValueKey('nojoom-mine'),
      ruleColor: a.left <= 0 && !a.wholeWallet ? context.status.warn : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(
          a.wholeWallet ? s.mineWhole : s.mineLeft,
          padding: EdgeInsets.zero,
          trailing: TextButton(
            onPressed: () => showNojoomMoves(context,
                supplier: widget.supplier, title: s.title, mine: true, load: (from, to) => _repo.myMoves(from: from, to: to)),
            child: Text(s.moves),
          ),
        ),
        if (!a.wholeWallet)
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(money(a.left),
                key: const ValueKey('nojoom-mine-left'),
                style: IntesharType.mono(28, color: cs.onSurface, w: FontWeight.w800)),
          ),
        const SizedBox(height: 8),
        Wrap(spacing: 24, runSpacing: 8, children: [
          NojoomFigure(s.givenTotal, money(a.given)),
          NojoomFigure(s.used, money(a.used)),
        ]),
        const SizedBox(height: 8),
        Text(s.mineHelp, style: IntesharType.sans(13, color: cs.onSurfaceVariant)),
      ]),
    );
  }

  /// Asiacell: an item and its price, the same everywhere.
  Widget _item(AsiacellStrings s, NojoomMyPrice p) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      key: ValueKey('nojoom-mine-${p.sku}'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            OwnDirectionText(p.name.isEmpty ? p.sku : p.name,
                style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
            if (!p.inStock) Text(s.paused, style: IntesharType.sans(12, color: context.status.warn, w: FontWeight.w700)),
          ]),
        ),
        const SizedBox(width: 12),
        Text(p.price == null ? s.notPriced : Formatters.money(p.price!),
            style: IntesharType.mono(14, color: cs.onSurface, w: FontWeight.w700)),
      ]),
    );
  }

  /// One card's price in each governorate.
  Widget _card(NojoomStrings s, List<NojoomMyPrice> rows) {
    final cs = Theme.of(context).colorScheme;
    final first = rows.first;
    return Column(key: ValueKey('nojoom-mine-${first.sku}'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      OwnDirectionText(first.name.isEmpty ? first.sku : first.name,
          style: IntesharType.sans(15, color: cs.onSurface, w: FontWeight.w800)),
      NojoomTable(head: [s.governorate, s.price], lines: [
        for (final r in rows)
          [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.gov(r.governorate), style: IntesharType.sans(13, color: cs.onSurface, w: FontWeight.w700)),
              if (!r.inStock)
                Text(s.soldOut, style: IntesharType.sans(12, color: context.status.warn, w: FontWeight.w700)),
            ]),
            NojoomTable.price(context, r.price, none: s.notPriced),
          ],
      ]),
    ]);
  }
}
