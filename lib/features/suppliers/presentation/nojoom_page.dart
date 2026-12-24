import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/suppliers/data/nojoom_repository.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_cards_view.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_prices_editor.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_prices_view.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_report_view.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/shared/widgets/app_snackbar.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/empty_state.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/responsive.dart';

/// The Nojoom page (`/hq/nojoom`, `/agent1/nojoom`, `/agent2/nojoom`, `/store/nojoom`) — PROD-133, the money model of
/// 22 Dec 2026. Every account sees its own Nojoom balance and its report; every level above a shop also gives its own
/// accounts balance. HQ alone takes balance back, sets the ceiling, prices the cards and puts new ones on sale.
class NojoomPage extends ConsumerStatefulWidget {
  /// The tab a link opens (`/hq/nojoom?tab=cards`): balance, cards, prices or report. One the account does not have,
  /// or none, opens the balance.
  final String? tab;

  const NojoomPage({super.key, this.tab});

  @override
  ConsumerState<NojoomPage> createState() => _NojoomPageState();
}

class _NojoomPageState extends ConsumerState<NojoomPage> {
  NojoomMe? _me;
  Object? _error;
  bool _loading = true;
  late String? _tab = widget.tab;

  NojoomRepository get _repo => NojoomRepository(ref.read(apiClientProvider));

  EntityType? get _type {
    final auth = ref.read(authStateProvider).valueOrNull;
    return auth is AuthAuthenticated ? auth.entity.type : null;
  }

  bool get _isHq => _type == EntityType.INTESHAR;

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
      if (!mounted) return;
      setState(() {
        _me = me;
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
    final me = _me;
    final tabs = <(String, String)>[
      ('balance', s.tabBalance),
      if (_isHq) ('cards', s.tabCards),
      if (_isHq) ('prices', s.tabPrices),
      ('report', s.tabReport),
    ];
    final tab = tabs.any((t) => t.$1 == _tab) ? _tab : 'balance';
    Widget body;
    if (_loading && me == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null) {
      body = ErrorState(error: _error!, onRetry: _load);
    } else if (me == null || !me.enabled) {
      body = EmptyState(message: s.off, icon: Icons.power_off_outlined);
    } else {
      body = switch (tab) {
        'cards' => const NojoomCardsView(),
        'prices' => const NojoomPricesView(),
        'report' => NojoomReportView(entityId: me.entityId),
        _ => _BalanceTab(me: me, isHq: _isHq, isStore: _type == EntityType.STORE, onChanged: _load),
      };
    }
    return MaxWidthBox(
      child: Column(children: [
        PageHeader(eyebrow: s.eyebrow, title: s.title, subtitle: s.subtitle),
        if (me != null && me.enabled)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final (i, (name, label)) in tabs.indexed)
                  ChoiceChip(
                    key: ValueKey('nojoom-tab-$i'),
                    label: Text(label),
                    selected: name == tab,
                    onSelected: (_) => setState(() => _tab = name),
                  ),
              ]),
            ),
          ),
        Expanded(child: body),
      ]),
    );
  }
}

/// A number with its label, for the balance cards.
class _Figure extends StatelessWidget {
  final String label;
  final double value;
  const _Figure(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(label, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
      Text(Formatters.iqdOf(context, value), style: IntesharType.mono(14, color: cs.onSurface, w: FontWeight.w700)),
    ]);
  }
}

/// Asks for an amount in dinars; null when cancelled.
Future<double?> askNojoomAmount(BuildContext context, {required String title, String? help, double? initial}) {
  final s = NojoomStrings.of(context);
  final ctrl = TextEditingController(text: initial == null ? '' : Formatters.money(initial));
  return showDialog<double>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (help != null) ...[
          Text(help, style: IntesharType.sans(13, color: Theme.of(ctx).colorScheme.onSurfaceVariant)),
          const SizedBox(height: 8),
        ],
        TextField(
          key: const ValueKey('nojoom-amount'),
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: const [ThousandsInputFormatter()],
          decoration: InputDecoration(
            labelText: s.amountLabel,
            suffixText: Formatters.currencyUnit(Localizations.localeOf(ctx).languageCode),
          ),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.cancel)),
        FilledButton(
          onPressed: () {
            final v = parseAmount(ctrl.text);
            if (v == null || v < 0) return;
            Navigator.pop(ctx, v.toDouble());
          },
          child: Text(s.save),
        ),
      ],
    ),
  );
}

class _BalanceTab extends ConsumerStatefulWidget {
  final NojoomMe me;
  final bool isHq;
  final bool isStore;
  final Future<void> Function() onChanged;
  const _BalanceTab({required this.me, required this.isHq, required this.isStore, required this.onChanged});

  @override
  ConsumerState<_BalanceTab> createState() => _BalanceTabState();
}

class _BalanceTabState extends ConsumerState<_BalanceTab> {
  /// The accounts drilled into, from the caller's own direct accounts down: (id, name).
  final List<(String, String)> _path = [];
  List<NojoomChild> _children = const [];
  Object? _error;
  bool _loading = true;
  final Set<String> _saving = {};

