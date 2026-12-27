import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/core/geo/governorates.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/companies/data/company_repository.dart';
import 'package:inteshar/features/inventory/data/definition_repository.dart';
import 'package:inteshar/features/suppliers/data/nojoom_repository.dart';
import 'package:inteshar/features/suppliers/data/supplier_repository.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/suppliers/presentation/asiacell_items.dart';
import 'package:inteshar/features/suppliers/presentation/asiacell_strings.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_company_dialogs.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_widgets.dart';
import 'package:inteshar/shared/widgets/app_snackbar.dart';
import 'package:inteshar/shared/widgets/confirm_dialog.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/empty_state.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';
import 'package:inteshar/shared/widgets/responsive.dart';

/// The companies in Al-Rabiaa's API and their cards (PROD-133; the owner, 25 Dec: «the API may hold multiple
/// companies, not only Al-Rabiaa»). A company stays closed until HQ opens it, for every main agent or for some, under
/// one of our own companies or a new one. Its cards, their governorates, stock and prices come from the API by
/// themselves; HQ can hide one, move it to another company, or let uploaded cards of the same kind sell first. Below:
/// what Al-Rabiaa has and our shops do not sell.
///
/// Asiacell's top-ups and bundles (PROD-057) are one company, opened the same way, with [AsiacellItems] under it.
class NojoomCompaniesView extends ConsumerStatefulWidget {
  final Supplier supplier;

  /// Opens another tab of the page.
  final void Function(String tab) onOpenTab;
  const NojoomCompaniesView({super.key, required this.supplier, required this.onOpenTab});

  @override
  ConsumerState<NojoomCompaniesView> createState() => _NojoomCompaniesViewState();
}

class _NojoomCompaniesViewState extends ConsumerState<NojoomCompaniesView> {
  /// How many of the offers our shops do not sell are listed before «Show all».
  static const _few = 5;

  /// Up to this many companies show their cards at once; more start folded.
  static const _unfolded = 2;

  List<NojoomCompany> _companies = const [];
  NojoomCards? _cards;

  /// Asiacell's families, and HQ's price of each item.
  List<NojoomGroup> _groups = const [];
  Map<String, NojoomPriceRow> _prices = const {};
  Object? _error;
  bool _loading = true;
  bool _busy = false;
  bool _allUnsold = false;

  /// Companies the reader folded or unfolded, against what they start as.
  final Map<String, bool> _shown = {};

