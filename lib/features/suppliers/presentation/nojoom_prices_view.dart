import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/core/utils/arabic_search.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/suppliers/data/nojoom_repository.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/suppliers/presentation/asiacell_strings.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_prices_editor.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/shared/widgets/app_search_field.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/empty_state.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';

/// The prices of a supplier's cards, which only HQ sets (PROD-133; the owner, 25 Dec 2026). On top the ones that lose
/// money, then the prices for everyone, then every main agent with its sub-agents: open one, give the card a price,
/// and every account under it follows; each line says whose price it is.
class NojoomPricesView extends ConsumerStatefulWidget {
  final Supplier supplier;
  const NojoomPricesView({super.key, required this.supplier});

  @override
  ConsumerState<NojoomPricesView> createState() => _NojoomPricesViewState();
}

class _NojoomPricesViewState extends ConsumerState<NojoomPricesView> {
  /// Own prices written on an agent's line before «+n».
  static const _pricesShown = 4;

  final _search = TextEditingController();
  NojoomPricePage? _hq;
  List<NojoomPricedAccount> _accounts = const [];
  List<NojoomLoss> _losses = const [];
  Object? _error;
  bool _loading = true;

  /// Main agents whose sub-agents are open.
  final Set<String> _open = {};

  NojoomRepository get _repo => NojoomRepository(ref.read(apiClientProvider), widget.supplier);
  bool get _mayEdit => ref.read(authStateProvider).signedIn?.can({Capability.MANAGE_PRICING}) ?? false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final all = await Future.wait<Object>([_repo.prices(), _repo.priceAccounts(), _repo.losses()]);
      if (!mounted) return;
      setState(() {
        _hq = all[0] as NojoomPricePage;
        _accounts = all[1] as List<NojoomPricedAccount>;
        _losses = all[2] as List<NojoomLoss>;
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

  Future<void> _edit({String? entityId, required String title}) async {
    await showNojoomPrices(context, supplier: widget.supplier, entityId: entityId, title: title);
    if (mounted) await _load();
  }

  static String _name(NojoomPricedAccount a) => a.name.isEmpty ? a.entityId : a.name;

  @override
  Widget build(BuildContext context) {
    final s = NojoomStrings.of(context, widget.supplier);
    final hq = _hq;
    if (_loading && hq == null) return const Center(child: CircularProgressIndicator());
    if (hq == null) return ErrorState(error: _error!, onRetry: _load);
    if (hq.rows.isEmpty) return EmptyState(message: s.noCards, dense: true);

    final mainIds = {for (final a in _accounts) if (a.type == 'AGENT1') a.entityId};
    final mains = <NojoomPricedAccount>[];
    final subsOf = <String, List<NojoomPricedAccount>>{};
    for (final a in _accounts) {
      final parent = a.parentId;
      if (a.type == 'AGENT2' && parent != null && mainIds.contains(parent)) {
        subsOf.putIfAbsent(parent, () => []).add(a);
      } else {
        mains.add(a);
      }
    }
    // A search keeps a main agent when it matches, or when one of its sub-agents does (then only those, opened).
    final q = _search.text.trim();
    bool hit(NojoomPricedAccount a) => foldedContains(_name(a), q);
    final shown = <(NojoomPricedAccount, List<NojoomPricedAccount>, bool)>[];
    for (final m in mains) {
      final subs = subsOf[m.entityId] ?? const <NojoomPricedAccount>[];
      if (q.isEmpty || hit(m)) {
        shown.add((m, subs, _open.contains(m.entityId)));
      } else {
        final found = subs.where(hit).toList();
        if (found.isNotEmpty) shown.add((m, found, true));
      }
    }

    final top = [if (_losses.isNotEmpty) _lossesCard(s), _hqCard(s, hq), _agentsHeader(s, mains.isNotEmpty)];
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 32),
        itemCount: top.length + (shown.isEmpty ? 1 : shown.length),
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, i) {
          if (i < top.length) return top[i];
          if (shown.isEmpty) return EmptyState(message: mains.isEmpty ? s.noAgents : s.noMatch, dense: true);
          final (main, subs, open) = shown[i - top.length];
          return _agentCard(s, main, subs, open);
        },
      ),
    );
  }

  /// Each price under what the supplier charges, whose it is and what the card costs. A tap opens where it is set.
  Widget _lossesCard(NojoomStrings s) {
    final cs = Theme.of(context).colorScheme;
    return InkCard(
      key: const ValueKey('nojoom-losses'),
      ruleColor: context.status.danger,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(s.lossesTitle, padding: const EdgeInsets.only(bottom: 4)),
        for (final l in _losses)
          InkWell(
            borderRadius: BorderRadius.circular(IntesharRadii.sm),
            onTap: () => l.entityId == null
                ? _edit(title: s.forEveryone)
                : _edit(entityId: l.entityId, title: '${s.prices} · ${s.lossWho(l)}'),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    OwnDirectionText(s.item(l.name.isEmpty ? l.sku : l.name, l.governorate),
                        style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
                    Text(s.loss(l, Formatters.money(l.price), Formatters.money(l.cost)),
                        style: IntesharType.sans(13, color: context.status.danger)),
                  ]),
                ),
                Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget _hqCard(NojoomStrings s, NojoomPricePage hq) {
    final cs = Theme.of(context).colorScheme;
    // Asiacell has no public price to fall back on: what HQ gave no price is not sold.
    final unpriced = s is AsiacellStrings ? hq.rows.where((r) => r.price.now == null).length : 0;
    return InkCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(s.forEveryone, padding: const EdgeInsets.only(bottom: 4)),
        Text('${s.forEveryoneHelp} ${s.onlyHq}', style: IntesharType.sans(13, color: cs.onSurfaceVariant)),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (s is AsiacellStrings)
              StampPill(
                label: unpriced == 0 ? s.allPriced : s.unpriced(unpriced),
                color: unpriced == 0 ? context.status.success : context.status.warn,
              )
            else
              StampPill(
                label: hq.follows ? s.publicPrices : s.own,
                color: hq.follows ? context.status.neutral : context.tones.brand,
                filled: !hq.follows,
              ),
            TextButton(
              key: const ValueKey('nojoom-prices-hq'),
              onPressed: () => _edit(title: s.forEveryone),
              child: Text(_mayEdit ? s.edit : s.prices),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _agentsHeader(NojoomStrings s, bool searchable) {
    final cs = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 8),
      SectionLabel(s.agentPrices, padding: const EdgeInsets.only(bottom: 4)),
      Text(s.agentPricesHelp, style: IntesharType.sans(13, color: cs.onSurfaceVariant)),
      if (searchable) ...[
        const SizedBox(height: 12),
        AppSearchField(
          controller: _search,
          hintText: s.searchAgent,
          padding: EdgeInsets.zero,
          onChanged: (_) => setState(() {}),
        ),
      ],
    ]);
  }

  /// A main agent, and under it the sub-agents that follow it (or have a price of their own).
  Widget _agentCard(NojoomStrings s, NojoomPricedAccount main, List<NojoomPricedAccount> subs, bool open) {
    final cs = Theme.of(context).colorScheme;
    return InkCard(
      density: CardDensity.dense,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _agentLine(s, main, follows: s.followsEveryone),
        if (subs.isNotEmpty) ...[
          Divider(height: 1, color: cs.outlineVariant),
          TextButton.icon(
            key: ValueKey('nojoom-prices-subs-${main.entityId}'),
            onPressed: () => setState(() => open ? _open.remove(main.entityId) : _open.add(main.entityId)),
            icon: Icon(open ? Icons.expand_less : Icons.expand_more, size: 20),
            label: Text(s.subAgents(subs.length)),
          ),
          if (open)
            for (final c in subs)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 16),
                child: _agentLine(s, c, follows: main.own.isEmpty ? s.followsEveryone : s.followsOf(_name(main))),
              ),
        ],
      ]),
    );
  }

  Widget _agentLine(NojoomStrings s, NojoomPricedAccount a, {required String follows}) {
    final cs = Theme.of(context).colorScheme;
    final name = _name(a);
    final more = a.own.length - _pricesShown;
    return InkWell(
      key: ValueKey('nojoom-prices-${a.entityId}'),
      borderRadius: BorderRadius.circular(IntesharRadii.sm),
      onTap: () => _edit(entityId: a.entityId, title: '${s.prices} · $name'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w800)),
              const SizedBox(height: 2),
              if (a.own.isEmpty)
                Text('${s.typeLabel(a.type)} · $follows', style: IntesharType.sans(13, color: cs.onSurfaceVariant))
              else ...[
                Text(s.typeLabel(a.type), style: IntesharType.sans(13, color: cs.onSurfaceVariant)),
                for (final p in a.own.take(_pricesShown))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: OwnDirectionText(
                          '${p.name.isEmpty ? p.sku : p.name}${p.governorate == null ? '' : ' · ${s.gov(p.governorate)}'}',
                          style: IntesharType.sans(13, color: cs.onSurface),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(Formatters.money(p.price), style: IntesharType.mono(13, color: cs.onSurface, w: FontWeight.w700)),
                    ]),
                  ),
                if (more > 0) Text('+$more', style: IntesharType.sans(13, color: cs.onSurfaceVariant)),
              ],
            ]),
          ),
          if (a.own.isNotEmpty) ...[
            const SizedBox(width: 8),
            StampPill(label: s.own, color: context.tones.brand),
          ],
          Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
        ]),
      ),
    );
  }
}
