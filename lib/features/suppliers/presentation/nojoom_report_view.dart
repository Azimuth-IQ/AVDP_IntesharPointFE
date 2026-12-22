import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/geo/governorates.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/suppliers/data/nojoom_repository.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/empty_state.dart';
import 'package:inteshar/shared/widgets/error_state.dart';

enum NojoomPeriod { today, thisMonth, lastMonth }

/// The Baghdad days (yyyy-MM-dd) a period covers — the server's report days are Baghdad days. Iraq keeps UTC+3 all
/// year. [now] is for tests.
({String from, String to}) nojoomPeriodDays(NojoomPeriod p, {DateTime? now}) {
  final b = (now ?? DateTime.now()).toUtc().add(const Duration(hours: 3));
  String d(DateTime x) =>
      '${x.year.toString().padLeft(4, '0')}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
  final today = DateTime.utc(b.year, b.month, b.day);
  return switch (p) {
    NojoomPeriod.today => (from: d(today), to: d(today)),
    NojoomPeriod.thisMonth => (from: d(DateTime.utc(b.year, b.month, 1)), to: d(today)),
    NojoomPeriod.lastMonth => (
        from: d(DateTime.utc(b.year, b.month - 1, 1)),
        to: d(DateTime.utc(b.year, b.month, 0)),
      ),
  };
}

/// One account's Nojoom report (PROD-133): what it sold and what was sold under it, per card × province and per
/// direct account, and how its Nojoom balance moved. Cost and margin are HQ's only.
class NojoomReportView extends ConsumerStatefulWidget {
  final String entityId;
  final String? title;
  const NojoomReportView({super.key, required this.entityId, this.title});

  @override
  ConsumerState<NojoomReportView> createState() => _NojoomReportViewState();
}

