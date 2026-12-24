import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/geo/governorates.dart';
import 'package:inteshar/core/images/net_picture.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/suppliers/data/supplier_repository.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/shared/widgets/app_snackbar.dart';
import 'package:inteshar/shared/widgets/confirm_dialog.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/responsive.dart';

/// A Nojoom card's picture, or a plain card icon when there is none.
class NojoomCardPicture extends StatelessWidget {
  final String? url;
  const NojoomCardPicture(this.url, {super.key});

  @override
  Widget build(BuildContext context) {
    final none = ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const Icon(Icons.credit_card),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: 64,
        height: 48,
        child: (url ?? '').isEmpty
            ? none
            : NetPicture(url!, fit: BoxFit.cover, cacheWidth: 128, errorBuilder: (_, _, _) => none),
      ),
    );
  }
}

/// Nojoom's catalogue on the Suppliers page (PROD-133): one block per card, one line per governorate with what the
/// card costs us, Nojoom's public price and whether Nojoom still has any. Below it, what Nojoom has and our shops do
/// not sell. It replaced one long list of «offers» that mixed two languages and hid the stock inside a sentence.
/// Putting a card on sale and pricing it are done on the Nojoom page; two buttons lead there.
class NojoomCatalogueCard extends ConsumerStatefulWidget {
  final NojoomCards catalogue;

  /// Reads the page again after something changed here.
  final Future<void> Function() onChanged;

  const NojoomCatalogueCard({super.key, required this.catalogue, required this.onChanged});

  @override
  ConsumerState<NojoomCatalogueCard> createState() => _NojoomCatalogueCardState();
}

class _NojoomCatalogueCardState extends ConsumerState<NojoomCatalogueCard> {
  /// How many of the offers our shops do not sell are listed before «Show all».
  static const _few = 5;

  bool _busy = false;
  bool _all = false;

  SupplierRepository get _repo => SupplierRepository(ref.read(apiClientProvider));

  String _gov(NojoomStrings s, String? code) =>
      code == null ? s.allGovernorates : governorateLabel(code, s.ar ? 'ar' : 'en');

  Future<void> _run(Future<String> Function() action) async {
    setState(() => _busy = true);
    try {
      final done = await action();
      await widget.onChanged();
      if (mounted) showOk(context, done);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop(NojoomStrings s, NojoomCard c, NojoomCardOffer o) async {
    final gov = _gov(s, o.governorate);
    final yes = await showConfirm(context,
        title: s.stop, body: s.stopConfirm(c.title, gov), confirmLabel: s.stop, destructive: true);
    if (!yes || !mounted) return;
    await _run(() async {
      await _repo.unmap(o.offerId);
      return s.stopped(c.title, gov);
    });
  }

  Future<void> _sell(NojoomStrings s, NojoomUnfiled u) async {
    final as = await showDialog<({NojoomCard card, String? governorate})>(
      context: context,
      builder: (_) => _SellDialog(offer: u, cards: widget.catalogue.cards),
    );
    if (as == null || !mounted) return;
    await _run(() async {
      await _repo.map(u.offerId, as.card.sku, as.governorate);
      return as.card.published ? s.sold(as.card.title, _gov(s, as.governorate)) : s.soldWaiting(as.card.title);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = NojoomStrings.of(context);
    final help = IntesharType.sans(12, color: Theme.of(context).colorScheme.onSurfaceVariant);
    final data = widget.catalogue;
    final cards = [...data.cards.where((c) => c.published), ...data.cards.where((c) => !c.published)];
    final unsold = _all ? data.unfiled : data.unfiled.take(_few);
    return InkCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(
          s.catalogue,
          padding: EdgeInsets.zero,
          trailing: TextButton.icon(
            key: const ValueKey('catalogue-read-now'),
            onPressed: _busy ? null : () => _run(() async => s.synced2(await _repo.sync())),
            icon: _busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.sync, size: 18),
            label: Text(s.syncNow),
          ),
        ),
        Text(s.catalogueHelp, style: help),
        if (data.lastSyncedAt != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(s.lastSync(Formatters.dateTime(data.lastSyncedAt!)), style: help),
          ),
        const SizedBox(height: 16),
        if (cards.isEmpty)
          Text(data.unfiled.isEmpty ? s.catalogueEmpty : s.noCards, style: help)
        else ...[
          AdaptiveColumns(
            minColumnWidth: 400,
            maxColumns: 2,
            spacing: 32,
            children: [for (final c in cards) _card(s, c)],
          ),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton(
              key: const ValueKey('catalogue-open-cards'),
              onPressed: () => context.go('/hq/nojoom?tab=cards'),
              child: Text(s.openCards),
            ),
            OutlinedButton(
              key: const ValueKey('catalogue-open-prices'),
              onPressed: () => context.go('/hq/nojoom?tab=prices'),
              child: Text(s.openPrices),
            ),
          ]),
        ],
        if (data.unfiled.isNotEmpty) ...[
          const SizedBox(height: 24),
          SectionLabel(s.unfiled, padding: const EdgeInsets.only(bottom: 4)),
          Text(cards.isEmpty ? s.noCardToSellAs : s.unfiledHere, style: help),
          const SizedBox(height: 4),
          for (final u in unsold) _unsold(s, u, canSell: cards.isNotEmpty && !u.isReceiver),
          if (data.unfiled.length > unsold.length)
            TextButton(onPressed: () => setState(() => _all = true), child: Text(s.showAll(data.unfiled.length))),
        ],
      ]),
    );
  }

  Widget _card(NojoomStrings s, NojoomCard c) {
    final cs = Theme.of(context).colorScheme;
    int place(NojoomCardOffer o) => o.governorate == null ? -1 : kGovernorates.indexWhere((g) => g.code == o.governorate);
    final offers = [...c.offers]..sort((a, b) => place(a).compareTo(place(b)));
    return Column(key: ValueKey('catalogue-${c.sku}'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        NojoomCardPicture(c.imageUrl),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c.title, style: IntesharType.sans(15, color: cs.onSurface, w: FontWeight.w800)),
            const SizedBox(height: 6),
            StampPill(
              label: c.published ? s.onSale : s.waiting,
              color: c.published ? context.status.success : context.status.warn,
            ),
          ]),
        ),
        if (offers.isNotEmpty)
          PopupMenuButton<NojoomCardOffer>(
            key: ValueKey('catalogue-options-${c.sku}'),
            tooltip: s.options,
            enabled: !_busy,
            onSelected: (o) => _stop(s, c, o),
            itemBuilder: (_) => [
              for (final o in offers) PopupMenuItem(value: o, child: Text(s.stopIn(_gov(s, o.governorate)))),
            ],
          ),
      ]),
      const SizedBox(height: 8),
      if (offers.isEmpty)
        Text(s.nowhere, style: IntesharType.sans(13, color: cs.onSurfaceVariant))
      else
        _table(s, offers),
    ]);
  }

  Widget _table(NojoomStrings s, List<NojoomCardOffer> offers) {
    final cs = Theme.of(context).colorScheme;
    final head = IntesharType.sans(12, color: cs.onSurfaceVariant, w: FontWeight.w700);
    Widget money(double? v) => FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(v == null || v <= 0 ? '—' : Formatters.money(v), style: IntesharType.mono(13, color: cs.onSurface)),
        );
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 400;
      Widget cell(double width, Widget child) => Container(
            width: width,
            padding: const EdgeInsetsDirectional.only(start: 8), // no two columns touch, whatever their words
            alignment: AlignmentDirectional.centerEnd,
            child: child,
          );
      Widget line(Widget place, Widget cost, Widget public, Widget stock) => Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: cs.outlineVariant))),
            child: Row(children: [
              Expanded(child: place),
              cell(wide ? 100 : 68, cost),
              cell(wide ? 100 : 68, public),
              cell(wide ? 100 : 62, stock),
            ]),
          );
      return Column(children: [
        line(
          Text(s.governorate, style: head),
          Text(s.ourCost, style: head, textAlign: TextAlign.end),
          Text(s.publicPriceColumn, style: head, textAlign: TextAlign.end),
          Text(s.stock, style: head, textAlign: TextAlign.end),
        ),
        for (final o in offers)
          line(
            Text(_gov(s, o.governorate), style: IntesharType.sans(13, color: cs.onSurface, w: FontWeight.w700)),
            money(o.vendorPrice),
            money(o.publicPrice),
            Text(
              o.inStock ? s.inStock : s.soldOut,
              textAlign: TextAlign.end,
              style: IntesharType.sans(12,
                  color: o.inStock ? context.status.success : context.status.warn, w: FontWeight.w700),
            ),
          ),
      ]);
    });
  }

  Widget _unsold(NojoomStrings s, NojoomUnfiled u, {required bool canSell}) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      key: ValueKey('catalogue-unsold-${u.offerId}'),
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
                if (u.governorate != null) _gov(s, u.governorate) else if ((u.provinceName ?? '').isNotEmpty) u.provinceName!,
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

