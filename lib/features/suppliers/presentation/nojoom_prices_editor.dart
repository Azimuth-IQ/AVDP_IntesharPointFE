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
import 'package:inteshar/features/suppliers/presentation/asiacell_items.dart';
import 'package:inteshar/features/suppliers/presentation/asiacell_strings.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_widgets.dart';
import 'package:inteshar/shared/widgets/app_snackbar.dart';
import 'package:inteshar/shared/widgets/confirm_dialog.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/empty_state.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';

/// Opens one account's prices over the page it was asked from ([entityId] null = HQ's, for everyone). The sheet has a
/// messenger of its own: a toast on the page below — «saved», or the warning that a price loses money — would sit
/// under the sheet, unseen.
Future<void> showNojoomPrices(BuildContext context, {required Supplier supplier, String? entityId, required String title}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.92,
        child: ScaffoldMessenger(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: SafeArea(child: NojoomPricesEditor(supplier: supplier, entityId: entityId, title: title)),
          ),
        ),
      ),
    );

/// The prices HQ sets for one account (PROD-133; the owner, 25 Dec: only HQ sets them, at every level). A card has one
/// price: the shops pay it, and the same comes off the main agent's amount (the owner, 26 Dec).
///
/// * HQ's own page ([entityId] null): the numbers for everyone, one per governorate, as Al-Rabiaa prices its cards —
///   empty = the public price.
/// * A main agent: one number for every governorate at once, or one by one — empty = the numbers for everyone.
/// * A sub-agent: the same for its own shops — empty = its main agent's number.
///
/// Under each governorate stand our cost and the public price, and a red line when what is typed loses money. Such a
/// price is saved all the same: it is HQ's to decide.
///
/// Asiacell's top-ups and bundles (PROD-057) have one price for the whole country and no public price to fall back on:
/// an item HQ left empty is not sold. They stand in the parts the shops see.
class NojoomPricesEditor extends ConsumerStatefulWidget {
  final Supplier supplier;
  final String? entityId;
  final String title;
  const NojoomPricesEditor({super.key, required this.supplier, this.entityId, required this.title});

  @override
  ConsumerState<NojoomPricesEditor> createState() => _NojoomPricesEditorState();
}

class _NojoomPricesEditorState extends ConsumerState<NojoomPricesEditor> {
  NojoomPricePage? _page;

  /// Asiacell's families, in HQ's order.
  List<NojoomGroup> _groups = const [];
  Object? _error;
  bool _loading = true;
  bool _saving = false;
  final Map<String, TextEditingController> _ctrls = {};

  /// An agent's cards that are priced governorate by governorate.
  final Set<String> _split = {};

  NojoomRepository get _repo => NojoomRepository(ref.read(apiClientProvider), widget.supplier);
  bool get _mayEdit => ref.read(authStateProvider).signedIn?.can({Capability.MANAGE_PRICING}) ?? false;

  static String _key(String sku, String? governorate) => '$sku|${governorate ?? ''}';