class _NojoomReportViewState extends ConsumerState<NojoomReportView> {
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
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final days = nojoomPeriodDays(_period);
      final r = await NojoomRepository(ref.read(apiClientProvider))
          .report(entityId: widget.entityId, from: days.from, to: days.to);
      if (!mounted) return;
      setState(() {
        _report = r;
        _loading = false;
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
    final s = NojoomStrings.of(context);
    final cs = Theme.of(context).colorScheme;
    final r = _report;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 32),
        children: [
          if (widget.title != null) ...[
            Text('${s.report} · ${widget.title}', style: IntesharType.sans(16, color: cs.onSurface, w: FontWeight.w800)),
            const SizedBox(height: 8),
          ],
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in NojoomPeriod.values)
              ChoiceChip(
                key: ValueKey('nojoom-period-${p.name}'),
                label: Text(switch (p) {
                  NojoomPeriod.today => s.today,
                  NojoomPeriod.thisMonth => s.thisMonth,
                  NojoomPeriod.lastMonth => s.lastMonth,
                }),
                selected: _period == p,
                onSelected: (_) {
                  setState(() => _period = p);
                  _load();
                },
              ),
          ]),
          const SizedBox(height: 12),
          if (_loading && r == null)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            ErrorState(error: _error!, onRetry: _load)
          else if (r != null)
            ..._body(s, r),
        ],
      ),
    );
  }

  List<Widget> _body(NojoomStrings s, NojoomReport r) {
    final cs = Theme.of(context).colorScheme;
    final lang = Localizations.localeOf(context).languageCode;
    final hasNetwork = r.type != 'STORE';
    Text small(String t) => Text(t, style: IntesharType.sans(12, color: cs.onSurfaceVariant));
    Text money(double v, {Color? color}) =>
        Text(Formatters.money(v), style: IntesharType.mono(13, color: color ?? cs.onSurface, w: FontWeight.w700));
    return [
      InkCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 24, runSpacing: 12, children: [
            FigureBlock(label: s.cardsSold, value: '${r.cards}', monoValue: true),
            FigureBlock(label: s.paid, value: Formatters.iqdOf(context, r.paid), monoValue: true),
            if (r.showsCost && r.cost != null)
              FigureBlock(label: s.cost, value: Formatters.iqdOf(context, r.cost!), monoValue: true),
            if (r.showsCost && r.margin != null)
              FigureBlock(
                label: s.margin,
                value: Formatters.iqdOf(context, r.margin!),
                monoValue: true,
                valueColor: r.margin! < 0 ? context.status.danger : null,
              ),
          ]),
          if (hasNetwork) ...[
            const SizedBox(height: 10),
            small('${s.soldByYou}: ${s.cardsN(r.ownCards)} · ${Formatters.iqdOf(context, r.ownPaid)}'),
            small('${s.soldUnder}: ${s.cardsN(r.networkCards)} · ${Formatters.iqdOf(context, r.networkPaid)}'),
          ],
          if (r.inDoubt > 0 || r.needsReview > 0 || r.refunded > 0) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              if (r.inDoubt > 0) StampPill(label: '${s.inDoubt} ${r.inDoubt}', color: context.status.warn),
              if (r.needsReview > 0) StampPill(label: '${s.needsReview} ${r.needsReview}', color: context.status.danger),
              if (r.refunded > 0) StampPill(label: '${s.refunded} ${r.refunded}', color: context.status.neutral),
            ]),
          ],
        ]),
      ),
      const SizedBox(height: 12),
      if (r.lines.isEmpty)
        EmptyState(message: s.noSales, dense: true)
      else
        InkCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SectionLabel(s.byCard),
            const SizedBox(height: 4),
            for (final l in r.lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(l.name.isEmpty ? l.sku : l.name,
                          style: IntesharType.sans(13, color: cs.onSurface, w: FontWeight.w700)),
                      small([
                        if ((l.governorate ?? '').isNotEmpty) governorateLabel(l.governorate!, lang),
                        s.cardsN(l.cards),
                        if (r.showsCost && l.margin != null) '${s.margin} ${Formatters.money(l.margin!)}',
                      ].join(' · ')),
                    ]),
                  ),
                  money(l.paid),
                ]),
              ),
          ]),
        ),
      if (r.children.isNotEmpty) ...[
        const SizedBox(height: 12),
        InkCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SectionLabel(s.byAccount),
            const SizedBox(height: 4),
            for (final c in r.children)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.name.isEmpty ? c.entityId : c.name,
                          style: IntesharType.sans(13, color: cs.onSurface, w: FontWeight.w700)),
                      small([
                        s.typeLabel(c.type),
                        s.cardsN(c.cards),
                        if (r.showsCost && c.margin != null) '${s.margin} ${Formatters.money(c.margin!)}',
                      ].join(' · ')),
                    ]),
                  ),
                  money(c.paid),
                ]),
              ),
          ]),
        ),
      ],
      const SizedBox(height: 12),
      InkCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SectionLabel(s.balanceMoves),
          const SizedBox(height: 6),
          Wrap(spacing: 24, runSpacing: 8, children: [
            _pair(s.received, r.moves.received),
            if (hasNetwork) _pair(s.gaveOut, r.moves.gaveOut),
            if (r.moves.tookBack > 0) _pair(s.tookBack, r.moves.tookBack),
            if (r.moves.takenBackFromMe > 0) _pair(s.move('TAKE_BACK', 'OUT', null), r.moves.takenBackFromMe),
            _pair(s.spent, r.moves.spent),
            if (r.moves.refunded > 0) _pair(s.refunded, r.moves.refunded),
            if (r.balance != null) _pair(s.available, r.balance!.available),
          ]),
        ]),
      ),
    ];
  }

  Widget _pair(String label, double v) {
    final cs = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(label, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
      Text(Formatters.iqdOf(context, v), style: IntesharType.mono(13, color: cs.onSurface, w: FontWeight.w700)),
    ]);
  }
}