  NojoomRepository get _repo => NojoomRepository(ref.read(apiClientProvider));

  @override
  void initState() {
    super.initState();
    if (!widget.isStore) {
      _loadChildren();
    } else {
      _loading = false;
    }
  }

  Future<void> _loadChildren() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final kids = await _repo.children(entityId: _path.isEmpty ? null : _path.last.$1);
      if (!mounted) return;
      setState(() {
        _children = kids;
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

  Future<void> _refresh() async {
    await widget.onChanged();
    if (!widget.isStore) await _loadChildren();
  }

  @override
  Widget build(BuildContext context) {
    final s = NojoomStrings.of(context);
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 32),
        children: [
          widget.isHq && widget.me.hq != null ? _hqCard(s, widget.me.hq!) : _mineCard(s, widget.me.account),
          if (!widget.isStore) ...[const SizedBox(height: 16), _accountsCard(s)],
        ],
      ),
    );
  }

  Widget _mineCard(NojoomStrings s, NojoomAccount? a) {
    final cs = Theme.of(context).colorScheme;
    final acc = a ?? const NojoomAccount();
    return InkCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(s.mine),
        const SizedBox(height: 8),
        Text(Formatters.iqdOf(context, acc.available),
            key: const ValueKey('nojoom-available'),
            style: IntesharType.mono(24, color: cs.onSurface, w: FontWeight.w800)),
        Text(s.available, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        const SizedBox(height: 12),
        Wrap(spacing: 24, runSpacing: 8, children: [
          _Figure(s.received, acc.received),
          if (!widget.isStore) _Figure(s.gaveOut, acc.grantedOut),
          _Figure(s.spent, acc.spent),
        ]),
        if (widget.isStore) ...[
          const SizedBox(height: 8),
          Text(s.storeHelp, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        ],
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(onPressed: () => _showMoves(s, widget.me.entityId, s.mine), child: Text(s.moves)),
        ),
      ]),
    );
  }

  Widget _hqCard(NojoomStrings s, NojoomHqAccount h) {
    final cs = Theme.of(context).colorScheme;
    return InkCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(s.canGive),
        const SizedBox(height: 8),
        Text(Formatters.iqdOf(context, h.canGive),
            key: const ValueKey('nojoom-can-give'),
            style: IntesharType.mono(24, color: cs.onSurface, w: FontWeight.w800)),
        const SizedBox(height: 12),
        Wrap(spacing: 24, runSpacing: 8, children: [
          if (h.usesWallet) _Figure(s.ourWallet, h.walletBalance ?? h.base) else _Figure(s.ceiling, h.ceiling),
          _Figure(s.heldByNetwork, h.outstanding),
          _Figure(s.networkSpent, h.networkSpent),
        ]),
        const SizedBox(height: 8),
        if (h.walletUnreadable)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.cloud_off_outlined, size: 18, color: context.status.danger),
            const SizedBox(width: 6),
            Expanded(
              child: Text(s.walletUnreadable,
                  key: const ValueKey('nojoom-not-answering'),
                  style: IntesharType.sans(13, color: context.status.danger, w: FontWeight.w700)),
            ),
          ])
        else
          Text(h.usesWallet ? s.walletHelp : s.ceilingHelp, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        Wrap(alignment: WrapAlignment.end, spacing: 4, children: [
          if (!h.usesWallet)
            TextButton(
              key: const ValueKey('nojoom-set-ceiling'),
              onPressed: () => _setCeiling(s, h),
              child: Text(s.setCeiling),
            ),
          TextButton(onPressed: () => _showMoves(s, widget.me.entityId, s.canGive), child: Text(s.moves)),
        ]),
      ]),
    );
  }

  Widget _accountsCard(NojoomStrings s) {
    final cs = Theme.of(context).colorScheme;
    final atRoot = _path.isEmpty;
    return InkCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (!atRoot)
            IconButton(
              tooltip: s.back,
              icon: const Icon(Icons.arrow_back),
              onPressed: () {
                setState(() => _path.removeLast());
                _loadChildren();
              },
            ),
          Expanded(child: SectionLabel(atRoot ? s.accounts : '${s.accountsBelow} · ${_path.last.$2}')),
        ]),
        if (atRoot) ...[
          const SizedBox(height: 4),
          Text(s.accountsHelp, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        ],
        const SizedBox(height: 8),
        if (_loading)
          const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
        else if (_error != null)
          ErrorState(error: _error!, onRetry: _loadChildren)
        else if (_children.isEmpty)
          Text(s.none, style: IntesharType.sans(14, color: cs.onSurface))
        else
          for (final c in _children) _childRow(s, c, atRoot),
      ]),
    );
  }

  Widget _childRow(NojoomStrings s, NojoomChild c, bool atRoot) {
    final cs = Theme.of(context).colorScheme;
    final name = c.name.isEmpty ? c.entityId : c.name;
    final busy = _saving.contains(c.entityId);
    final canDrill = c.type != 'STORE';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        InkWell(
          onTap: canDrill
              ? () {
                  setState(() => _path.add((c.entityId, name)));
                  _loadChildren();
                }
              : null,
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
                Text(s.typeLabel(c.type), style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
              ]),
            ),
            Text(Formatters.iqdOf(context, c.account.available),
                style: IntesharType.mono(13, color: cs.onSurface, w: FontWeight.w700)),
            if (canDrill) Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
          ]),
        ),
        Wrap(spacing: 4, children: [
          if (atRoot)
            TextButton(
              key: ValueKey('nojoom-give-${c.entityId}'),
              onPressed: busy ? null : () => _give(s, c, name),
              child: Text(s.give),
            ),
          if (widget.isHq)
            TextButton(
              onPressed: busy || c.account.available <= 0 ? null : () => _takeBack(s, c, name),
              child: Text(s.takeBack),
            ),
          TextButton(onPressed: () => _showMoves(s, c.entityId, name), child: Text(s.moves)),
          TextButton(onPressed: () => _showReport(c.entityId, name), child: Text(s.report)),
          if (widget.isHq && (c.type == 'AGENT1' || c.type == 'AGENT2'))
            TextButton(onPressed: () => showNojoomPrices(context, entityId: c.entityId, title: '${s.prices} · $name'), child: Text(s.prices)),
        ]),
      ]),
    );
  }

  Future<void> _act(String id, Future<void> Function() action, String ok) async {
    setState(() => _saving.add(id));
    try {
      await action();
      if (mounted) showOk(context, ok);
      await _refresh();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving.remove(id));
    }
  }

  Future<void> _give(NojoomStrings s, NojoomChild c, String name) async {
    final v = await askNojoomAmount(context, title: '${s.give} · $name');
    if (v == null || v <= 0 || !mounted) return;
    await _act(c.entityId, () => _repo.grant(c.entityId, v), s.given(name));
  }

  Future<void> _takeBack(NojoomStrings s, NojoomChild c, String name) async {
    final v = await askNojoomAmount(context,
        title: '${s.takeBack} · $name', help: s.takeBackHelp(name), initial: c.account.available);
    if (v == null || v <= 0 || !mounted) return;
    await _act(c.entityId, () => _repo.takeBack(c.entityId, v), s.takenBack(name));
  }

  Future<void> _setCeiling(NojoomStrings s, NojoomHqAccount h) async {
    final v = await askNojoomAmount(context, title: s.setCeiling, help: s.ceilingHelp, initial: h.ceiling);
    if (v == null || !mounted) return;
    await _act('hq', () => _repo.setCeiling(v), s.p('Ceiling saved', 'تم حفظ السقف'));
  }

  Future<void> _showMoves(NojoomStrings s, String entityId, String title) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _MovesSheet(title: title, load: () => _repo.moves(entityId: entityId)),
    );
  }

  Future<void> _showReport(String entityId, String name) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.92,
        child: SafeArea(child: NojoomReportView(entityId: entityId, title: name)),
      ),
    );
  }

}

