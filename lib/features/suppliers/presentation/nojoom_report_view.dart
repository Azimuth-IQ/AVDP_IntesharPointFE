import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/suppliers/data/nojoom_repository.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_widgets.dart';
import 'package:inteshar/features/suppliers/presentation/supplier_statement_card.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/empty_state.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';
import 'package:inteshar/shared/widgets/responsive.dart';
import 'package:inteshar/shared/widgets/sheet_frame.dart';

/// HQ's accounts with Al-Rabiaa (PROD-133): what its cards brought in, and the month checked against Al-Rabiaa's own
/// list. Of Asiacell (PROD-057) only the first: every sale is settled with Masal by its own number.
class NojoomAccountsView extends StatefulWidget {
  final Supplier supplier;
  const NojoomAccountsView({super.key, required this.supplier});

  @override
  State<NojoomAccountsView> createState() => _NojoomAccountsViewState();
}

class _NojoomAccountsViewState extends State<NojoomAccountsView> {
  /// A refund given from the monthly check changes the report too: a new number reads it again.
  int _round = 0;

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 32),
        children: [
          NojoomReportSection(key: ValueKey(_round), supplier: widget.supplier),
          if (widget.supplier == Supplier.rabiaa) ...[
            const SizedBox(height: 24),
            SupplierStatementCard(onChanged: () => setState(() => _round++)),
          ],
        ],
      );
}

/// One main agent's report, over the page HQ asked for it from.
Future<void> showNojoomReport(BuildContext context,
        {required Supplier supplier, required String entityId, required String name}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SheetFrame(
        title: NojoomStrings.of(ctx, supplier).report,
        subtitle: name,
        child: NojoomReportSection(supplier: supplier, entityId: entityId),
      ),
    );

/// What was sold of a supplier's in a period: of HQ, of one main agent ([entityId]), or of the main agent that is signed in
/// ([mine]). HQ reads the difference here — what the shops paid less what the supplier charged — for each main agent and
/// each of its cards, «5 cards × 3,000 = 15,000», and settles it with the agent outside the system (the owner, 26 Dec
/// 2026). A main agent reads what its shops sold and paid, never the difference.
class NojoomReportSection extends ConsumerStatefulWidget {
  final Supplier supplier;
  final String? entityId;
  final bool mine;
  const NojoomReportSection({super.key, required this.supplier, this.entityId, this.mine = false});

  @override
  ConsumerState<NojoomReportSection> createState() => _NojoomReportSectionState();
}

