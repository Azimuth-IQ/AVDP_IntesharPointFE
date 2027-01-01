import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/companies/data/company_repository.dart';
import 'package:inteshar/features/companies/domain/company.dart';
import 'package:inteshar/features/inventory/domain/sku_from_name.dart';
import 'package:inteshar/features/inventory/data/definition_repository.dart';
import 'package:inteshar/features/inventory/domain/copy_as.dart';
import 'package:inteshar/features/inventory/domain/product_definition.dart';
import 'package:inteshar/features/inventory/domain/voucher_import.dart' show companiesOfCards, companyOfCard;
import 'package:inteshar/features/inventory/domain/voucher_template.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:inteshar/shared/widgets/app_search_field.dart';
import 'package:inteshar/shared/widgets/app_snackbar.dart';
import 'package:inteshar/shared/widgets/confirm_dialog.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/empty_state.dart';
import 'package:inteshar/shared/widgets/image_upload_field.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/loading_state.dart';
import 'package:inteshar/shared/widgets/multi_select.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';
import 'package:inteshar/shared/widgets/responsive.dart';
import 'package:inteshar/shared/widgets/sheet_frame.dart';

class DefinitionsPage extends ConsumerStatefulWidget {
  /// PROD-199: opened from a company, the page lists that company's cards only.
  final String? companyId;
  const DefinitionsPage({super.key, this.companyId});

  @override
  ConsumerState<DefinitionsPage> createState() => _DefinitionsPageState();
}

class _DefinitionsPageState extends ConsumerState<DefinitionsPage> {
  List<ProductDefinition>? _defs;
  Object? _error;
  bool _loading = true;
  String _search = '';

  /// PROD-199: one company's cards; null = every card, '' = the cards of no company.
  late String? _company = widget.companyId;
  List<Company> _companies = const [];

  /// Category ids with a delete in flight (UX-87) — guards BOTH entry points.
  final Set<String> _deleting = {};