class _MovesSheet extends StatefulWidget {
  final String title;
  final Future<List<NojoomMoveRow>> Function() load;
  const _MovesSheet({required this.title, required this.load});

  @override
  State<_MovesSheet> createState() => _MovesSheetState();
}

class _MovesSheetState extends State<_MovesSheet> {
  late Future<List<NojoomMoveRow>> _future = widget.load();

  @override
  Widget build(BuildContext context) {
    final s = NojoomStrings.of(context);
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: FutureBuilder<List<NojoomMoveRow>>(
          future: _future,
          builder: (context, snap) {
            if (snap.hasError) {
              return ErrorState(error: snap.error!, onRetry: () => setState(() => _future = widget.load()));
            }
            if (!snap.hasData) return const SizedBox(height: 200, child: Center(child: CircularProgressIndicator()));
            final rows = snap.data!;
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${s.moves} · ${widget.title} · ${s.thisMonth}',
                  style: IntesharType.sans(16, color: cs.onSurface, w: FontWeight.w800)),
              const SizedBox(height: 8),
              if (rows.isEmpty) Text(s.noMoves, style: IntesharType.sans(14, color: cs.onSurfaceVariant)),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.6),
                child: ListView(shrinkWrap: true, children: [
                  for (final r in rows)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(s.move(r.type, r.direction, r.otherName),
                          style: IntesharType.sans(13, color: cs.onSurface, w: FontWeight.w700)),
                      subtitle: r.at == null
                          ? null
                          : Text(Formatters.dateTime(r.at!), style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
                      trailing: Text(
                        r.type == 'CEILING'
                            ? Formatters.money(r.amount)
                            : '${r.direction == 'OUT' ? '−' : '+'}${Formatters.money(r.amount)}',
                        style: IntesharType.mono(13,
                            color: r.direction == 'OUT' ? context.status.danger : context.status.success,
                            w: FontWeight.w700),
                      ),
                    ),
                ]),
              ),
            ]);
          },
        ),
      ),
    );
  }
}
