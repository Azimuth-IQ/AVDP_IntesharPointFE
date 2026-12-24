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

/// Opens one account's prices over the page it was asked from ([entityId] null = HQ's own). The sheet has a messenger
/// of its own: a toast on the page below — «saved», or the warning that a price is under our cost — would sit
/// under the sheet, unseen.
Future<void> showNojoomPrices(BuildContext context, {String? entityId, required String title}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.92,
        child: ScaffoldMessenger(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: SafeArea(child: NojoomPricesEditor(entityId: entityId, title: title)),
          ),
        ),
      ),
    );

/// HQ's Nojoom prices for one account (PROD-133). What a shop pays: its sub-agent's price, else its main agent's,
/// else HQ's. Only HQ opens this; a price below what Nojoom charges us is saved with a warning.
///
/// * A main agent or sub-agent ([entityId]): ONE price per card, in every governorate it sells in (the owner,
///   24 Dec) — empty = follows the level above. Under it, what its shops pay in each governorate, with our cost and
///   the public price; a governorate can be given a price of its own.
/// * HQ itself ([entityId] null): one price per governorate, as Nojoom prices its cards — empty = Nojoom's public price.
class NojoomPricesEditor extends ConsumerStatefulWidget {
  final String? entityId;
  final String title;
  const NojoomPricesEditor({super.key, this.entityId, required this.title});

  @override
  ConsumerState<NojoomPricesEditor> createState() => _NojoomPricesEditorState();
}

class _NojoomPricesEditorState extends ConsumerState<NojoomPricesEditor> {
  NojoomPricePage? _page;
  Object? _error;
  bool _loading = true;
  bool _saving = false;
  final Map<String, TextEditingController> _ctrls = {};

  /// An agent's cards that are priced governorate by governorate.
  final Set<String> _split = {};

  NojoomRepository get _repo => NojoomRepository(ref.read(apiClientProvider));

  static String _key(String sku, String? governorate) => '$sku|${governorate ?? ''}';

  /// The field of a card's one price, in every governorate.
  static String _allKey(String sku) => _key(sku, NojoomPriceIn.everywhere);

  static bool _isHq(NojoomPricePage page) => page.entityType == 'INTESHAR';

  static List<List<NojoomPriceRow>> _cards(NojoomPricePage page) {
    final by = <String, List<NojoomPriceRow>>{};
    for (final r in page.rows) {
      by.putIfAbsent(r.sku, () => []).add(r);
    }
    return by.values.toList();
  }

