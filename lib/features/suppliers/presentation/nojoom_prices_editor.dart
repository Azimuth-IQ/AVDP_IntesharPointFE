import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/suppliers/data/nojoom_repository.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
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

/// The prices HQ sets for one account (PROD-133; the owner, 25 Dec: only HQ sets them, at every level). A card has
/// two: what the main agent pays HQ, and what the shops pay.
///
/// * HQ's own page ([entityId] null): the numbers for everyone, one per governorate, as Al-Rabiaa prices its cards —
///   empty = the public price.
/// * A main agent: both numbers, for every governorate at once or one by one — empty = the numbers for everyone.
/// * A sub-agent: only what its shops pay — empty = its main agent's number.
///
/// Under each governorate stand our cost and the public price, and a red line when what is typed loses money. Such a
/// price is saved all the same: it is HQ's to decide.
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
  bool get _mayEdit => ref.read(authStateProvider).signedIn?.can({Capability.MANAGE_PRICING}) ?? false;

  static String _key(String sku, String? governorate, NojoomSide side) => '$sku|${governorate ?? ''}|${side.name}';

  /// The field of a card's one number for every governorate.
  static String _allKey(String sku, NojoomSide side) => _key(sku, NojoomPriceIn.everywhere, side);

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
      for (final side in page.sides) {
        if (!page.isHq) {
          // Sold in one governorate only: one field, whichever way its number was saved.
          final p = first.side(side);
          put(_allKey(first.sku, side), rows.length == 1 ? p.own ?? p.ownAll : p.ownAll);
          if (rows.length == 1) continue;
          if (rows.any((r) => r.side(side).own != null)) _split.add(first.sku);
        }
        for (final r in rows) {
          put(_key(r.sku, r.governorate, side), r.side(side).own);
        }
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
      final page = await _repo.prices(entityId: widget.entityId);
      if (mounted) _show(page);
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
      for (final side in page.sides) {
        if (!page.isHq) {
          final was = first.side(side);
          final all = _typed(_allKey(first.sku, side));
          if (rows.length == 1) {
            if (!changed(was.own ?? was.ownAll, all)) continue;
            out.add(NojoomPriceIn(first.sku, NojoomPriceIn.everywhere, side, all));
            if (was.own != null) out.add(NojoomPriceIn(first.sku, first.governorate, side, null));
            continue;
          }
          if (changed(was.ownAll, all)) out.add(NojoomPriceIn(first.sku, NojoomPriceIn.everywhere, side, all));
        }
        for (final r in rows) {
          final typed = _typed(_key(r.sku, r.governorate, side));
          if (changed(r.side(side).own, typed)) out.add(NojoomPriceIn(r.sku, r.governorate, side, typed));
        }
      }
    }
    return out;
  }

  /// What would be paid in a governorate with what is typed now. A sub-agent's page has no field for what is paid to
  /// HQ: that is its main agent's number.
  double? _pays(NojoomPricePage page, NojoomPriceRow r, NojoomSide side) => page.sides.contains(side)
      ? _typed(_key(r.sku, r.governorate, side)) ?? _typed(_allKey(r.sku, side)) ?? r.side(side).inherited
      : r.side(side).now;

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
    final s = NojoomStrings.of(context);
    final cs = Theme.of(context).colorScheme;
    final page = _page;
    if (_loading && page == null) return const Center(child: CircularProgressIndicator());
    if (page == null) return ErrorState(error: _error!, onRetry: _load);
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
                : page.sides.length == 1
                    ? s.editorHelpSub
                    : s.editorHelpMain,
            style: IntesharType.sans(13, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            StampPill(
              label: !page.follows ? s.hasOwn : (page.isHq ? s.publicPrices : s.followsAbove),
              color: page.follows ? context.status.neutral : context.tones.brand,
              filled: false,
            ),
            if (!page.follows && _mayEdit)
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
          _governorate(s, page, first, (side) => _field(s, _allKey(first.sku, side), side, first.side(side).inherited))
        else ...[
          if (!page.isHq) ...[
            _line(
              Text(s.allGovernorates, style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
              page,
              (side) => _field(s, _allKey(first.sku, side), side, first.side(side).inherited,
                  hint: {for (final r in rows) r.side(side).inherited}.length > 1 ? s.byGovernorate : null),
            ),
            Divider(height: 12, color: cs.outlineVariant),
          ],
          for (final r in rows)
            _governorate(
              s,
              page,
              r,
              split
                  ? (side) => _field(s, _key(r.sku, r.governorate, side), side,
                      (page.isHq ? null : _typed(_allKey(r.sku, side))) ?? r.side(side).inherited)
                  : (side) {
                      final v = _pays(page, r, side);
                      return NojoomFigure(s.side(side), v == null ? s.notPriced : Formatters.money(v));
                    },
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

  /// A governorate: the public price and our cost there, and a line when what is typed loses money or passes the
  /// public price.
  Widget _governorate(NojoomStrings s, NojoomPricePage page, NojoomPriceRow r, Widget Function(NojoomSide) cell) {
    final cs = Theme.of(context).colorScheme;
    final vendor = r.vendorPrice ?? 0;
    final public = r.publicPrice ?? 0;
    final cost = _pays(page, r, NojoomSide.cost);
    final price = _pays(page, r, NojoomSide.price);
    final note = cost != null && vendor > 0 && cost < vendor
        ? (s.belowVendor, context.status.danger)
        : price != null && cost != null && price < cost
            ? (s.belowCost, context.status.danger)
            : price != null && public > 0 && price > public
                ? (s.abovePublic, context.status.warn)
                : null;
    return _line(
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(s.gov(r.governorate), style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
        Wrap(spacing: 8, children: [
          if (public > 0)
            Text('${s.publicPrice} ${Formatters.money(public)}', style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
          if (vendor > 0)
            Text('${s.ourCost} ${Formatters.money(vendor)}', style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        ]),
        if (note != null) ...[
          const SizedBox(height: 4),
          StampPill(label: note.$1, color: note.$2, icon: Icons.warning_amber_rounded),
        ],
      ]),
      page,
      cell,
    );
  }

  /// A label with one cell per price: beside it where there is room, under it on a phone.
  Widget _line(Widget label, NojoomPricePage page, Widget Function(NojoomSide) cell) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: LayoutBuilder(builder: (context, box) {
          final cells = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (i, side) in page.sides.indexed) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(child: cell(side)),
            ],
          ]);
          if (box.maxWidth < 520) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [label, const SizedBox(height: 10), cells]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 2, child: label),
            const SizedBox(width: 12),
            Expanded(flex: 3, child: cells),
          ]);
        }),
      );

  /// A price's field. Empty, it follows [followed] (or shows [hint]) and says so under it.
  Widget _field(NojoomStrings s, String key, NojoomSide side, double? followed, {String? hint}) => TextField(
        key: ValueKey('nojoom-price-$key'),
        controller: _ctrls[key],
        enabled: !_saving && _mayEdit,
        keyboardType: TextInputType.number,
        inputFormatters: const [ThousandsInputFormatter()],
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          isDense: true,
          labelText: s.side(side),
          hintText: hint ?? (followed == null ? s.notPriced : Formatters.money(followed)),
          helperText: _typed(key) == null ? s.follows : s.own,
          floatingLabelBehavior: FloatingLabelBehavior.always,
        ),
      );
}
