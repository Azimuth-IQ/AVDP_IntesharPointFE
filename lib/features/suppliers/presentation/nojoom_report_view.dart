import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/suppliers/data/nojoom_repository.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_widgets.dart';
import 'package:inteshar/features/suppliers/presentation/supplier_statement_card.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/empty_state.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';
import 'package:inteshar/shared/widgets/sheet_frame.dart';

/// HQ's accounts with Al-Rabiaa (PROD-133): what its cards brought in, and the month checked against Al-Rabiaa's own
/// list.
class NojoomAccountsView extends StatefulWidget {
  const NojoomAccountsView({super.key});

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
          NojoomReportSection(key: ValueKey(_round)),
          const SizedBox(height: 24),
          SupplierStatementCard(onChanged: () => setState(() => _round++)),
        ],
      );
}

/// One main agent's report, over the page HQ asked for it from.
Future<void> showNojoomReport(BuildContext context, {required String entityId, required String name}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SheetFrame(
        title: NojoomStrings.of(ctx).report,
        subtitle: name,
        child: NojoomReportSection(entityId: entityId),
      ),
    );

/// Al-Rabiaa's cards sold in a period: how many, what the shops paid, what the main agents paid HQ, what HQ paid
/// Al-Rabiaa (HQ's own report only) and the profit, then the same by card and by account. Of HQ, of one main agent
/// ([entityId]), or of the main agent that is signed in ([mine]).
class NojoomReportSection extends ConsumerStatefulWidget {
  final String? entityId;
  final bool mine;
  const NojoomReportSection({super.key, this.entityId, this.mine = false});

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
      final repo = NojoomRepository(ref.read(apiClientProvider));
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
    final s = NojoomStrings.of(context);
    final r = _report;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      NojoomPeriodChips(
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

  /// Whose money it is, by who reads it: HQ over everyone, HQ over one agent, or the agent itself.
  String _toHq(NojoomStrings s, NojoomReport r) => widget.mine ? s.youPaidHq : (r.isHq ? s.paidToHq : s.agentPaidHq);
  String _profit(NojoomStrings s, NojoomReport r) => widget.mine ? s.yourProfit : (r.isHq ? s.hqProfit : s.agentProfit);

  List<Widget> _body(NojoomStrings s, NojoomReport r) {
    String money(double v) => Formatters.iqdOf(context, v);
    return [
      InkCard(
        key: const ValueKey('nojoom-report'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          NojoomTotals([
            (label: s.cardsSold, value: Formatters.money(r.cards), color: null),
            (label: s.paidByShops, value: money(r.paid), color: null),
            (label: _toHq(s, r), value: money(r.toHq), color: null),
            if (r.vendor != null) (label: s.paidToVendor, value: money(r.vendor!), color: null),
            (
              label: _profit(s, r),
              value: money(r.profit),
              color: r.profit < 0 ? context.status.danger : context.status.success,
            ),
          ]),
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
      if (r.lines.isEmpty) EmptyState(message: s.noSales, dense: true) else _lines(s, r, s.byCard, r.lines),
      if (r.accounts.isNotEmpty) ...[
        const SizedBox(height: 12),
        _lines(s, r, r.isHq ? s.byMainAgent : s.byAccount, r.accounts),
      ],
    ];
  }

  Widget _lines(NojoomStrings s, NojoomReport r, String title, List<NojoomReportLine> lines) {
    final cs = Theme.of(context).colorScheme;
    return InkCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(title, padding: const EdgeInsets.only(bottom: 4)),
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: OwnDirectionText(
                    [l.title, if (l.sku.isNotEmpty) s.gov(l.governorate)].join(' · '),
                    style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 12),
                Text(s.cardsN(l.cards), style: IntesharType.sans(13, color: cs.onSurface, w: FontWeight.w700)),
              ]),
              const SizedBox(height: 2),
              Text.rich(
                TextSpan(children: [
                  TextSpan(
                    text: [
                      '${s.paidByShops} ${Formatters.money(l.paid)}',
                      '${_toHq(s, r)} ${Formatters.money(l.toHq)}',
                      if (l.vendor != null) '${s.paidToVendor} ${Formatters.money(l.vendor!)}',
                      '',
                    ].join(' · '),
                  ),
                  TextSpan(
                    text: '${s.profit} ${Formatters.money(l.profit)}',
                    style: TextStyle(
                        color: l.profit < 0 ? context.status.danger : cs.onSurface, fontWeight: FontWeight.w700),
                  ),
                ]),
                style: IntesharType.sans(13, color: cs.onSurfaceVariant),
              ),
            ]),
          ),
      ]),
    );
  }
}