  /// The field of a card's one number for every governorate.
  static String _allKey(String sku) => _key(sku, NojoomPriceIn.everywhere);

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
      final NojoomPriceRow(:sku, :price) = rows.first;
      if (!page.isHq) {
        // Sold in one governorate only: one field, whichever way its number was saved.
        put(_allKey(sku), rows.length == 1 ? price.own ?? price.ownAll : price.ownAll);
        if (rows.length == 1) continue;
        if (rows.any((r) => r.price.own != null)) _split.add(sku);
      }
      for (final r in rows) {
        put(_key(r.sku, r.governorate), r.price.own);
      }
    }
  }

  void _show(NojoomPricePage page) => setState(() {
        _page = page;
        _bind(page);
        _loading = false;
      });

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final all = await Future.wait<Object>([
        _repo.prices(entityId: widget.entityId),
        if (widget.supplier == Supplier.asiacell) _repo.groups(),
      ]);
      if (!mounted) return;
      if (all.length > 1) _groups = all[1] as List<NojoomGroup>;
      _show(all[0] as NojoomPricePage);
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
      if (!page.isHq) {
        final NojoomPriceRow(:sku, :governorate, price: was) = rows.first;
        final all = _typed(_allKey(sku));
        if (rows.length == 1) {
          if (!changed(was.own ?? was.ownAll, all)) continue;
          out.add(NojoomPriceIn(sku, NojoomPriceIn.everywhere, all));
          if (was.own != null) out.add(NojoomPriceIn(sku, governorate, null));
          continue;
        }
        if (changed(was.ownAll, all)) out.add(NojoomPriceIn(sku, NojoomPriceIn.everywhere, all));
      }
      for (final r in rows) {
        final typed = _typed(_key(r.sku, r.governorate));
        if (changed(r.price.own, typed)) out.add(NojoomPriceIn(r.sku, r.governorate, typed));
      }
    }
    return out;
  }

  /// The price in a governorate with what is typed now.
  double? _now(NojoomPriceRow r) =>
      _typed(_key(r.sku, r.governorate)) ?? _typed(_allKey(r.sku)) ?? r.price.inherited;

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
      final now = await _repo.setPrices(page.entityId, changes);
      if (!mounted) return;
      _show(now);
      now.losing > 0 ? showError(context, s.savedLosing(now.losing)) : showOk(context, s.pricesSaved);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _follow(NojoomStrings s) async {
    final page = _page;
    if (page == null) return;
    final ok = await showConfirm(
      context,
      title: s.followConfirmTitle,
      body: s.followConfirmBody,
      confirmLabel: page.isHq ? s.followPublic : s.followAll,
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _saving = true);
    try {
      final now = await _repo.syncPrices(page.entityId);
      if (!mounted) return;
      _show(now);
      showOk(context, s.pricesSaved);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = NojoomStrings.of(context, widget.supplier);
    final cs = Theme.of(context).colorScheme;
    final page = _page;
    if (_loading && page == null) return const Center(child: CircularProgressIndicator());
    if (page == null) return ErrorState(error: _error!, onRetry: _load);
    // Asiacell: what HQ left empty is not sold, so on HQ's own page that is what counts — and «follow» would empty all.
    final unpriced = s is AsiacellStrings && page.isHq ? page.rows.where((r) => _now(r) == null).length : null;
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
          Text(
            page.isHq
                ? s.editorHelpHq
                : page.entityType == 'AGENT2'
                    ? s.editorHelpSub
                    : s.editorHelpMain,
            style: IntesharType.sans(13, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (s is AsiacellStrings && unpriced != null)
              StampPill(
                label: unpriced == 0 ? s.allPriced : s.unpriced(unpriced),
                color: unpriced == 0 ? context.status.success : context.status.warn,
                filled: false,
              )
            else
              StampPill(
                label: !page.follows ? s.hasOwn : (page.isHq ? s.publicPrices : s.followsAbove),
                color: page.follows ? context.status.neutral : context.tones.brand,
                filled: false,
              ),
            if (!page.follows && unpriced == null && _mayEdit)
              TextButton(
                key: const ValueKey('nojoom-prices-follow'),
                onPressed: _saving ? null : () => _follow(s),
                child: Text(page.isHq ? s.followPublic : s.followAll),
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
                  if (s is AsiacellStrings)
                    _parts(s, page)
                  else
                    for (final rows in _cards(page)) ...[_card(s, page, rows), const SizedBox(height: 12)],
                ],
              ),
      ),
      if (_mayEdit)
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

  /// Asiacell's list: a line for each item, with the price it has everywhere.
  Widget _parts(AsiacellStrings s, NojoomPricePage page) {
    // Before Asiacell is first opened nothing is on sale, so to say it of every item would say nothing.
    final opened = page.rows.any((r) => r.published);
    return AsiacellParts<NojoomPriceRow>(
      parts: asiacellSections(page.rows, kindOf: (r) => r.kind, groups: _groups, words: s),
      line: (p) => page.isHq
          ? s.pricedOf(p.items.where((r) => _now(r) != null).length, p.items.length)
          : s.ownOf(p.items.where((r) => _typed(_allKey(r.sku)) != null).length, p.items.length),
      item: (r) => _governorate(
        s,
        r,
        _field(s, page.isHq ? _key(r.sku, r.governorate) : _allKey(r.sku), r.price.inherited, hq: page.isHq),
        title: r.name.isEmpty ? r.sku : r.name,
        marks: [
          if (opened && !r.published) StampPill(label: s.notOnSale, color: context.status.warn, filled: false),
          if (!r.inStock) StampPill(label: s.paused, color: context.status.neutral, filled: false),
        ],
      ),
    );
  }

  Widget _card(NojoomStrings s, NojoomPricePage page, List<NojoomPriceRow> rows) {
    final cs = Theme.of(context).colorScheme;
    final first = rows.first;
    final split = page.isHq || _split.contains(first.sku);
    return InkCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              OwnDirectionText(first.name.isEmpty ? first.sku : first.name,
                  style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w800)),
              if ((first.company ?? '').isNotEmpty)
                Text(first.company!, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
            ]),
          ),
          if (!first.published) StampPill(label: s.notOnSale, color: context.status.warn, filled: false),
        ]),
        const SizedBox(height: 4),
        if (rows.length == 1 && !page.isHq)
          _governorate(s, first, _field(s, _allKey(first.sku), first.price.inherited))
        else ...[
          if (!page.isHq) ...[
            _line(
              Text(s.allGovernorates, style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
              _field(s, _allKey(first.sku), first.price.inherited,
                  hint: {for (final r in rows) r.price.inherited}.length > 1 ? s.byGovernorate : null),
            ),
            Divider(height: 12, color: cs.outlineVariant),
          ],
          for (final r in rows)
            _governorate(
              s,
              r,
              split
                  ? _field(s, _key(r.sku, r.governorate), _typed(_allKey(r.sku)) ?? r.price.inherited)
                  : NojoomFigure(s.price, _now(r) == null ? s.notPriced : Formatters.money(_now(r))),
            ),
          if (!split && _mayEdit)
            TextButton(
              key: ValueKey('nojoom-price-split-${first.sku}'),
              onPressed: () => setState(() => _split.add(first.sku)),
              child: Text(s.perGovernorate),
            ),
        ],
      ]),
    );
  }

  /// A governorate, or an item of Asiacell's ([title]): the public price and our cost, its price, and a line when that
  /// loses money or passes the public price.
  Widget _governorate(NojoomStrings s, NojoomPriceRow r, Widget price, {String? title, List<Widget> marks = const []}) {
    final cs = Theme.of(context).colorScheme;
    final vendor = r.vendorPrice ?? 0;
    final public = r.publicPrice ?? 0;
    // Asiacell's own amount for an item: only worth a word where it is not simply what HQ pays.
    final official = r.kind.amount ?? 0;
    final shown = public > 0 ? public : (official != vendor ? official : 0);
    final now = _now(r);
    final note = now == null
        ? null
        : vendor > 0 && now < vendor
            ? (s.belowCost, context.status.danger)
            : public > 0 && now > public
                ? (s.abovePublic, context.status.warn)
                : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _line(
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          OwnDirectionText(title ?? s.gov(r.governorate),
              style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
          Wrap(spacing: 8, children: [
            if (shown > 0)
              Text('${s.publicPrice} ${Formatters.money(shown)}', style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
            if (vendor > 0)
              Text('${s.ourCost} ${Formatters.money(vendor)}', style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
          ]),
          if (marks.isNotEmpty) ...[const SizedBox(height: 4), Wrap(spacing: 6, runSpacing: 4, children: marks)],
        ]),
        price,
      ),
      if (note != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: StampPill(label: note.$1, color: note.$2, icon: Icons.warning_amber_rounded),
        ),
    ]);
  }

  /// A label with its price beside it.
  Widget _line(Widget label, Widget price) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: label),
          const SizedBox(width: 12),
          SizedBox(width: 152, child: price),
        ]),
      );

  /// A price's field. Empty, it follows [followed] (or shows [hint]) and says so under it. On Asiacell's [hq] page there
  /// is nothing above to follow, so what is typed needs no word.
  Widget _field(NojoomStrings s, String key, double? followed, {String? hint, bool hq = false}) => TextField(
        key: ValueKey('nojoom-price-$key'),
        controller: _ctrls[key],
        enabled: !_saving && _mayEdit,
        keyboardType: TextInputType.number,
        inputFormatters: const [ThousandsInputFormatter()],
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          labelText: s.price,
          hintText: hint ?? (followed == null ? s.notPriced : Formatters.money(followed)),
          helperText: _typed(key) != null ? (hq ? ' ' : s.own) : (followed == null ? s.noPriceHint : s.follows),
          floatingLabelBehavior: FloatingLabelBehavior.always,
        ),
      );
}