class _NojoomReportSectionState extends ConsumerState<NojoomReportSection> {
  NojoomPeriod _period = NojoomPeriod.thisMonth;
  NojoomReport? _report;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final asked = _period;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = NojoomRepository(ref.read(apiClientProvider), widget.supplier);
      final days = nojoomPeriodDays(asked);
      final r = widget.mine
          ? await repo.myReport(from: days.from, to: days.to)
          : await repo.report(entityId: widget.entityId, from: days.from, to: days.to);
      if (!mounted || asked != _period) return; // another period was chosen meanwhile
      setState(() {
        _report = r;
        _loading = false;
      });
    } catch (e) {
      if (mounted && asked == _period) {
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
    final r = _report;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      NojoomPeriodChips(
        words: s,
        value: _period,
        onChanged: (p) {
          _period = p;
          _report = null;
          _load();
        },
      ),
      const SizedBox(height: 12),
      if (r != null)
        ..._body(s, r)
      else if (_loading)
        const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
      else
        ErrorState(error: _error!, onRetry: _load),
    ]);
  }

  Color? _tint(double? difference) => (difference ?? 0) < 0 ? context.status.danger : null;

  List<Widget> _body(NojoomStrings s, NojoomReport r) {
    final cs = Theme.of(context).colorScheme;
    String money(double v) => Formatters.iqdOf(context, v);
    final (charged, difference) = (r.charged, r.difference);
    return [
      InkCard(
        key: const ValueKey('nojoom-report'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          NojoomTotals([
            (label: s.cardsSold, value: Formatters.money(r.cards), color: null),
            (label: s.paidByShops, value: money(r.paid), color: null),
            if (charged != null) (label: s.paidToVendor, value: money(charged), color: null),
            if (difference != null)
              (label: s.difference, value: money(difference), color: _tint(difference) ?? context.status.success),
          ]),
          if (difference != null) ...[
            const SizedBox(height: 10),
            Text(s.differenceHelp, style: IntesharType.sans(13, color: cs.onSurfaceVariant)),
          ],
          if (r.inDoubt > 0 || r.needsReview > 0 || r.refunded > 0) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              if (r.inDoubt > 0) StampPill(label: '${s.inDoubt}: ${r.inDoubt}', color: context.status.warn),
              if (r.needsReview > 0) StampPill(label: '${s.needsReview}: ${r.needsReview}', color: context.status.danger),
              if (r.refunded > 0) StampPill(label: '${s.refunded}: ${r.refunded}', color: context.status.neutral),
            ]),
          ],
        ]),
      ),
      const SizedBox(height: 12),
      if (r.lines.isEmpty)
        EmptyState(message: s.noSales, dense: true)
      else if (r.isHq) ...[
        // HQ settles with each main agent, so each has its own cards; what all of them sold is in the monthly check below.
        SectionLabel(s.byMainAgent),
        AdaptiveColumns(minColumnWidth: 400, maxColumns: 2, children: [for (final a in r.accounts) _agent(s, a)]),
      ] else ...[
        InkCard(
          key: const ValueKey('nojoom-report-cards'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SectionLabel(s.byCard, padding: const EdgeInsets.only(bottom: 4)),
            for (final l in r.lines) _card(s, l),
          ]),
        ),
        if (r.accounts.isNotEmpty) ...[const SizedBox(height: 12), _accounts(s, r.accounts)],
      ],
    ];
  }

  /// A main agent on HQ's report: its difference, and what it is made of.
  Widget _agent(NojoomStrings s, NojoomReportAccount a) {
    final cs = Theme.of(context).colorScheme;
    return InkCard(
      key: ValueKey('nojoom-report-${a.entityId}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(a.title, style: IntesharType.sans(15, color: cs.onSurface, w: FontWeight.w800)),
        const SizedBox(height: 4),
        Wrap(spacing: 24, runSpacing: 8, children: [
          NojoomFigure(s.difference, Formatters.iqdOf(context, a.difference ?? 0), color: _tint(a.difference)),
          NojoomFigure(s.cardsSold, Formatters.money(a.cards)),
          NojoomFigure(s.paidByShops, Formatters.iqdOf(context, a.paid)),
        ]),
        const SizedBox(height: 8),
        Divider(height: 1, color: cs.outlineVariant),
        for (final l in a.lines) _card(s, l),
      ]),
    );
  }

  /// «5 cards × 3,000 = 15,000»: for HQ the difference on each card, for a main agent what its shops paid for each.
  Widget _card(NojoomStrings s, NojoomReportLine l) {
    final cs = Theme.of(context).colorScheme;
    final cost = l.cost;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        OwnDirectionText(s.item(l.title, l.governorate),
            style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
        const SizedBox(height: 2),
        Text(
          s.times(l.cards, Formatters.money(l.price - (cost ?? 0)), Formatters.money(l.difference ?? l.paid)),
          style: IntesharType.sans(14, color: _tint(l.difference) ?? cs.onSurface, w: FontWeight.w700),
        ),
        if (cost != null)
          Text('${s.price} ${Formatters.money(l.price)} · ${s.ourCost} ${Formatters.money(cost)}',
              style: IntesharType.sans(13, color: cs.onSurfaceVariant)),
      ]),
    );
  }

  /// The accounts under a main agent, each with what it sold.
  Widget _accounts(NojoomStrings s, List<NojoomReportAccount> accounts) {
    final cs = Theme.of(context).colorScheme;
    return InkCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(s.byAccount, padding: const EdgeInsets.only(bottom: 4)),
        for (final a in accounts)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.title, style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                [
                  s.cardsN(a.cards),
                  '${s.paidByShops} ${Formatters.money(a.paid)}',
                  if (a.difference != null) '${s.difference} ${Formatters.money(a.difference!)}',
                ].join(' · '),
                style: IntesharType.sans(13, color: _tint(a.difference) ?? cs.onSurfaceVariant),
              ),
            ]),
          ),
      ]),
    );
  }
}