  /// UX-11: multi-select over the catalog. Clearing out a retired provider's
  /// denominations was one swipe-or-menu, one confirm and one reload per SKU.
  SelectionState _selection = SelectionState.off;
  bool _bulkBusy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(DefinitionsPage old) {
    super.didUpdateWidget(old);
    // The side menu's «الكتالوج» on top of a company's cards is the same page with another address.
    if (old.companyId != widget.companyId) _company = widget.companyId;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final repo = DefinitionRepository(api);
      // The names for the company list. Without them the page is the plain catalog, as before.
      final reading = CompanyRepository(api).readAll().catchError((Object _) => <Company>[]);
      final defs = await repo.readAll();
      final companies = await reading;
      if (mounted) {
        setState(() {
          _companies = companies;
          _defs = orderDefinitions(defs); // PROD-084: HQ's «الترتيب», then by name
          _selection = _selection.retain(defs.map((d) => d.id));
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// UX-11: the catalog's one bulk lever.
  ///
  /// Deliberately WITHOUT the `force: true` override the single-row delete
  /// offers. A category that still has vouchers answers 409, and the row delete
  /// then shows the server's explanation and asks whether to delete anyway —
  /// that is a per-category judgement about live stock, and answering it forty
  /// times inside a loop is not a batch operation, it is forty decisions with
  /// the reading removed. So a 409 here simply FAILS that row: it stays ticked,
  /// the message names it, and the operator handles those few in the row menu
  /// where the explanation is.
  List<BulkAction> _bulkActions(AppLocalizations l) {
    final repo = DefinitionRepository(ref.read(apiClientProvider));
    return [
      BulkAction(
        label: l.defsDelete,
        icon: Icons.delete_outline,
        // The only irreversible batch in the app so far: prices and stock hang
        // off these ids. The operator types the count before the button lives.
        severity: BulkSeverity.irreversible,
        title: (n) => _catalogAr
            ? 'حذف $n فئة نهائياً؟'
            : 'Permanently delete $n categories?',
        body: (_) => _catalogAr
            ? 'تُحذف هذه الفئات نهائياً. الفئات التي ما زالت تحتوي قسائم سترفض وتبقى محددة لتعالجها من قائمة الصف.'
            : 'These categories are deleted permanently. Any that still hold vouchers will refuse and stay selected — handle those from the row menu.',
        run: (id) => repo.delete(id),
      ),
    ];
  }

  bool get _catalogAr =>
      Localizations.localeOf(context).languageCode == 'ar';

  // PROD-204: a user of HQ may have been given the catalog to read, without changing or without deleting.
  bool get _mayEdit => ref.shows('hq.catalog.edit');
  bool get _mayDelete => ref.shows('hq.catalog.delete');

  Future<void> _showForm({ProductDefinition? existing}) async {
    final l = AppLocalizations.of(context)!;
    final api = ref.read(apiClientProvider);
    List<Company> companies = [];
    try {
      companies = await CompanyRepository(api).readAll();
    } catch (_) {
      // Non-fatal: the category can be saved without a company.
    }
    if (!mounted) return;
    // PROD-199: a card added from a company's list belongs to that company.
    final given = existing == null ? (_company ?? '') : existing.companyId;
    String? selectedCompanyId = given.isEmpty ? null : given;
    String imageUrl = existing?.imageUrl ?? '';
    // Supplier (live) category: bought from Al-Rabiaa at the moment of sale, never uploaded.
    // Offered only while suppliers are switched on, or to switch an existing one back.
    final auth = ref.read(authStateProvider).valueOrNull;
    final suppliersOn = auth is AuthAuthenticated && auth.entity.suppliersEnabled;
    bool live = existing?.isLive ?? false;
    // PROD-057: a top-up or bundle of Asiacell's comes from Masal's list and stays what it is.
    final topUp = existing?.supplier == Supplier.asiacell;
    // PROD-177: a card nobody set follows its company.
    CopyAs copyAs = existing?.copyAs ?? CopyAs.company;
    // UX-75: the document id is generated here and never shown. It is a storage
    // key with no format rule and no uniqueness check the operator could satisfy,
    // and stock and prices hang off it — the operator-facing identity is the SKU,
    // which the form asks for properly.
    final id = existing?.id ?? 'def-${DateTime.now().millisecondsSinceEpoch}';
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final skuCtrl = TextEditingController(text: existing?.sku ?? '');
    // UX-70: this field is money and is now typed like every other money field
    // in the app — thousands-grouped as you type, read back with [parseAmount].
    // So it also has to OPEN grouped, or the first keystroke would reformat a
    // number the operator never touched.
    final existingPrice = num.tryParse(existing?.defaultPrice ?? '');
    final priceCtrl = TextEditingController(
      text: existingPrice == null
          ? (existing?.defaultPrice ?? '')
          : Formatters.money(existingPrice),
    );
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    // PROD-084: «الترتيب» — empty = unset (after the ordered categories).
    final orderCtrl = TextEditingController(
        text: (existing?.displayOrder ?? 0) > 0 ? '${existing!.displayOrder}' : '');
    // PROD-157, PROD-166: empty = no limit of its own.
    String limit(int? n) => (n ?? 0) > 0 ? '$n' : '';
    final dayCtrl = TextEditingController(text: limit(existing?.dailyLimit));
    final saleCtrl = TextEditingController(text: limit(existing?.maxPerSale));

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _DefinitionFormSheet(
        title: existing == null ? l.defsFormTitleNew : l.defsFormTitleEdit,
        nameCtrl: nameCtrl,
        skuCtrl: skuCtrl,
        priceCtrl: priceCtrl,
        descCtrl: descCtrl,
        orderCtrl: orderCtrl,
        dayCtrl: dayCtrl,
        saleCtrl: saleCtrl,
        isNew: existing == null,
        companies: companies,
        initialCompanyId: selectedCompanyId,
        onCompanyChanged: (v) => selectedCompanyId = v,
        initialImageUrl: imageUrl,
        onImageUrlChanged: (v) => imageUrl = v,
        showLive: (suppliersOn || live) && !topUp,
        topUp: topUp,
        initialLive: live,
        onLiveChanged: (v) => live = v,
        initialCopyAs: copyAs,
        onCopyAsChanged: (v) => copyAs = v,
        onSave: () async {
          final repo = DefinitionRepository(api);
          final def = ProductDefinition(
            id: id,
            name: nameCtrl.text.trim(),
            sku: skuCtrl.text.trim().toUpperCase(),
            // UX-70: the field carries separators now, so the digits go to the
            // server — `"5,000"` on the wire would land as a null Double.
            defaultPrice:
                (parseAmount(priceCtrl.text) ?? 0).toString(),
            description: descCtrl.text.trim(),
            companyId: selectedCompanyId ?? '',
            imageUrl: imageUrl,
            template: existing?.template ?? const VoucherTemplate(),
            displayOrder: int.tryParse(orderCtrl.text.trim()) ?? 0, // PROD-084
            copyAs: topUp ? null : copyAs, // PROD-177
            dailyLimit: int.tryParse(dayCtrl.text.trim()) ?? 0,
            maxPerSale: topUp || live ? null : int.tryParse(saleCtrl.text.trim()) ?? 0,
            // Sent only when it changes something: a body without it keeps what the
            // server has stored.
            fulfilment: topUp ? '' : live ? 'LIVE' : ((existing?.isLive ?? false) ? 'STOCK' : ''),
            supplierId: topUp || !live ? '' : Supplier.rabiaa.id,
          );
          if (existing == null) {
            await repo.create(def);
          } else {
            await repo.update(def);
          }
          if (ctx.mounted) Navigator.pop(ctx);
          _load();
        },
      ),
    );
  }

  /// UX-87: the confirm closes the instant it is tapped and the DELETE then ran
  /// unguarded — and this category has TWO delete entry points (the swipe and
  /// the row menu), so the second tap did not even have to be on the same
  /// control. [_deleting] gates both, and the row goes inert while it runs.
  ///
  /// The forced retry is a loop rather than recursion so the guard is held for
  /// the whole sequence instead of blocking its own second pass.
  Future<void> _delete(ProductDefinition def) async {
    final l = AppLocalizations.of(context)!;
    if (_deleting.contains(def.id)) return;
    final confirmed = await showConfirm(
      context,
      title: l.defsDeleteTitle,
      body: l.defsDeleteConfirm(def.name),
      confirmLabel: l.defsDelete,
      cancelLabel: l.defsCancel,
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    var force = false;
    while (true) {
      setState(() => _deleting.add(def.id));
      Object? failure;
      try {
        await DefinitionRepository(ref.read(apiClientProvider))
            .delete(def.id, force: force);
      } catch (e) {
        failure = e;
      }
      if (!mounted) return;
      setState(() => _deleting.remove(def.id));
      if (failure == null) {
        await _load();
        return;
      }
      final apiErr = ApiException.from(failure);
      // 409 = the category still has vouchers referencing it. Show the backend's
      // explanatory message and offer a forced delete (admin override).
      if (apiErr?.statusCode == 409 && !force) {
        final again = await showConfirm(
          context,
          title: l.defsDeleteTitle,
          body: apiErr!.message,
          confirmLabel: l.defsDeleteAnyway,
          cancelLabel: l.defsCancel,
          destructive: true,
        );
        if (!again || !mounted) return;
        force = true;
        continue;
      }
      showError(context, apiErr?.message ?? failure);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;

    if (_loading) {
      return LoadingState(
        message: Localizations.localeOf(context).languageCode == 'ar'
            ? 'جارٍ تحميل الفئات…'
            : 'Loading categories…',
      );
    }
    if (_error != null) {
      return ErrorState(error: _error!, onRetry: _load);
    }

    final all = _defs ?? [];
    final choices = companiesOfCards(all, _companies);
    // A company without a card still opens (empty) from its own line.
    final opened = _companies.where((c) => c.id == _company);
    if (opened.isNotEmpty && !choices.any((c) => c.$1 == _company)) choices.insert(0, (opened.first.id, opened.first.name));
    final company = choices.any((c) => c.$1 == _company) ? _company : null;
    final defs = company == null ? all : [for (final d in all) if (companyOfCard(d, _companies) == company) d];
    final filtered = _search.isEmpty
        ? defs
        : defs.where((d) {
            final q = _search.toLowerCase();
            return d.name.toLowerCase().contains(q) ||
                d.sku.toLowerCase().contains(q) ||
                d.description.toLowerCase().contains(q);
          }).toList();

    return Scaffold(
      body: MaxWidthBox(
        child: Column(
          children: [
            PageHeader(
              eyebrow: l.navCatalog,
              title: l.navCatalog,
              subtitle: l.defsSubtitle,
              trailing: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: IntesharSpacing.lg, vertical: IntesharSpacing.sm2),
                decoration: BoxDecoration(
                  color: context.tones.brand.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(IntesharRadii.pill),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      defs.length.toString(),
                      style: IntesharType.display(20,
                          color: context.tones.brandInk, w: FontWeight.w900),
                    ),
                    const SizedBox(width: IntesharSpacing.sm),
                    Text(
                      l.defsTitlesLabel,
                      style: IntesharType.sans(14,
                          color: context.tones.brandInk, w: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 16, 12),
              child: Column(
                children: [
                  Row(children: [
                    Expanded(
                      child: TextField(
                        // UX-12: the catalog is a find-a-SKU screen on the HQ web
                        // console, so the caret starts in the box there. Never on a
                        // handheld — see `desktopSearchAutofocus`.
                        autofocus: desktopSearchAutofocus(context),
                        enabled: !_bulkBusy,
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          hintText: l.defsSearchHint,
                          prefixIcon: const Icon(Icons.search, size: 18),
                        ),
                        onChanged: (v) => setState(() => _search = v),
                      ),
                    ),
                    if (_mayDelete)
                      SelectionModeButton(
                        state: _selection,
                        enabled: !_bulkBusy,
                        onChanged: (v) => setState(() => _selection = v),
                      ),
                  ]),
                  if (choices.length > 1 || company != null) ...[
                    const SizedBox(height: IntesharSpacing.sm),
                    DropdownButtonFormField<String?>(
                      key: const Key('catalog-company'),
                      initialValue: company,
                      isExpanded: true,
                      decoration: const InputDecoration(
                          isDense: true, prefixIcon: Icon(Icons.business_outlined, size: 18)),
                      items: [
                        DropdownMenuItem<String?>(value: null, child: Text(_catalogAr ? 'كل الشركات' : 'All companies')),
                        for (final (id, name) in choices)
                          DropdownMenuItem<String?>(
                              value: id,
                              child: Text(id.isEmpty ? (_catalogAr ? 'بدون شركة' : 'No company') : name,
                                  overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: _bulkBusy ? null : (v) => setState(() => _company = v),
                    ),
                  ],
                  if (_selection.active) ...[
                    const SizedBox(height: IntesharSpacing.sm),
                    SelectionBar(
                      state: _selection,
                      // The FILTERED rows: "select shown" during a search must
                      // never reach SKUs the search is hiding.
                      visibleIds: [for (final d in filtered) d.id],
                      onChanged: (v) => setState(() => _selection = v),
                      onBusyChanged: (b) => setState(() => _bulkBusy = b),
                      onCompleted: _load,
                      unit: const BulkUnit(ar: 'فئة', en: 'categories'),
                      actions: _bulkActions(l),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? EmptyState(
                      message: defs.isEmpty
                          ? (company == null
                              ? l.defsEmptyFirst
                              : (_catalogAr ? 'لا توجد فئات لهذه الشركة بعد.' : 'This company has no cards yet.'))
                          : l.defsEmptySearch(_search),
                      actionLabel: defs.isEmpty && _mayEdit ? l.defsAddFirst : null,
                      onAction: defs.isEmpty && _mayEdit ? () => _showForm() : null,
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: CustomScrollView(
                        slivers: [
                          SliverPadding(
                            padding: const EdgeInsetsDirectional.fromSTEB(
                                16, 0, 16, 24),
                            sliver: SliverToBoxAdapter(
                              child: InkCard(
                                density: CardDensity.flush,
                                child: Column(
                                  children: [
                                    // Column header
                                    Padding(
                                      padding: const EdgeInsetsDirectional
                                          .fromSTEB(16, 10, 12, 10),
                                      child: _DefsTableHeader(l: l),
                                    ),
                                    const Hairline(),
                                    // Rows
                                    ...filtered.asMap().entries.map((entry) {
                                      final i = entry.key;
                                      final def = entry.value;
                                      return Column(
                                        children: [
                                          Dismissible(
                                            key: ValueKey(def.id),
                                            // UX-11: swipe-to-delete is off in
                                            // selection mode — a horizontal drag
                                            // over a list being ticked is a
                                            // mis-swipe, not a delete.
                                            direction: _selection.active || !_mayDelete
                                                ? DismissDirection.none
                                                : DismissDirection.endToStart,
                                            background: Container(
                                              alignment: AlignmentDirectional
                                                  .centerEnd,
                                              padding:
                                                  const EdgeInsetsDirectional
                                                      .only(end: 22),
                                              decoration: BoxDecoration(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .error
                                                    .withValues(alpha: 0.10),
                                              ),
                                              child: StampPill(
                                                label: l.defsDelete,
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .error,
                                                icon: Icons.delete_outline,
                                              ),
                                            ),
                                            confirmDismiss: (_) async {
                                              await _delete(def);
                                              return false;
                                            },
                                            child: _DefinitionRow(
                                              def: def,
                                              busy: _deleting.contains(def.id) ||
                                                  _bulkBusy,
                                              selecting: _selection.active,
                                              selected:
                                                  _selection.contains(def.id),
                                              onSelect: () => setState(() =>
                                                  _selection =
                                                      _selection.toggle(def.id)),
                                              onEdit: _mayEdit ? () => _showForm(existing: def) : null,
                                              onDelete: _mayDelete ? () => _delete(def) : null,
                                            ),
                                          ),
                                          if (i < filtered.length - 1)
                                            const Hairline(),
                                        ],
                                      );
                                    }),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
      floatingActionButton: !_mayEdit
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _showForm(),
              icon: const Icon(Icons.add),
              label: Text(l.defsNewDenomination),
            ),
    );
  }
}

// ── Table header ─────────────────────────────────────────────────────────────

class _DefsTableHeader extends StatelessWidget {
  final AppLocalizations l;
  const _DefsTableHeader({required this.l});

  @override
  Widget build(BuildContext context) {
    final style =
        IntesharType.sans(11, color: IntesharColors.lichen, w: FontWeight.w700);
    return Row(
      children: [
        // SKU avatar placeholder width
        const SizedBox(width: 52),
        Expanded(child: Text(l.defsFieldName, style: style)),
        SizedBox(
          width: 120,
          child: Text(l.defsPrice, textAlign: TextAlign.end, style: style),
        ),
        // Edit button placeholder
        const SizedBox(width: 40),
      ],
    );
  }
}

// ── Definition row ────────────────────────────────────────────────────────────

class _DefinitionRow extends StatefulWidget {
  final ProductDefinition def;

  /// A delete is in flight for this row — every control is inert (UX-87).
  final bool busy;

  /// UX-11: the list is in selection mode, so the row ticks instead of editing.
  final bool selecting;
  final bool selected;
  final VoidCallback onSelect;

  /// Null = not open to this user of HQ (PROD-204).
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  const _DefinitionRow(
      {required this.def,
      this.busy = false,
      this.selecting = false,
      this.selected = false,
      required this.onSelect,
      this.onEdit,
      this.onDelete});

  @override
  State<_DefinitionRow> createState() => _DefinitionRowState();
}

class _DefinitionRowState extends State<_DefinitionRow> {
  bool _hover = false;

  String? _limitsLine(bool ar) {
    final day = widget.def.dailyLimit ?? 0, sale = widget.def.maxPerSale ?? 0;
    if (day <= 0 && sale <= 0) return null;
    final parts = [
      if (day > 0) ar ? '$day باليوم' : '$day a day',
      if (sale > 0) ar ? '$sale بالعملية' : '$sale a sale',
    ].join(' · ');
    return ar ? 'حد كل نقطة: $parts' : 'Limit per shop: $parts';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context)!;

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: InkWell(
        onTap: widget.busy
            ? null
            : (widget.selecting ? widget.onSelect : widget.onEdit),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 4, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (widget.selecting) ...[
                SelectionCheckbox(
                  selected: widget.selected,
                  semanticLabel: widget.def.name,
                  onChanged: widget.busy ? null : (_) => widget.onSelect(),
                ),
                const SizedBox(width: IntesharSpacing.xs),
              ],
              // SKU tile — saffron on hover, recessed otherwise
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: _hover
                      ? context.tones.brand
                      : cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(IntesharRadii.sm),
                ),
                alignment: Alignment.center,
                child: monoText(
                  widget.def.sku,
                  // UX-127: was an off-scale 13. `body` is monoText's own step
                  // and the size the identical SKU tile on the inventory screen
                  // uses — a longer SKU also has to fit this 42px tile.
                  size: IntesharScale.body,
                  // Hover paints the tile with the brand, so the SKU rides on
                  // the measured on-brand foreground, not a fixed ink.
                  color: _hover ? context.tones.onBrand : cs.onSurface,
                  w: kMonoHeaviest,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(width: 14),
              // Name + description
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OwnDirectionText(
                      widget.def.name,
                      style: IntesharType.sans(
                        16,
                        color: cs.onSurface,
                        w: FontWeight.w700,
                      ),
                      // The end of a name tells two cards apart; on a phone one line cuts it off.
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (widget.def.description.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        widget.def.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IntesharType.sans(12, color: IntesharColors.lichen),
                      ),
                    ],
                    // PROD-157, PROD-166: a card with limits of its own says so here, like a company on its list.
                    if (_limitsLine(Localizations.localeOf(context).languageCode == 'ar') case final line?) ...[
                      const SizedBox(height: 2),
                      Text(line, style: IntesharType.sans(12, color: cs.onSurfaceVariant, w: FontWeight.w700)),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: IntesharSpacing.md),
              // Price (right-aligned, monospace)
              SizedBox(
                width: 120,
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        l.defsPrice,
                        style: IntesharType.sans(11,
                            color: IntesharColors.lichen, w: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      // PROD-133: HQ prices a supplier card on its own page; the number kept here has no effect.
                      if (widget.def.supplier case final supplier?)
                        Text(
                          Localizations.localeOf(context).languageCode == 'ar'
                              ? 'من صفحة «${NojoomStrings.forLanguage(supplier, ar: true).title}»'
                              : 'Set on «${NojoomStrings.forLanguage(supplier, ar: false).title}»',
                          textAlign: TextAlign.end,
                          style: IntesharType.sans(12, color: cs.onSurfaceVariant),
                        )
                      else
                        monoText(
                          // UX-127: was an off-scale 13; this is the row's figure
                          // and it has a 120px column to itself.
                          Formatters.iqd(widget.def.defaultPrice),
                          size: IntesharScale.bodyLg,
                          color: cs.onSurface,
                          w: IntesharWeight.bold,
                        ),
                    ],
                  ),
                ),
              ),
              // Edit / Delete menu — an explicit delete control so the action is
              // discoverable on web (HQ's main surface), where swipe-to-delete is
              // invisible (B-072). Swipe still works as a shortcut on touch.
              if (widget.onEdit == null && widget.onDelete == null)
                const SizedBox(width: 40)
              else
                PopupMenuButton<String>(
                  enabled: !widget.busy,
                  icon: widget.busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(Icons.more_vert, size: 18, color: cs.onSurfaceVariant),
                  tooltip: l.defsEdit,
                  onSelected: (v) => (v == 'edit' ? widget.onEdit : widget.onDelete)?.call(),
                  itemBuilder: (_) => [
                    if (widget.onEdit != null)
                      PopupMenuItem(
                        value: 'edit',
                        child: ListTile(
                          leading: const Icon(Icons.edit_outlined),
                          title: Text(l.defsEdit),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    if (widget.onDelete != null)
                      PopupMenuItem(
                        value: 'delete',
                        child: ListTile(
                          leading: Icon(Icons.delete_outline, color: cs.error),
                          title: Text(l.defsDelete, style: TextStyle(color: cs.error)),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Definition form sheet ────────────────────────────────────────────────────

class _DefinitionFormSheet extends StatefulWidget {
  final String title;
  final TextEditingController nameCtrl;
  final TextEditingController skuCtrl;
  final TextEditingController priceCtrl;
  final TextEditingController descCtrl;
  final TextEditingController orderCtrl;
  final TextEditingController dayCtrl;
  final TextEditingController saleCtrl;
  final bool isNew;
  final List<Company> companies;
  final String? initialCompanyId;
  final ValueChanged<String?> onCompanyChanged;
  final String initialImageUrl;
  final ValueChanged<String> onImageUrlChanged;
  final bool showLive;
  final bool initialLive;

  /// A top-up or bundle of Asiacell's.
  final bool topUp;
  final ValueChanged<bool> onLiveChanged;
  final CopyAs initialCopyAs;
  final ValueChanged<CopyAs> onCopyAsChanged;
  final Future<void> Function() onSave;

  const _DefinitionFormSheet({
    required this.title,
    required this.nameCtrl,
    required this.skuCtrl,
    required this.priceCtrl,
    required this.descCtrl,
    required this.orderCtrl,
    required this.dayCtrl,
    required this.saleCtrl,
    required this.isNew,
    required this.companies,
    required this.initialCompanyId,
    required this.onCompanyChanged,
    required this.initialImageUrl,
    required this.onImageUrlChanged,
    this.showLive = false,
    this.initialLive = false,
    this.topUp = false,
    required this.onLiveChanged,
    required this.initialCopyAs,
    required this.onCopyAsChanged,
    required this.onSave,
  });

  @override
  State<_DefinitionFormSheet> createState() => _DefinitionFormSheetState();
}

class _DefinitionFormSheetState extends State<_DefinitionFormSheet> {
  bool _saving = false;
  late String? _companyId = widget.initialCompanyId;
  late String _imageUrl = widget.initialImageUrl;
  late bool _live = widget.initialLive;
  late CopyAs _copyAs = widget.initialCopyAs;
  String? _nameError;
  String? _skuError;
  /// True once the operator has typed in the code field themselves — from then
  /// on it stops tracking the name, so a deliberate code is never overwritten.
  bool _skuEdited = false;
  String? _priceError;
  String? _saleError;

  // Validates the category (denomination) form before saving: requires a
  // non-empty name and SKU and a numeric default price > 0, and trims +
  // uppercases the SKU. Returns true when valid; otherwise sets inline error
  // texts and returns false so the save is blocked.
  bool _validate({required bool ar}) {
    final name = widget.nameCtrl.text.trim();
    final sku = widget.skuCtrl.text.trim().toUpperCase();
    if (widget.skuCtrl.text != sku) widget.skuCtrl.text = sku;
    // UX-70: `num.tryParse` rejected `5,000` — the format the app itself types
    // into every other money field, and the format the grid above FORCES — so
    // the error said "Enter a price greater than 0", blaming the value rather
    // than the separators. `parseAmount` is the app's one money reader.
    final price = parseAmount(widget.priceCtrl.text);
    setState(() {
      _nameError =
          name.isEmpty ? (ar ? 'الاسم مطلوب' : 'Name is required') : null;
      _skuError =
          sku.isEmpty ? (ar ? 'رمز المنتج مطلوب' : 'SKU is required') : null;
      _priceError = !_live && (price == null || price <= 0)
          ? (ar ? 'أدخل سعراً أكبر من صفر' : 'Enter a price greater than 0')
          : null;
      _saleError = (int.tryParse(widget.saleCtrl.text.trim()) ?? 0) > kMostPerSale
          ? (ar ? '$kMostPerSale كرت كحد أقصى' : 'At most $kMostPerSale cards')
          : null;
    });
    return _nameError == null && _skuError == null && _priceError == null && _saleError == null;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    // UX-77: this sheet used to re-decide the handle, the keyboard inset, the
    // height cap and the title size for itself, and its action row was the LAST
    // child of the scroll view — so on a 360dp POS with the keyboard up you
    // scrolled past every field to reach Save. `SheetFrame` owns those four
    // decisions and pins the footer above the scroll area.
    return SheetFrame(
      eyebrow: widget.isNew ? l.defsMintLabel : l.defsAmendLabel,
      title: widget.title,
      footer: _actions(l),
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: widget.nameCtrl,
              // Read as it is written, like the name on the shop's tile (PROD-133): «1 Month …», not «Month … 1».
              textDirection: readingDirection(widget.nameCtrl.text),
              textAlign: ar ? TextAlign.right : TextAlign.left,
              decoration: InputDecoration(
                  labelText: l.defsFieldName, errorText: _nameError),
              onChanged: (v) {
                // C-05: "ورمز المادة من نرفعة ياخذ اسم الفئة وليس اني اقوم
                // بكتابتة" — the code follows the category name instead of being
                // typed twice. It stops following the moment someone edits the
                // code deliberately, and never moves on an existing product,
                // where the SKU is the identity that stock and prices hang off.
                if (widget.isNew && !_skuEdited) {
                  widget.skuCtrl.text = skuFromName(v);
                }
                if (_nameError != null || _skuError != null) {
                  setState(() {
                    _nameError = null;
                    _skuError = null;
                  });
                } else {
                  setState(() {}); // reflect the derived code
                }
              },
            ),
            const SizedBox(height: IntesharSpacing.md),
            TextField(
              key: const Key('defs-sku'),
              controller: widget.skuCtrl,
              textCapitalization: TextCapitalization.characters,
              // PROD-056: every card stores this code when it is uploaded, and prices, permissions and reports find
              // the cards by it. Changing it on an existing category cut its cards off («Asiacell 5000» vanished from
              // the shops), so it is fixed once the category exists; the name above stays free to change.
              readOnly: !widget.isNew,
              enabled: widget.isNew,
              decoration: InputDecoration(
                labelText: l.defsFieldSku,
                errorText: _skuError,
                helperMaxLines: 2,
                helperText: !widget.isNew
                    ? (Localizations.localeOf(context).languageCode == 'ar'
                        ? 'رمز المنتج ثابت بعد إنشاء الفئة لأن الكروت والأسعار مربوطة بيه — غيّر الاسم فقط'
                        : 'The code is fixed once the category exists: cards and prices are tied to it. Change the name only')
                    : !_skuEdited
                        ? (Localizations.localeOf(context).languageCode == 'ar'
                            ? 'مشتق من اسم الفئة — يمكنك تعديله'
                            : 'Derived from the category name — you can edit it')
                        : null,
              ),
              onChanged: (_) {
                _skuEdited = true;
                if (_skuError != null) setState(() => _skuError = null);
              },
            ),
            // PROD-133: a supplier card is priced on the «Al-Rabiaa» page (the note under the switch below says so).
            if (!_live) ...[
              const SizedBox(height: IntesharSpacing.md),
              TextField(
                key: const Key('defs-price'),
                controller: widget.priceCtrl,
                keyboardType: TextInputType.number,
                // UX-70: same three pieces as every other money entry in the app
                // — group as you type, name the currency, read back with
                // `parseAmount`. This is the field every unpriced agent inherits,
                // so it was the worst place to keep a second convention.
                inputFormatters: const [ThousandsInputFormatter()],
                decoration: InputDecoration(
                  labelText: l.defsFieldPrice,
                  errorText: _priceError,
                  suffixText: Formatters.currencyUnit(
                      Localizations.localeOf(context).languageCode),
                ),
                onChanged: _priceError == null
                    ? null
                    : (_) => setState(() => _priceError = null),
              ),
            ],
            const SizedBox(height: IntesharSpacing.md),
            TextField(
              controller: widget.descCtrl,
              maxLines: 2,
              decoration: InputDecoration(labelText: l.defsFieldDescription),
            ),
            const SizedBox(height: IntesharSpacing.md),
            // PROD-084: the order this category shows in on the POS (like «الترتيب» on the companies).
            TextField(
              controller: widget.orderCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: ar ? 'الترتيب' : 'Display order',
                helperText: ar
                    ? 'الأقل يظهر أولاً في نقطة البيع. فارغ = بعد المرتّبة'
                    : 'Lower shows first on the POS. Empty = after the ordered ones',
              ),
            ),
            const SizedBox(height: IntesharSpacing.md),
            ..._limits(ar),
            const SizedBox(height: IntesharSpacing.md),
            ImageUploadField(
              value: _imageUrl.isEmpty ? null : _imageUrl,
              kind: 'product-image',
              label: ar ? 'صورة المنتج' : 'Product Image',
              onChanged: (v) {
                setState(() => _imageUrl = v);
                widget.onImageUrlChanged(v);
              },
            ),
            if (widget.companies.isNotEmpty) ...[
              const SizedBox(height: IntesharSpacing.md),
              Builder(builder: (context) {
                final ar = Localizations.localeOf(context).languageCode == 'ar';
                return DropdownButtonFormField<String?>(
                  initialValue: _companyId,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: ar ? 'الشركة' : 'Company'),
                  items: [
                    DropdownMenuItem<String?>(value: null, child: Text(ar ? 'بدون شركة' : 'No company')),
                    ...widget.companies.map(
                      (c) => DropdownMenuItem<String?>(value: c.id, child: Text(c.name)),
                    ),
                  ],
                  onChanged: (v) {
                    setState(() => _companyId = v);
                    widget.onCompanyChanged(v);
                  },
                );
              }),
            ],
            if (widget.topUp) ...[
              const SizedBox(height: IntesharSpacing.md),
              Text(
                ar
                    ? 'تُرسل إلى رقم الزبون عبر ماسال، بلا بطاقة. تُعرض وتُسعَّر من صفحة «تعبئة آسياسيل».'
                    : 'Sent to the customer\'s number through Masal, with no card. Put it on sale and price it on the «Asiacell top-up» page.',
                style: IntesharType.sans(13, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ] else ...[
              const SizedBox(height: IntesharSpacing.md),
              _copyField(ar),
            ],
            if (widget.showLive) ...[
              const SizedBox(height: IntesharSpacing.sm),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _live,
                title: Text(ar ? 'تُشترى من الرابعة عند البيع' : 'Bought from Al-Rabiaa when sold'),
                subtitle: Text(ar
                    ? 'لا تُرفع لها كروت: يُشترى كارت من الرابعة لحظة البيع، ويدفع المتجر من رصيده العادي. تُفتح وتُسعَّر من صفحة «الرابعة».'
                    : 'No cards are uploaded: one is bought from Al-Rabiaa at the moment of sale, and the shop pays from its normal balance. Open and price it on the «Al-Rabiaa» page.',
                    style: const TextStyle(height: 1.4)),
                onChanged: (v) {
                  setState(() => _live = v);
                  widget.onLiveChanged(v);
                },
              ),
            ],
          ],
        ),
    );
  }

  /// PROD-157, PROD-166: what one shop may sell of this card, a day and in one sale. Each says what an empty field means,
  /// and that its company's limit of the day stays, so HQ needn't open the company to know.
  List<Widget> _limits(bool ar) {
    final company = widget.companies.where((c) => c.id == _companyId).firstOrNull;
    final hours = (company?.withdrawalWindowHours ?? 0) > 0 ? company!.withdrawalWindowHours : 24;
    final ofCompany = company?.withdrawalCap ?? 0;
    final perSale = company?.maxPerSale ?? 0;
    final day = [
      ar ? 'فارغ = بلا حد خاص بها. يُحسب لهذه الفئة وحدها.' : 'Empty = no limit of its own. Counted for this card alone.',
      if (ofCompany > 0)
        ar
            ? 'ويبقى حد الشركة: $ofCompany كرت كل $hours ساعة لكل فئاتها.'
            : 'The company\'s limit stays: $ofCompany cards every $hours hours for all its cards.'
      else if (hours != 24)
        ar ? 'المدة $hours ساعة كما في الشركة.' : 'The day is $hours hours, as its company.',
    ].join(' ');
    return [
      TextField(
        key: const Key('defs-day-limit'),
        controller: widget.dayCtrl,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          labelText: ar ? 'الحد اليومي لكل نقطة' : 'Daily limit per shop',
          helperText: day,
          helperMaxLines: 4,
        ),
      ),
      // A supplier's card is sold one at a time.
      if (!_live && !widget.topUp) ...[
        const SizedBox(height: IntesharSpacing.md),
        TextField(
          key: const Key('defs-sale-limit'),
          controller: widget.saleCtrl,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            labelText: ar ? 'الحد الأقصى بالعملية الواحدة' : 'Most in one sale',
            errorText: _saleError,
            helperText: perSale > 0
                ? (ar ? 'فارغ = مثل شركتها: $perSale كرت' : 'Empty = as its company: $perSale cards')
                : (ar ? 'فارغ = بلا حد (حتى $kMostPerSale كرت)' : 'Empty = no limit (up to $kMostPerSale cards)'),
            helperMaxLines: 2,
          ),
          onChanged: _saleError == null ? null : (_) => setState(() => _saleError = null),
        ),
      ],
    ];
  }

  /// PROD-177: what a shop's «بيع ونسخ» copies of this card: as its company (named, so HQ needn't open the company to
  /// know), or the card's own choice.
  Widget _copyField(bool ar) {
    String name(CopyAs c) => c == CopyAs.code
        ? (ar ? 'الكود فقط' : 'The code only')
        : (ar ? 'اسم البطاقة والكود' : 'The card\'s name and the code');
    final company = widget.companies.where((c) => c.id == _companyId).firstOrNull;
    final companys = name((company?.copyCodeOnly ?? false) ? CopyAs.code : CopyAs.nameAndCode);
    return DropdownButtonFormField<CopyAs>(
      key: const Key('defs-copy-as'),
      initialValue: _copyAs,
      isExpanded: true,
      decoration: InputDecoration(labelText: ar ? '«بيع ونسخ» ينسخ' : '“Sell & copy” copies'),
      items: [
        for (final c in CopyAs.values)
          DropdownMenuItem(
            value: c,
            child: Text(c == CopyAs.company ? (ar ? 'مثل شركتها: $companys' : 'As its company: $companys') : name(c),
                overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) {
        if (v == null) return;
        setState(() => _copyAs = v);
        widget.onCopyAsChanged(v);
      },
    );
  }

  /// UX-77: the action row, pinned by [SheetFrame.footer] instead of trailing
  /// the fields. Validation still runs against the whole form, so an error on a
  /// field that has scrolled out of view is still what blocks the save.
  Widget _actions(AppLocalizations l) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: Text(l.defsCancel),
          ),
        ),
        const SizedBox(width: IntesharSpacing.md),
        Expanded(
          child: FilledButton(
            onPressed: _saving
                ? null
                : () async {
                    if (!_validate(ar: ar)) return;
                    setState(() => _saving = true);
                    try {
                      await widget.onSave();
                    } catch (e) {
                      if (mounted) {
                        // ignore: use_build_context_synchronously
                        showError(context, e);
                      }
                    } finally {
                      if (mounted) setState(() => _saving = false);
                    }
                  },
            child: _saving
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : Text(l.defsSave),
          ),
        ),
      ],
    );
  }
}