/// Which of our cards an offer is sold as, and where. Both are filled in when they can be told; an offer whose
/// governorate is not known waits for HQ to pick one, so it never goes on sale everywhere by accident.
class _SellDialog extends StatefulWidget {
  final NojoomUnfiled offer;
  final List<NojoomCard> cards;
  const _SellDialog({required this.offer, required this.cards});

  @override
  State<_SellDialog> createState() => _SellDialogState();
}

class _SellDialogState extends State<_SellDialog> {
  static const _everywhere = '*';

  static String _plain(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

  late NojoomCard? _card = widget.cards.where((c) => _plain(c.name) == _plain(widget.offer.title)).firstOrNull;
  late String? _where =
      widget.offer.governorate ?? ((widget.offer.provinceName ?? '').isEmpty ? _everywhere : null);

  @override
  Widget build(BuildContext context) {
    final s = NojoomStrings.of(context);
    final province = widget.offer.provinceName ?? '';
    return AlertDialog(
      title: Text([widget.offer.title, if (province.isNotEmpty) province].join(' · ')),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<NojoomCard>(
          key: const ValueKey('sell-as'),
          initialValue: _card,
          isExpanded: true,
          hint: Text(s.choose),
          decoration: InputDecoration(labelText: s.sellAs),
          items: [for (final c in widget.cards) DropdownMenuItem(value: c, child: Text(c.title))],
          onChanged: (v) => setState(() => _card = v),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: const ValueKey('sell-where'),
          initialValue: _where,
          isExpanded: true,
          hint: Text(s.choose),
          decoration: InputDecoration(labelText: s.sellWhere),
          items: [
            for (final g in kGovernorates) DropdownMenuItem(value: g.code, child: Text(g.label(s.ar ? 'ar' : 'en'))),
            DropdownMenuItem(value: _everywhere, child: Text(s.allGovernorates)),
          ],
          onChanged: (v) => setState(() => _where = v),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
        FilledButton(
          key: const ValueKey('sell-confirm'),
          onPressed: _card == null || _where == null
              ? null
              : () => Navigator.pop(context, (card: _card!, governorate: _where == _everywhere ? null : _where)),
          child: Text(s.sellIt),
        ),
      ],
    );
  }
}
