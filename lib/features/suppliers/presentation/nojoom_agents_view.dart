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
import 'package:inteshar/features/suppliers/presentation/nojoom_moves_sheet.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_prices_editor.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_report_view.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_widgets.dart';
import 'package:inteshar/shared/widgets/app_snackbar.dart';
import 'package:inteshar/shared/widgets/confirm_dialog.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/empty_state.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/responsive.dart';

/// HQ passes its wallet for a supplier's cards to the main agents (PROD-133; the owner, 25 Dec: «equal to uploading vouchers»): it
/// gives an amount up to what is left, takes back what is not used, or lets an agent sell from the whole wallet.
class NojoomAgentsView extends ConsumerStatefulWidget {
  final Supplier supplier;
  const NojoomAgentsView({super.key, required this.supplier});

  @override
  ConsumerState<NojoomAgentsView> createState() => _NojoomAgentsViewState();
}

class _NojoomAgentsViewState extends ConsumerState<NojoomAgentsView> {
  NojoomHq? _hq;
  List<NojoomAgent> _agents = const [];
  Object? _error;
  bool _loading = true;
  bool _busy = false;

  NojoomRepository get _repo => NojoomRepository(ref.read(apiClientProvider), widget.supplier);
  bool get _mayGive => ref.read(authStateProvider).signedIn?.can({Capability.CREATE_TRANSACTIONS}) ?? false;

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
      final both = await Future.wait<Object>([_repo.me(), _repo.agents()]);
      if (!mounted) return;
      setState(() {
        _hq = (both[0] as NojoomMe).hq ?? const NojoomHq();
        _agents = both[1] as List<NojoomAgent>;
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

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) showOk(context, done);
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _give(NojoomStrings s, NojoomAgent a) async {
    final v = await askNojoomAmount(context, s,
        title: s.giveTo(a.title), help: s.giveHelp(Formatters.iqdOf(context, _hq?.canGive ?? 0)), confirm: s.give);
    final amount = v?.amount;
    if (amount == null || !mounted) return;
    await _run(() => _repo.give(a.entityId, amount), s.given(Formatters.iqdOf(context, amount), a.title));
  }

  Future<void> _takeBack(NojoomStrings s, NojoomAgent a) async {
    final v = await askNojoomAmount(context, s,
        title: s.takeBackFrom(a.title),
        help: s.takeBackHelp(Formatters.iqdOf(context, a.amount.left)),
        initial: a.amount.left,
        confirm: s.takeBack);
    final amount = v?.amount;
    if (amount == null || !mounted) return;
    await _run(() => _repo.takeBack(a.entityId, amount), s.takenBack(Formatters.iqdOf(context, amount), a.title));
  }

  Future<void> _whole(NojoomStrings s, NojoomAgent a, bool on) async {
    final yes = await showConfirm(
      context,
      title: on ? s.wholeOnTitle(a.title) : s.wholeOffTitle(a.title),
      body: on ? s.wholeHelp : s.wholeOffBody,
      confirmLabel: on ? s.turnOn : s.turnOff,
      destructive: !on,
    );
    if (!yes || !mounted) return;
    await _run(() => _repo.setWholeWallet(a.entityId, on), s.saved);
  }

  @override
  Widget build(BuildContext context) {
    final s = NojoomStrings.of(context, widget.supplier);
    final hq = _hq;
    if (_loading && hq == null) return const Center(child: CircularProgressIndicator());
    if (hq == null) return ErrorState(error: _error!, onRetry: _load);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 32),
        children: [
          _walletCard(s, hq),
          const SizedBox(height: 16),
          if (_agents.isEmpty)
            EmptyState(message: s.noMainAgents, dense: true)
          else
            AdaptiveColumns(
              minColumnWidth: 400,
              maxColumns: 2,
              spacing: 16,
              children: [for (final a in _agents) _agentCard(s, hq, a)],
            ),
        ],
      ),
    );
  }

  Widget _walletCard(NojoomStrings s, NojoomHq hq) {
    final cs = Theme.of(context).colorScheme;
    final note = nojoomWalletNote(context, s, hq);
    return InkCard(
      ruleColor: note == null ? null : context.status.danger,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(
          s.canGive,
          padding: EdgeInsets.zero,
          trailing: TextButton(
            key: const ValueKey('nojoom-moves-all'),
            onPressed: () => showNojoomMoves(context,
                supplier: widget.supplier, title: s.tabAgents, named: true, load: (from, to) => _repo.moves(from: from, to: to)),
            child: Text(s.moves),
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(Formatters.iqdOf(context, hq.canGive),
              key: const ValueKey('nojoom-can-give'),
              style: IntesharType.mono(24, color: hq.canGive < 0 ? context.status.danger : cs.onSurface, w: FontWeight.w800)),
        ),
        const SizedBox(height: 8),
        if (note != null) ...[note, const SizedBox(height: 6)],
        Text(s.agentsHelp, style: IntesharType.sans(13, color: cs.onSurfaceVariant)),
      ]),
    );
  }

  Widget _agentCard(NojoomStrings s, NojoomHq hq, NojoomAgent a) {
    final cs = Theme.of(context).colorScheme;
    final small = IntesharType.sans(13, color: cs.onSurfaceVariant);
    final m = a.amount;
    String money(double v) => Formatters.iqdOf(context, v);
    return InkCard(
      key: ValueKey('nojoom-agent-${a.entityId}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(a.title, style: IntesharType.sans(16, color: cs.onSurface, w: FontWeight.w800)),
        if (a.governorates.isNotEmpty) Text(a.governorates.map(s.gov).join(s.p(', ', '، ')), style: small),
        const SizedBox(height: 12),
        Wrap(spacing: 24, runSpacing: 8, children: [
          NojoomFigure(s.left, money(m.left),
              key: ValueKey('nojoom-left-${a.entityId}'),
              color: m.left <= 0 && !m.wholeWallet ? context.status.warn : null),
          NojoomFigure(s.givenTotal, money(m.given)),
          NojoomFigure(s.used, money(m.used)),
          NojoomFigure(s.handDown, money(a.handDown)),
        ]),
        const SizedBox(height: 4),
        if (_mayGive)
          SwitchListTile(
            key: ValueKey('nojoom-whole-${a.entityId}'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(s.whole, style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
            subtitle: Text(s.wholeHelp, style: small),
            value: m.wholeWallet,
            onChanged: _busy ? null : (on) => _whole(s, a, on),
          )
        else if (m.wholeWallet)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: StampPill(label: s.whole, color: context.status.success),
          ),
        const SizedBox(height: 4),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (_mayGive) ...[
            FilledButton(
              key: ValueKey('nojoom-give-${a.entityId}'),
              onPressed: _busy || hq.canGive <= 0 ? null : () => _give(s, a),
              child: Text(s.give),
            ),
            OutlinedButton(
              key: ValueKey('nojoom-take-back-${a.entityId}'),
              onPressed: _busy || m.left <= 0 ? null : () => _takeBack(s, a),
              child: Text(s.takeBack),
            ),
          ],
          TextButton(
            onPressed: () => showNojoomMoves(context,
                supplier: widget.supplier, title: a.title, load: (from, to) => _repo.moves(entityId: a.entityId, from: from, to: to)),
            child: Text(s.moves),
          ),
          TextButton(
            onPressed: () => showNojoomPrices(context,
                supplier: widget.supplier, entityId: a.entityId, title: '${s.prices} · ${a.title}'),
            child: Text(s.prices),
          ),
          TextButton(
            onPressed: () => showNojoomReport(context, supplier: widget.supplier, entityId: a.entityId, name: a.title),
            child: Text(s.report),
          ),
        ]),
      ]),
    );
  }
}
