import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/geo/governorates.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/suppliers/data/nojoom_repository.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/shared/widgets/app_snackbar.dart';
import 'package:inteshar/shared/widgets/confirm_dialog.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/empty_state.dart';
import 'package:inteshar/shared/widgets/error_state.dart';

/// HQ's Nojoom prices for one account (PROD-133): HQ's own ([entityId] null — empty = Nojoom's public price), or a
/// main agent's / sub-agent's (empty = follows the level above). What a shop pays: its sub-agent's price, else its
/// main agent's, else HQ's. Only HQ opens this; a price below what Nojoom charges us is saved with a warning.
class NojoomPricesEditor extends ConsumerStatefulWidget {
  final String? entityId;
  final String? name;
  const NojoomPricesEditor({super.key, this.entityId, this.name});

  @override
  ConsumerState<NojoomPricesEditor> createState() => _NojoomPricesEditorState();
}

class _NojoomPricesEditorState extends ConsumerState<NojoomPricesEditor> {
  NojoomPricePage? _page;
  Object? _error;
  bool _loading = true;
  bool _saving = false;
  final Map<String, TextEditingController> _ctrls = {};

  NojoomRepository get _repo => NojoomRepository(ref.read(apiClientProvider));

  static String _key(NojoomPriceRow r) => '${r.sku}|${r.governorate ?? ''}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _bind(NojoomPricePage page) {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    _ctrls.clear();
    for (final r in page.rows) {
      _ctrls[_key(r)] = TextEditingController(text: r.own == null ? '' : Formatters.money(r.own!));
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await _repo.prices(entityId: widget.entityId);
      if (!mounted) return;
      setState(() {
        _page = page;
        _bind(page);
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

  List<NojoomPriceIn> _changes() {
    final out = <NojoomPriceIn>[];
    for (final r in _page?.rows ?? const <NojoomPriceRow>[]) {
      final text = _ctrls[_key(r)]?.text.trim() ?? '';
      final typed = text.isEmpty ? null : parseAmount(text)?.toDouble();
      if (text.isNotEmpty && typed == null) continue; // not a number: left as it was
      final before = r.own?.roundToDouble();
      final after = typed?.roundToDouble();
      if (before == after) continue;
      out.add(NojoomPriceIn(r.sku, r.governorate, after));
    }
    return out;
  }

  Future<void> _save(NojoomStrings s) async {
    final page = _page;
    if (page == null) return;
    final changes = _changes();
    if (changes.isEmpty) {
      showOk(context, s.noChanges);
      return;
    }
    setState(() => _saving = true);
    try {
      final r = await _repo.setPrices(page.entityId, changes);
      if (!mounted) return;
      setState(() {
        _page = r.page;
        _bind(r.page);
      });
      if (r.below > 0) {
        showError(context, s.belowCostSaved(r.below));
      } else {
        showOk(context, s.pricesSaved);
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _follow(NojoomStrings s) async {
    final page = _page;
    if (page == null) return;
    final isHq = page.entityType == 'INTESHAR';
    final ok = await showConfirm(
      context,
      title: s.followConfirmTitle,
      body: s.followConfirmBody,
      confirmLabel: isHq ? s.followNojoom : s.followAll,
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _saving = true);
    try {
      final p = await _repo.syncPrices(page.entityId);
      if (!mounted) return;
      setState(() {
        _page = p;
        _bind(p);
      });
      showOk(context, s.pricesSaved);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = NojoomStrings.of(context);
    final cs = Theme.of(context).colorScheme;
    final page = _page;
    if (_loading && page == null) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorState(error: _error!, onRetry: _load);
    if (page == null) return const SizedBox.shrink();
    final isHq = page.entityType == 'INTESHAR';
    final groups = <String, List<NojoomPriceRow>>{};
    for (final r in page.rows) {
      groups.putIfAbsent(r.sku, () => []).add(r);
    }
    return Column(children: [
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (widget.name != null)
            Text('${s.prices} · ${widget.name}', style: IntesharType.sans(16, color: cs.onSurface, w: FontWeight.w800)),
          Text(isHq ? s.pricesHelpHq : s.pricesHelpAccount(widget.name ?? ''),
              style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
          const SizedBox(height: 6),
          Row(children: [
            StampPill(
              label: page.synced ? s.synced : s.unsynced,
              color: page.synced ? context.status.neutral : context.tones.brand,
              filled: false,
            ),
            const Spacer(),
            TextButton(
              key: const ValueKey('nojoom-prices-follow'),
              onPressed: _saving || page.synced ? null : () => _follow(s),
              child: Text(isHq ? s.followNojoom : s.followAll),
            ),
          ]),
        ]),
      ),
      Expanded(
        child: page.rows.isEmpty
            ? EmptyState(message: s.noCards, dense: true)
            : ListView(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 16),
                children: [
                  for (final g in groups.values) ...[_group(s, g), const SizedBox(height: 12)],
                ],
              ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('nojoom-prices-save'),
              onPressed: _saving ? null : () => _save(s),
              child: _saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(s.save),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _group(NojoomStrings s, List<NojoomPriceRow> rows) {
    final cs = Theme.of(context).colorScheme;
    final lang = Localizations.localeOf(context).languageCode;
    final first = rows.first;
    return InkCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(first.name.isEmpty ? first.sku : first.name,
                style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w800)),
          ),
          if (!first.published) StampPill(label: s.notPublishedShort, color: context.status.warn, filled: false),
        ]),
        const SizedBox(height: 6),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                flex: 3,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    (r.governorate ?? '').isEmpty ? s.p('All provinces', 'كل المحافظات') : governorateLabel(r.governorate!, lang),
                    style: IntesharType.sans(13, color: cs.onSurface, w: FontWeight.w700),
                  ),
                  Wrap(spacing: 8, children: [
                    if (r.publicPrice != null)
                      Text('${s.publicPrice} ${Formatters.money(r.publicPrice!)}',
                          style: IntesharType.mono(11, color: cs.onSurfaceVariant)),
                    if (r.vendorPrice != null && r.vendorPrice! > 0)
                      Text('${s.ourCost} ${Formatters.money(r.vendorPrice!)}',
                          style: IntesharType.mono(11, color: cs.onSurfaceVariant)),
                  ]),
                  if (r.belowVendorPrice) ...[
                    const SizedBox(height: 4),
                    StampPill(label: s.belowCost, color: context.status.danger, icon: Icons.warning_amber_rounded),
                  ],
                ]),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(
                  key: ValueKey('nojoom-price-${_key(r)}'),
                  controller: _ctrls[_key(r)],
                  enabled: !_saving,
                  keyboardType: TextInputType.number,
                  inputFormatters: const [ThousandsInputFormatter()],
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: r.own == null ? s.follows : s.own,
                    hintText: r.inherited == null ? s.notPriced : Formatters.money(r.inherited!),
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                  ),
                ),
              ),
            ]),
          ),
      ]),
    );
  }
}
