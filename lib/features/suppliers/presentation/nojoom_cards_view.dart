import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/geo/governorates.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/suppliers/data/nojoom_repository.dart';
import 'package:inteshar/features/suppliers/data/supplier_repository.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/shared/widgets/app_snackbar.dart';
import 'package:inteshar/shared/widgets/confirm_dialog.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/empty_state.dart';
import 'package:inteshar/shared/widgets/error_state.dart';

/// HQ's Nojoom card list (PROD-133). The catalog sync files every new Nojoom card by itself as a category under the
/// Nojoom company, one offer per province; it waits here until HQ puts it on sale. Price, stock and picture follow
/// Nojoom. Offers the sync leaves out (receivers, BeIN, provinces it does not know, offers HQ took off) are listed
/// below, to be linked by hand on the Suppliers page if wanted.
class NojoomCardsView extends ConsumerStatefulWidget {
  const NojoomCardsView({super.key});

  @override
  ConsumerState<NojoomCardsView> createState() => _NojoomCardsViewState();
}

class _NojoomCardsViewState extends ConsumerState<NojoomCardsView> {
  NojoomCards? _cards;
  Object? _error;
  bool _loading = true;
  bool _syncing = false;
  final Set<String> _saving = {};

  NojoomRepository get _repo => NojoomRepository(ref.read(apiClientProvider));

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
      final c = await _repo.cards();
      if (!mounted) return;
      setState(() {
        _cards = c;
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

  Future<void> _syncNow(NojoomStrings s) async {
    setState(() => _syncing = true);
    try {
      final n = await SupplierRepository(ref.read(apiClientProvider)).sync();
      if (mounted) showOk(context, s.synced2(n));
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _publish(NojoomStrings s, NojoomCard c, bool on) async {
    final name = c.name.isEmpty ? c.sku : c.name;
    final ok = await showConfirm(
      context,
      title: on ? s.publish : s.unpublish,
      body: on ? s.publishConfirm(name) : s.unpublishConfirm(name),
      confirmLabel: on ? s.publish : s.unpublish,
      destructive: !on,
    );
    if (!ok || !mounted) return;
    setState(() => _saving.add(c.sku));
    try {
      await _repo.publish(c.sku, on);
      if (mounted) showOk(context, on ? s.onSale : s.unpublish);
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving.remove(c.sku));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = NojoomStrings.of(context);
    final cs = Theme.of(context).colorScheme;
    final data = _cards;
    if (_loading && data == null) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorState(error: _error!, onRetry: _load);
    final cards = data?.cards ?? const <NojoomCard>[];
    final unfiled = data?.unfiled ?? const <NojoomUnfiled>[];
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 32),
        children: [
          Text(s.cardsHelp, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: Text(
                data?.lastSyncedAt == null ? '' : s.lastSync(Formatters.dateTime(data!.lastSyncedAt!)),
                style: IntesharType.sans(12, color: cs.onSurfaceVariant),
              ),
            ),
            TextButton.icon(
              key: const ValueKey('nojoom-sync-now'),
              onPressed: _syncing ? null : () => _syncNow(s),
              icon: _syncing
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.sync),
              label: Text(s.syncNow),
            ),
          ]),
          const SizedBox(height: 8),
          if (cards.isEmpty) EmptyState(message: s.noCards, dense: true),
          for (final c in cards) ...[_card(s, c), const SizedBox(height: 12)],
          if (unfiled.isNotEmpty) ...[const SizedBox(height: 8), _unfiled(s, unfiled)],
        ],
      ),
    );
  }

  Widget _card(NojoomStrings s, NojoomCard c) {
    final cs = Theme.of(context).colorScheme;
    final lang = Localizations.localeOf(context).languageCode;
    final busy = _saving.contains(c.sku);
    return InkCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              width: 64,
              height: 48,
              child: (c.imageUrl ?? '').isEmpty
                  ? ColoredBox(color: cs.surfaceContainerHighest, child: const Icon(Icons.credit_card))
                  : Image.network(
                      c.imageUrl!,
                      fit: BoxFit.cover,
                      cacheWidth: 128,
                      errorBuilder: (_, _, _) =>
                          ColoredBox(color: cs.surfaceContainerHighest, child: const Icon(Icons.credit_card)),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.name.isEmpty ? c.sku : c.name,
                  style: IntesharType.sans(15, color: cs.onSurface, w: FontWeight.w800)),
              Text(c.sku, style: IntesharType.mono(11, color: cs.onSurfaceVariant)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                StampPill(
                  label: c.published ? s.onSale : s.waiting,
                  color: c.published ? context.status.success : context.status.warn,
                ),
                if (c.addedBySync) StampPill(label: s.addedBySync, color: context.status.neutral, filled: false),
              ]),
            ]),
          ),
          Switch(
            key: ValueKey('nojoom-publish-${c.sku}'),
            value: c.published,
            onChanged: busy ? null : (v) => _publish(s, c, v),
          ),
        ]),
        const SizedBox(height: 8),
        for (final o in c.offers)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Expanded(
                child: Text(
                  o.governorate == null ? (o.provinceName ?? '') : governorateLabel(o.governorate!, lang),
                  style: IntesharType.sans(13, color: cs.onSurface, w: FontWeight.w700),
                ),
              ),
              Expanded(
                flex: 3,
                child: Wrap(alignment: WrapAlignment.end, spacing: 10, runSpacing: 2, children: [
                  if (o.publicPrice != null) _money(s.publicPrice, o.publicPrice!),
                  if (o.vendorPrice != null && o.vendorPrice! > 0) _money(s.ourCost, o.vendorPrice!),
                  if (o.hqPrice != null) _money(s.hqPrice, o.hqPrice!),
                  Text(o.inStock ? s.inStock : s.outOfStock,
                      style: IntesharType.sans(12,
                          color: o.inStock ? context.status.success : context.status.danger, w: FontWeight.w700)),
                ]),
              ),
            ]),
          ),
      ]),
    );
  }

  Widget _money(String label, double v) {
    final cs = Theme.of(context).colorScheme;
    return Text('$label ${Formatters.money(v)}', style: IntesharType.mono(12, color: cs.onSurfaceVariant));
  }

  Widget _unfiled(NojoomStrings s, List<NojoomUnfiled> list) {
    final cs = Theme.of(context).colorScheme;
    String reason(NojoomUnfiled u) {
      if (u.hqTookOff) return s.reasonTookOff;
      if ((u.category ?? '').toLowerCase() == 'device') return s.reasonDevice;
      if ((u.packageType ?? '').toLowerCase() == 'premium') return s.reasonPremium;
      return s.reasonProvince;
    }

    return InkCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(s.unfiled),
        const SizedBox(height: 4),
        Text(s.unfiledHelp, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        const SizedBox(height: 8),
        for (final u in list)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(u.title, style: IntesharType.sans(13, color: cs.onSurface, w: FontWeight.w700)),
                  Text(
                    [
                      if ((u.provinceName ?? '').isNotEmpty) u.provinceName!,
                      if (u.publicPrice != null) Formatters.money(u.publicPrice!),
                    ].join(' · '),
                    style: IntesharType.sans(12, color: cs.onSurfaceVariant),
                  ),
                ]),
              ),
              StampPill(label: reason(u), color: context.status.neutral, filled: false),
            ]),
          ),
      ]),
    );
  }
}