  /// What is typed in a field now; null when it is empty.
  double? _typed(String key) => parseAmount(_ctrls[key]?.text)?.toDouble();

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
    _split.clear();
    void put(String key, double? price) =>
        _ctrls[key] = TextEditingController(text: price == null ? '' : Formatters.money(price));
    for (final rows in _cards(page)) {
      final first = rows.first;
      if (!_isHq(page)) {
        // Sold in one governorate only: one field, whichever way its price was saved.
        final one = rows.length == 1;
        put(_allKey(first.sku), one ? first.own ?? first.ownAll : first.ownAll);
        if (one) continue;
        if (rows.any((r) => r.own != null)) _split.add(first.sku);
      }
      for (final r in rows) {
        put(_key(r.sku, r.governorate), r.own);
      }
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

  List<NojoomPriceIn> _changes(NojoomPricePage page) {
    final out = <NojoomPriceIn>[];
    bool changed(double? before, double? after) => before?.roundToDouble() != after?.roundToDouble();
    for (final rows in _cards(page)) {
      final first = rows.first;
      if (!_isHq(page)) {
        final all = _typed(_allKey(first.sku));
        if (rows.length == 1) {
          if (!changed(first.own ?? first.ownAll, all)) continue;
          out.add(NojoomPriceIn(first.sku, NojoomPriceIn.everywhere, all));
          if (first.own != null) out.add(NojoomPriceIn(first.sku, first.governorate, null));
          continue;
        }
        if (changed(first.ownAll, all)) out.add(NojoomPriceIn(first.sku, NojoomPriceIn.everywhere, all));
      }
      for (final r in rows) {
        final typed = _typed(_key(r.sku, r.governorate));
        if (changed(r.own, typed)) out.add(NojoomPriceIn(r.sku, r.governorate, typed));
      }
    }
    return out;
  }

  /// What the account's shops would pay in a governorate with what is typed now.
  double? _pays(NojoomPriceRow r) => _typed(_key(r.sku, r.governorate)) ?? _typed(_allKey(r.sku)) ?? r.inherited;

  Future<void> _save(NojoomStrings s) async {
    final page = _page;
    if (page == null) return;
    final changes = _changes(page);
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
    final isHq = _isHq(page);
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
    final isHq = _isHq(page);
    return Column(children: [
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(widget.title, style: IntesharType.sans(16, color: cs.onSurface, w: FontWeight.w800)),
            ),
            IconButton(
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.maybePop(context),
            ),
          ]),
          Text(isHq ? s.pricesHelpHq : s.pricesHelpAccount, style: IntesharType.sans(13, color: cs.onSurfaceVariant)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            StampPill(
              label: !page.synced ? s.unsynced : isHq ? s.followsNojoom : s.synced,
              color: page.synced ? context.status.neutral : context.tones.brand,
              filled: false,
            ),
            if (!page.synced)
              TextButton(
                key: const ValueKey('nojoom-prices-follow'),
                onPressed: _saving ? null : () => _follow(s),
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
                  for (final rows in _cards(page)) ...[_card(s, rows, isHq), const SizedBox(height: 12)],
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

  Widget _card(NojoomStrings s, List<NojoomPriceRow> rows, bool isHq) {
    final cs = Theme.of(context).colorScheme;
    final first = rows.first;
    final one = rows.length == 1;
    final split = isHq || _split.contains(first.sku);
    final inherited = {for (final r in rows) r.inherited};
    return InkCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(first.name.isEmpty ? first.sku : first.name,
                style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w800)),
          ),
          if (!first.published) StampPill(label: s.notPublishedShort, color: context.status.warn, filled: false),
        ]),
        if (!isHq) ...[
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              flex: 3,
              child: Text(one ? s.price : s.allGovernorates,
                  style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: _field(s, _allKey(first.sku),
                  hint: inherited.length > 1
                      ? s.byGovernorate
                      : first.inherited == null
                          ? s.notPriced
                          : Formatters.money(first.inherited!)),
            ),
          ]),
          const SizedBox(height: 4),
          Divider(height: 12, color: cs.outlineVariant),
        ] else
          const SizedBox(height: 6),
        for (final r in rows) _governorate(s, r, field: split && !(one && !isHq), isHq: isHq),
        if (!isHq && !one && !split)
          TextButton(
            key: ValueKey('nojoom-price-split-${first.sku}'),
            onPressed: () => setState(() => _split.add(first.sku)),
            child: Text(s.perGovernorate),
          ),
      ]),
    );
  }

  /// A governorate: the public price and our cost there, a warning when what is typed loses money or passes the
  /// public price, and either a field of its own or what its shops pay.
  Widget _governorate(NojoomStrings s, NojoomPriceRow r, {required bool field, required bool isHq}) {
    final cs = Theme.of(context).colorScheme;
    final lang = Localizations.localeOf(context).languageCode;
    final pays = _pays(r);
    final cost = r.vendorPrice ?? 0;
    final public = r.publicPrice ?? 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          flex: 3,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              (r.governorate ?? '').isEmpty ? s.allGovernorates : governorateLabel(r.governorate!, lang),
              style: IntesharType.sans(13, color: cs.onSurface, w: FontWeight.w700),
            ),
            Wrap(spacing: 8, children: [
              if (public > 0)
                Text('${s.publicPrice} ${Formatters.money(public)}',
                    style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
              if (cost > 0)
                Text('${s.ourCost} ${Formatters.money(cost)}', style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
            ]),
            if (pays != null && cost > 0 && pays < cost) ...[
              const SizedBox(height: 4),
              StampPill(label: s.belowCost, color: context.status.danger, icon: Icons.warning_amber_rounded),
            ] else if (pays != null && public > 0 && pays > public) ...[
              const SizedBox(height: 4),
              StampPill(label: s.abovePublic, color: context.status.warn, icon: Icons.info_outline),
            ],
          ]),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: field
              ? _field(s, _key(r.sku, r.governorate), hint: _followed(s, r, isHq))
              : Text(pays == null ? s.notPriced : s.pays(Formatters.money(pays)),
                  textAlign: TextAlign.end, style: IntesharType.sans(13, color: cs.onSurface, w: FontWeight.w700)),
        ),
      ]),
    );
  }

  /// What an empty governorate field falls back to: the card's own price, else the level above.
  String _followed(NojoomStrings s, NojoomPriceRow r, bool isHq) {
    final v = (isHq ? null : _typed(_allKey(r.sku))) ?? r.inherited;
    return v == null ? s.notPriced : Formatters.money(v);
  }

  Widget _field(NojoomStrings s, String key, {required String hint}) => TextField(
        key: ValueKey('nojoom-price-$key'),
        controller: _ctrls[key],
        enabled: !_saving,
        keyboardType: TextInputType.number,
        inputFormatters: const [ThousandsInputFormatter()],
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          isDense: true,
          labelText: _typed(key) == null ? s.follows : s.own,
          hintText: hint,
          floatingLabelBehavior: FloatingLabelBehavior.always,
        ),
      );
}