  NojoomRepository get _repo => NojoomRepository(ref.read(apiClientProvider), widget.supplier);
  SupplierRepository get _supplier => SupplierRepository(ref.read(apiClientProvider), widget.supplier);
  bool _can(Capability section) => ref.read(authStateProvider).signedIn?.can({section}) ?? false;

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
      final all = await Future.wait<Object>([
        _repo.companies(),
        _repo.cards(),
        if (widget.supplier == Supplier.asiacell) ...[_repo.groups(), _repo.prices()],
      ]);
      if (!mounted) return;
      setState(() {
        _companies = all[0] as List<NojoomCompany>;
        _cards = all[1] as NojoomCards;
        if (all.length > 2) {
          _groups = all[2] as List<NojoomGroup>;
          _prices = {for (final r in (all[3] as NojoomPricePage).rows) r.sku: r};
        }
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

  /// Runs a change, reads the page again and says what was done.
  Future<void> _run(Future<String> Function() action) async {
    setState(() => _busy = true);
    try {
      final done = await action();
      await _load();
      if (mounted) showOk(context, done);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// What a dialog has to offer is read when it is asked for, not with the page.
  Future<T?> _ask<T>(Future<Widget> Function() dialog) async {
    setState(() => _busy = true);
    try {
      final w = await dialog();
      if (!mounted) return null;
      setState(() => _busy = false);
      return await showDialog<T>(context: context, builder: (_) => w);
    } catch (e) {
      if (mounted) showError(context, e);
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _name(NojoomStrings s, NojoomCompany c) => c.companyName ?? c.name ?? s.noCompanyName;

  Future<void> _open(NojoomStrings s, NojoomCompany c) async {
    final api = ref.read(apiClientProvider);
    final as = await _ask<NojoomOpening>(() async {
      final both = await Future.wait<Object>([CompanyRepository(api).readAll(), _repo.agents()]);
      return NojoomOpenDialog(
          supplier: widget.supplier, company: c, ours: (both[0] as List).cast(), agents: (both[1] as List).cast());
    });
    if (as == null || !mounted) return;
    await _run(() async {
      await _repo.openCompany(c.key,
          open: as.toAll ? 'ALL' : 'SOME', agentIds: as.agentIds, companyId: as.companyId, newName: as.newName);
      return as.toAll ? s.openToAll : s.openToSome(as.agentIds.length);
    });
  }

  Future<void> _close(NojoomStrings s, NojoomCompany c) async {
    final yes = await showConfirm(context,
        title: s.closeTitle(_name(s, c)), body: s.closeBody, confirmLabel: s.close, destructive: true);
    if (!yes || !mounted) return;
    await _run(() async {
      await _repo.openCompany(c.key, open: 'NONE');
      return s.closed;
    });
  }

  Future<void> _publish(NojoomStrings s, NojoomCard c, bool on) async {
    final yes = await showConfirm(context,
        title: on ? s.showCard : s.hideCard,
        body: on ? s.showBody(c.title) : s.hideBody(c.title),
        confirmLabel: on ? s.showCard : s.hideCard,
        destructive: !on);
    if (!yes || !mounted) return;
    await _run(() async {
      await _repo.publish(c.sku, on);
      return on ? s.onSale : s.notOnSale;
    });
  }

  /// Asiacell: the switch on an item. It can be switched back at once, so it asks nothing.
  Future<void> _switch(NojoomStrings s, NojoomCard c, bool on) async {
    setState(() => _busy = true);
    try {
      final now = await _repo.publish(c.sku, on);
      if (!mounted) return;
      setState(() => _cards = now);
      showOk(context, on ? s.onSale : s.notOnSale);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Asiacell: HQ's name, picture and place for a family of bundles.
  Future<void> _family(AsiacellStrings s, NojoomGroup g) async {
    final as = await showDialog<AsiacellFamilyChange>(
      context: context,
      builder: (_) => AsiacellFamilyDialog(words: s, group: g, of: _groups.length),
    );
    if (as == null || !mounted || (as.name == null && as.imageUrl == null && as.place == null)) return;
    await _run(() async {
      await _repo.setGroup(g.key, name: as.name, imageUrl: as.imageUrl, place: as.place);
      return s.saved;
    });
  }

  Future<void> _move(NojoomStrings s, NojoomCard c) async {
    final to = await _ask<NojoomDestination>(() async => NojoomMoveDialog(
        card: c, companies: _companies, ours: await CompanyRepository(ref.read(apiClientProvider)).readAll()));
    if (to == null || !mounted) return;
    await _run(() async {
      await _repo.moveCard(c.sku, key: to.key, companyId: to.companyId, newName: to.newName);
      return s.saved;
    });
  }

  Future<void> _stockFirst(NojoomStrings s, NojoomCard c) async {
    final sku = await _ask<String>(() async => NojoomStockDialog(
        card: c, uploaded: [for (final d in await DefinitionRepository(ref.read(apiClientProvider)).readAll()) if (!d.isLive) d]));
    if (sku == null || !mounted) return;
    await _run(() async {
      await _repo.setStockFirst(c.sku, sku);
      return s.saved;
    });
  }

  Future<void> _stop(NojoomStrings s, NojoomCard c, NojoomCardOffer o) async {
    final gov = s.gov(o.governorate);
    final yes = await showConfirm(context,
        title: s.stop, body: s.stopConfirm(c.title, gov), confirmLabel: s.stop, destructive: true);
    if (!yes || !mounted) return;
    await _run(() async {
      await _supplier.unmap(o.offerId);
      return s.stopped(c.title, gov);
    });
  }

  Future<void> _sell(NojoomStrings s, NojoomUnfiled u) async {
    final as = await showDialog<({NojoomCard card, String? governorate})>(
      context: context,
      builder: (_) => NojoomSellDialog(offer: u, cards: _cards?.cards ?? const []),
    );
    if (as == null || !mounted) return;
    await _run(() async {
      await _supplier.map(u.offerId, as.card.sku, as.governorate);
      final gov = s.gov(as.governorate);
      return as.card.onSale ? s.sold(as.card.title, gov) : s.soldLater(as.card.title, gov);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = NojoomStrings.of(context, widget.supplier);
    final asiacell = s is AsiacellStrings ? s : null;
    final help = IntesharType.sans(13, color: Theme.of(context).colorScheme.onSurfaceVariant);
    final data = _cards;
    if (_loading && data == null) return const Center(child: CircularProgressIndicator());
    if (data == null) return ErrorState(error: _error!, onRetry: _load);
    // «Cards with no company name» is a row only while there are such cards.
    final companies = _companies
        .where((c) => c.name != null || c.isOpen || data.cards.any((x) => x.companyKey == c.key))
        .toList();
    final keys = {for (final c in companies) c.key};
    final homeless = data.cards.where((c) => !keys.contains(c.companyKey)).toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 32),
        children: [
          Text(s.companiesHelp, style: help),
          Row(children: [
            Expanded(
              child: Text(
                  data.lastSyncedAt == null
                      ? s.everyQuarter
                      : '${s.lastSync(Formatters.dateTime(data.lastSyncedAt!))}. ${s.everyQuarter}',
                  style: help),
            ),
            if (_can(Capability.MANAGE_CATALOG))
              TextButton.icon(
                key: const ValueKey('nojoom-sync-now'),
                onPressed: _busy ? null : () => _run(() async => s.synced(await _supplier.sync())),
                icon: _busy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.sync, size: 18),
                label: Text(s.syncNow),
              ),
          ]),
          const SizedBox(height: 8),
          if (companies.isEmpty) EmptyState(message: s.noCompanies, dense: true),
          for (final c in companies) ...[
            _company(s, c, [if (asiacell == null) for (final x in data.cards) if (x.companyKey == c.key) x],
                unfolded: companies.length <= _unfolded),
            const SizedBox(height: 12),
          ],
          if (asiacell != null && data.cards.isNotEmpty)
            AsiacellItems(
              words: asiacell,
              cards: data.cards,
              groups: _groups,
              prices: _prices,
              open: companies.any((c) => c.isOpen),
              onPublish: _busy || !_can(Capability.MANAGE_CATALOG) ? null : (c, on) => _switch(s, c, on),
              onEditGroup: _busy || !_can(Capability.MANAGE_CATALOG) ? null : (g) => _family(asiacell, g),
              onSeePrices: () => widget.onOpenTab('prices'),
            ),
          if (asiacell == null && homeless.isNotEmpty) ...[
            InkCard(
              ruleColor: context.status.warn,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SectionLabel(s.noCompanyYet, padding: const EdgeInsets.only(bottom: 4)),
                Text(s.noCompanyYetHelp, style: help),
                const SizedBox(height: 12),
                _cardGrid(s, homeless),
              ]),
            ),
            const SizedBox(height: 12),
          ],
          if (asiacell == null && data.unfiled.isNotEmpty) _unsold(s, data),
        ],
      ),
    );
  }

  // ── A company ──────────────────────────────────────────────────────────────

  Widget _company(NojoomStrings s, NojoomCompany c, List<NojoomCard> cards, {required bool unfolded}) {
    final cs = Theme.of(context).colorScheme;
    final small = IntesharType.sans(13, color: cs.onSurfaceVariant);
    final shown = _shown[c.key] ?? unfolded;
    return InkCard(
      key: ValueKey('nojoom-company-${c.key}'),
      ruleColor: c.isOpen ? null : context.status.warn,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          NojoomPicture(c.companyLogoUrl, icon: widget.supplier.icon, width: 56, height: 56, fit: BoxFit.contain),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              OwnDirectionText(_name(s, c), style: IntesharType.sans(16, color: cs.onSurface, w: FontWeight.w800)),
              if (c.byHand)
                Text(s.byHand, style: small)
              else if (c.companyName != null && widget.supplier == Supplier.rabiaa)
                Text(c.name == null ? s.noCompanyName : s.inApi(c.name!), style: small),
              const SizedBox(height: 6),
              StampPill(
                label: c.openToAll ? s.openToAll : (c.isOpen ? s.openToSome(c.agentIds.length) : s.closed),
                color: c.isOpen ? context.status.success : context.status.warn,
              ),
            ]),
          ),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (_can(Capability.MANAGE_COMPANIES)) ...[
            if (c.isOpen)
              OutlinedButton(
                key: ValueKey('nojoom-company-change-${c.key}'),
                onPressed: _busy ? null : () => _open(s, c),
                child: Text(s.change),
              )
            else
              FilledButton(
                key: ValueKey('nojoom-company-open-${c.key}'),
                onPressed: _busy ? null : () => _open(s, c),
                child: Text(s.open),
              ),
            if (c.isOpen)
              TextButton(
                key: ValueKey('nojoom-company-close-${c.key}'),
                onPressed: _busy ? null : () => _close(s, c),
                child: Text(s.close),
              ),
          ],
          if (cards.isNotEmpty)
            TextButton.icon(
              key: ValueKey('nojoom-company-cards-${c.key}'),
              onPressed: () => setState(() => _shown[c.key] = !shown),
              icon: Icon(shown ? Icons.expand_less : Icons.expand_more, size: 20),
              label: Text(s.cardsN(cards.length)),
            ),
        ]),
        if (shown && cards.isNotEmpty) ...[
          Divider(height: 24, color: cs.outlineVariant),
          _cardGrid(s, cards, open: c.isOpen),
        ],
      ]),
    );
  }

  /// [open]: whether their company is; null = they have none yet.
  Widget _cardGrid(NojoomStrings s, List<NojoomCard> cards, {bool? open}) => AdaptiveColumns(
        minColumnWidth: 400,
        maxColumns: 2,
        spacing: 32,
        children: [for (final c in cards) _card(s, c, companyOpen: open)],
      );

  // ── A card ─────────────────────────────────────────────────────────────────

  Widget _card(NojoomStrings s, NojoomCard c, {required bool? companyOpen}) {
    final cs = Theme.of(context).colorScheme;
    int place(NojoomCardOffer o) => o.governorate == null ? -1 : kGovernorates.indexWhere((g) => g.code == o.governorate);
    final offers = [...c.offers]..sort((a, b) => place(a).compareTo(place(b)));
    return Column(key: ValueKey('nojoom-card-${c.sku}'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        NojoomPicture(c.imageUrl),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            OwnDirectionText(c.title, style: IntesharType.sans(15, color: cs.onSurface, w: FontWeight.w800)),
            const SizedBox(height: 6),
            // In an open company a card is off sale because HQ hid it, or because it came later and waits for HQ.
            if (c.onSale)
              StampPill(label: s.onSale, color: context.status.success)
            else if (companyOpen == true)
              Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                StampPill(label: s.notOnSale, color: context.status.warn),
                if (_can(Capability.MANAGE_CATALOG))
                  TextButton(
                    key: ValueKey('nojoom-card-publish-${c.sku}'),
                    onPressed: _busy ? null : () => _publish(s, c, true),
                    child: Text(s.showCard),
                  ),
              ])
            else if (companyOpen == false)
              StampPill(label: s.companyClosed, color: context.status.neutral),
            if (c.stockSku != null) ...[
              const SizedBox(height: 4),
              Text(s.sellsFirst(c.stockName ?? c.stockSku!), style: IntesharType.sans(13, color: cs.onSurfaceVariant)),
            ],
          ]),
        ),
        if (_can(Capability.MANAGE_CATALOG))
          PopupMenuButton<VoidCallback>(
            key: ValueKey('nojoom-card-options-${c.sku}'),
            tooltip: s.options,
            enabled: !_busy,
            onSelected: (act) => act(),
            itemBuilder: (_) => [
              if (c.onSale) PopupMenuItem(value: () => _publish(s, c, false), child: Text(s.hideCard)),
              PopupMenuItem(value: () => _stockFirst(s, c), child: Text(s.stockFirst)),
              PopupMenuItem(value: () => _move(s, c), child: Text(s.moveCard)),
              for (final o in offers)
                PopupMenuItem(value: () => _stop(s, c, o), child: Text(s.stopIn(s.gov(o.governorate)))),
            ],
          ),
      ]),
      const SizedBox(height: 8),
      if (offers.isEmpty)
        Text(s.noGovernorate, style: IntesharType.sans(13, color: cs.onSurfaceVariant))
      else
        _table(s, offers),
    ]);
  }

  /// One line per governorate: what the card costs HQ, Al-Rabiaa's public price, and whether it has any left.
  Widget _table(NojoomStrings s, List<NojoomCardOffer> offers) {
    final cs = Theme.of(context).colorScheme;
    double? known(double? v) => v == null || v <= 0 ? null : v;
    return NojoomTable(head: [s.governorate, s.ourCost, s.publicPriceColumn, s.stock], lines: [
      for (final o in offers)
        [
          Text(s.gov(o.governorate), style: IntesharType.sans(13, color: cs.onSurface, w: FontWeight.w700)),
          NojoomTable.price(context, known(o.vendorPrice)),
          NojoomTable.price(context, known(o.publicPrice)),
          Text(
            o.inStock ? s.inStock : s.soldOut,
            textAlign: TextAlign.end,
            style: IntesharType.sans(12,
                color: o.inStock ? context.status.success : context.status.warn, w: FontWeight.w700),
          ),
        ],
    ]);
  }

  // ── What our shops do not sell ─────────────────────────────────────────────

  Widget _unsold(NojoomStrings s, NojoomCards data) {
    final help = IntesharType.sans(13, color: Theme.of(context).colorScheme.onSurfaceVariant);
    final shown = _allUnsold ? data.unfiled : data.unfiled.take(_few);
    return InkCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(s.unfiled, padding: const EdgeInsets.only(bottom: 4)),
        Text(data.cards.isEmpty ? s.noCardToSellAs : s.unfiledHelp, style: help),
        const SizedBox(height: 4),
        for (final u in shown)
          _unsoldLine(s, u, canSell: _can(Capability.MANAGE_CATALOG) && data.cards.isNotEmpty && !u.isReceiver),
        if (data.unfiled.length > shown.length)
          TextButton(onPressed: () => setState(() => _allUnsold = true), child: Text(s.showAll(data.unfiled.length))),
      ]),
    );
  }

  Widget _unsoldLine(NojoomStrings s, NojoomUnfiled u, {required bool canSell}) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      key: ValueKey('nojoom-unsold-${u.offerId}'),
      width: double.infinity, // so the reason and the button line up at the end of every row
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 6,
        children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(u.title, style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
            Text(
              [
                if (u.governorate != null) s.gov(u.governorate) else if ((u.provinceName ?? '').isNotEmpty) u.provinceName!,
                if ((u.vendorPrice ?? 0) > 0) '${s.ourCost} ${Formatters.money(u.vendorPrice!)}',
                if ((u.publicPrice ?? 0) > 0) '${s.publicPrice} ${Formatters.money(u.publicPrice!)}',
                u.inStock ? s.inStock : s.soldOut,
              ].join(' · '),
              style: IntesharType.sans(12, color: cs.onSurfaceVariant),
            ),
          ]),
          Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            StampPill(label: s.notSoldBecause(u), color: context.status.neutral, filled: false),
            if (canSell) TextButton(onPressed: _busy ? null : () => _sell(s, u), child: Text(s.sellIt)),
          ]),
        ],
      ),
    );
  }
}
