import 'dart:async';

import 'package:inteshar/features/pos/presentation/not_printed_action.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/app/theme_provider.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/error_mapper.dart';
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:inteshar/core/printing/print_queue.dart';
import 'package:inteshar/core/printing/printer_errors.dart';
import 'package:inteshar/core/printing/escpos_builder.dart';
import 'package:inteshar/core/printing/logo_loader.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/core/utils/share_text.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/core/printing/report_receipt.dart';
import 'package:inteshar/features/entities/data/entity_repository.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart';
import 'package:inteshar/features/inventory/domain/print_operation.dart';
import 'package:inteshar/features/pos/domain/pos_report_summary.dart';
import 'package:inteshar/features/pos/domain/sale_error.dart';
import 'package:inteshar/features/pos/presentation/card_picture.dart';
import 'package:inteshar/features/pos/presentation/pos_note.dart';
import 'package:inteshar/features/pos/presentation/print_queue_indicator.dart';
import 'package:inteshar/features/pos/presentation/top_up_receipt_view.dart';
import 'package:inteshar/shared/widgets/brand_cta.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';
import 'package:inteshar/shared/widgets/sheet_frame.dart';

/// التقارير (سستم A95): the shop's purchased cards over a date window, with
/// re-print / copy / share for any card and a clear badge on sales whose
/// physical print was never confirmed.
class PosSalesPanel extends ConsumerStatefulWidget {
  const PosSalesPanel({super.key});

  @override
  ConsumerState<PosSalesPanel> createState() => _PosSalesPanelState();
}

/// UX-50: the one-tap windows an operator actually asks for. "This month" is
/// kept as the old 30-day default, but it is no longer where the screen starts —
/// a total that silently describes a month reads as today's takings.
enum _RangePreset { today, yesterday, week, month, custom }

class _PosSalesPanelState extends ConsumerState<PosSalesPanel> {
  List<PrintOperation> _ops = const [];
  bool _loading = true;
  bool _reloading = false; // a re-query with rows already on screen
  /// UX-83: the id of the ONE sale being recovered, not a page-wide flag.
  ///
  /// A single `_busy` greyed every row on the report while the row that was
  /// actually tapped showed nothing at all, so the only feedback for "reprint
  /// this sale" was the whole list going dim — indistinguishable from a freeze,
  /// on the screen an operator opens when a customer is disputing a card.
  /// `printer_picker_page` (`_busyId`) and `delete_agent_sheet` already scope
  /// theirs; this follows them.
  String? _busyOpId;
  /// The window report's own print, which really is a page-level action.
  bool _printingReport = false;
  Object? _error;
  late DateTimeRange _range;
  _RangePreset _preset = _RangePreset.today;

  // UX-56: find ONE sale. The feed already matched a serial substring or an exact
  // receipt number on `q`; the panel simply never sent it, so "receipt #412 didn't
  // work" was answered by paging 50 rows at a time with a queue forming.
  //
  // A search deliberately IGNORES the date window: a customer comes back with a
  // card days later, and a search that silently only looked at today would report
  // a real sale as missing.
  final TextEditingController _searchCtrl = TextEditingController();
  String _q = '';
  Timer? _debounce;

  bool get _searching => _q.isNotEmpty;
  // B-066: page through the window instead of a silent 100-row cap.
  static const int _size = 50;
  int _page = 0;
  bool _hasMore = false;
  bool _loadingMore = false;
  bool _notPrintedOnly = false; // end-of-day recovery filter

  // سستم A95/التقارير!A1: the window's own figures, and who the report belongs
  // to.
  //
  // UX-50: the totals are ASKED FOR, not walked. This used to fetch up to 40
  // sequential pages of the feed and add them up on the handheld, then label the
  // figure "partial" when it ran out of pages; the server now answers the same
  // question once, over the same filters as the list below it.
  PosReportSummary _summary = PosReportSummary.empty;
  PosReportIdentity _identity = const PosReportIdentity();
  bool _summaryLoading = false;
  /// A summary that FAILED is not a summary of zero. An operator reads "0
  /// cards · 0 د.ع" as "I sold nothing today", so a failed total says so
  /// instead of quietly printing a lie.
  Object? _summaryError;
  // UX-58: the per-category breakdown, collapsed to the busiest few by default.
  static const int _categoryPreview = 4;
  bool _categoriesExpanded = false;

  @override
  void initState() {
    super.initState();
    // UX-50: TODAY, not the last 30 days. The only total on this screen is read
    // as "what this shop took", and starting on a month-wide window made that
    // sentence false by default — while getting today cost a four-step picker.
    _range = _rangeFor(_RangePreset.today);
    _load();
    _resolveIdentity();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  static DateTimeRange _rangeFor(_RangePreset p) {
    // PROD-069: "today" is Baghdad's day — the server's day windows are Baghdad days. A phone left on another
    // zone (or UTC) asked for the wrong day: the shop's transfer and sale after midnight vanished from «اليوم».
    final now = Formatters.baghdad(DateTime.now());
    final today = DateTime(now.year, now.month, now.day);
    return switch (p) {
      _RangePreset.today => DateTimeRange(start: today, end: today),
      _RangePreset.yesterday => DateTimeRange(
          start: today.subtract(const Duration(days: 1)),
          end: today.subtract(const Duration(days: 1))),
      _RangePreset.week =>
        DateTimeRange(start: today.subtract(const Duration(days: 6)), end: today),
      // Kept as the previous default window so the old numbers are still one tap away.
      _RangePreset.month =>
        DateTimeRange(start: today.subtract(const Duration(days: 29)), end: today),
      _RangePreset.custom => DateTimeRange(start: today, end: today),
    };
  }

  Future<void> _applyPreset(_RangePreset p) async {
    setState(() {
      _preset = p;
      _range = _rangeFor(p);
    });
    await _load();
  }

  /// The report header the spec mandates. The shop knows itself from the
  /// session; the agent names come from `/entity/chain`, which returns display
  /// rows only.
  ///
  /// This used to call `/entity/read` on the parent and then the grandparent —
  /// pulling two whole entity documents (users, phones, KYC) to print two names.
  /// That route is scoped to self-or-descendant now, so an upward read is
  /// correctly refused; the chain endpoint answers the question that was
  /// actually being asked.
  Future<void> _resolveIdentity() async {
    final auth = ref.read(authStateProvider).valueOrNull;
    if (auth is! AuthAuthenticated) return;
    var identity = PosReportIdentity(
      shopName: auth.entity.meta.name,
      ownerName: auth.entity.profile?.ownerName ?? '',
    );
    if (mounted) setState(() => _identity = identity);

    try {
      final chain = await EntityRepository(ref.read(apiClientProvider)).chain();
      // Match BY TYPE, not by position: a shop usually hangs off a sub-agent,
      // but a flatter tree can put it straight under the main agent, and taking
      // "the first ancestor" would then label a main agent as the sub-agent.
      String nameOf(EntityType t) {
        for (final row in chain) {
          if (row.type == t) return row.name;
        }
        return '';
      }

      identity = PosReportIdentity(
        shopName: identity.shopName,
        ownerName: identity.ownerName,
        subAgentName: nameOf(EntityType.AGENT2),
        mainAgentName: nameOf(EntityType.AGENT1),
      );
      if (mounted) setState(() => _identity = identity);
    } catch (_) {
      // Keep the shop's own lines — a partial header beats no report.
    }
  }

  /// The window's totals, in ONE request, over exactly the criteria the list
  /// below is showing (`/print-operations/summary`).
  ///
  /// No `storeId` is sent: HQ may target a store with it, but a POS session is
  /// pinned to its own shop server-side, and passing an id from here could only
  /// ever narrow it wrongly.
  Future<void> _loadSummary() async {
    setState(() {
      _summaryLoading = true;
      _summaryError = null;
    });
    try {
      final s = await ProductRepository(ref.read(apiClientProvider))
          .printOperationsSummary(
        from: _day(_range.start),
        to: _day(_range.end),
      );
      if (!mounted) return;
      setState(() {
        _summary = s;
        _summaryLoading = false;
      });
    } catch (e) {
      // The list itself already surfaces its own load errors; a failed summary
      // must not replace a usable report with an error screen — but it must not
      // show zeros either, so the card says the totals are unavailable and
      // offers a retry.
      if (!mounted) return;
      setState(() {
        _summary = PosReportSummary.empty;
        _summaryError = e;
        _summaryLoading = false;
      });
    }
  }

  String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// One page of the feed. A SEARCH drops the date window entirely (the whole
  /// point is finding a sale whose date the operator does not know); a browse
  /// keeps it.
  Future<List<PrintOperation>> _fetch(int page) {
    final repo = ProductRepository(ref.read(apiClientProvider));
    return repo.printOperations(
      q: _searching ? _q : null,
      from: _searching ? null : _day(_range.start),
      to: _searching ? null : _day(_range.end),
      page: page,
      size: _size,
    );
  }

  /// [jumpToReceipt] is set only by an explicit search submit: when the operator
  /// typed a receipt number and it resolves to exactly one sale, open its reprint
  /// sheet straight away instead of making them find and tap the single row.
  /// Never triggered by a rebuild or by typing.
  Future<void> _load({bool jumpToReceipt = false}) async {
    if (!mounted) return; // PROD-183: a reprint ended after the page was left
    // A re-query with rows already on screen (a search keystroke, a preset tap)
    // keeps them and shows a thin progress line — blanking the report to a
    // full-screen spinner on every keystroke would be worse than the paging it
    // replaces.
    // `_searchCtrl.text` matters even with no rows: a search that found nothing
    // must not take the screen away and with it the field being typed into.
    final inPlace = _ops.isNotEmpty || _searchCtrl.text.isNotEmpty;
    setState(() {
      if (inPlace) {
        _reloading = true;
      } else {
        _loading = true;
      }
      _error = null;
      _page = 0;
    });
    try {
      final ops = await _fetch(0);
      if (!mounted) return;
      setState(() {
        _ops = ops;
        _hasMore = ops.length == _size; // a full page suggests there may be more
        _loading = false;
        _reloading = false;
      });
      // The window's totals — one request, whatever the window holds. A SEARCH
      // skips it: a result set spanning all dates is not a report of a window,
      // so its summary is hidden anyway.
      if (!_searching) {
        unawaited(_loadSummary());
      } else {
        setState(() {
          _summary = PosReportSummary.empty;
          _summaryError = null;
        });
      }
      if (jumpToReceipt) {
        final receiptNo = int.tryParse(_q);
        if (receiptNo != null) {
          final exact = ops.where((o) => o.receiptNo == receiptNo).toList();
          if (exact.length == 1) await _reprint(exact.first);
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _reloading = false;
        // With rows already on screen, a failed re-query must not throw the
        // operator onto an error page — the rows they were reading are still
        // valid. Say what failed instead.
        if (!inPlace) _error = e;
      });
      if (inPlace) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(e, context))));
      }
    }
  }

  /// Appends the next page (the API returns a plain list, so a full page ⇒ maybe more).
  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final next = _page + 1;
      final more = await _fetch(next);
      if (!mounted) return;
      setState(() {
        _ops = [..._ops, ...more];
        _page = next;
        _hasMore = more.length == _size;
        _loadingMore = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loadingMore = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e, context))));
      }
    }
  }

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      initialDateRange: _range,
    );
    if (picked == null) return;
    setState(() {
      _range = picked;
      _preset = _RangePreset.custom;
    });
    await _load();
  }

  /// Typing searches after a short pause (the feed is read-only, so this is a
  /// plain query — nothing here touches a sale). Submitting also offers the
  /// direct jump to a receipt number.
  void _onSearchChanged(String v) {
    _debounce?.cancel();
    setState(() {}); // keeps the clear button in step with the text
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      final q = v.trim();
      if (q == _q) return;
      setState(() => _q = q);
      _load();
    });
  }

  void _submitSearch() {
    _debounce?.cancel();
    final q = _searchCtrl.text.trim();
    setState(() => _q = q);
    _load(jumpToReceipt: q.isNotEmpty);
  }

  void _clearSearch() {
    _debounce?.cancel();
    _searchCtrl.clear();
    if (_q.isEmpty) return;
    setState(() => _q = '');
    _load();
  }

  /// PROD-133: asks what became of a sale the supplier had not answered for. It has no card yet, so it is found by its own
  /// key; it is never sold again. Once it went through, its card or receipt opens like any other.
  Future<void> _lookUp(PrintOperation op) async {
    if (_busyOpId == op.id) return;
    setState(() => _busyOpId = op.id);
    final messenger = ScaffoldMessenger.of(context);
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    void say(String text) => messenger.showSnackBar(SnackBar(content: Text(text)));
    try {
      final sold = await ProductRepository(ref.read(apiClientProvider)).drawRecover(clientRef: op.clientRef);
      if (!mounted) return;
      await _openSold(op, sold);
      if (mounted) await _load();
    } catch (e) {
      if (!mounted) return;
      final status = ApiException.from(e)?.statusCode;
      if (saleGivenBack(e) || status == 404) {
        say(ar ? 'لم تتم هذه العملية، ولم يُخصم أي مبلغ من رصيدك.' : 'This sale did not go through; nothing was taken from your balance.');
        await _load();
      } else if (status == 202) {
        say(ar ? 'لم يصل الجواب بعد. لا تبعها مرة ثانية، وتحقق منها بعد قليل.' : 'No answer yet. Do not sell it again; check it in a while.');
      } else {
        say(friendlyError(e, context));
      }
    } finally {
      if (mounted) setState(() => _busyOpId = null);
    }
  }

  /// A sale read again: a card with its code, or (PROD-057) what went to a customer's number, which has none.
  Future<void> _openSold(PrintOperation op, RevealResult sold) {
    setState(() => _busyOpId = null); // it is here: nothing spins behind the sheet
    if (!op.byNumber) return showSoldCard(context, sold, saleId: op.id, onPrinted: _load);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _TopUpSheet(sale: sold, op: op, onPrinted: _load),
    );
  }

  /// Re-serves the SAME sale (recover — no new card, no new debit) and offers
  /// print / copy / share on the recovered code.
  Future<void> _reprint(PrintOperation op) async {
    // Already recovering this sale — a second tap must not fire a second
    // /draw/recover for the same row.
    if (_busyOpId == op.id) return;
    setState(() => _busyOpId = op.id);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final repo = ProductRepository(ref.read(apiClientProvider));
      final recovered = await repo.drawRecover(productId: op.productId);
      if (!mounted) return;
      await _openSold(op, recovered);
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text(friendlyError(e, context))));
      }
    } finally {
      if (mounted) setState(() => _busyOpId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final cs = Theme.of(context).colorScheme;
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorState(error: _error!, onRetry: _load);
    // The "not printed" filter belongs to the window view; a search must return
    // what it found, not a silently narrowed subset of it.
    final shown =
        (_notPrintedOnly && !_searching) ? _ops.where((o) => !o.printed && !o.waiting).toList() : _ops;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 28),
        children: [
          // UX-56: find one sale by serial or receipt number, across all dates.
          _searchField(ar, cs),
          const SizedBox(height: 10),
          if (_searching)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                ar
                    ? 'نتائج البحث في كل الفترات — ${_ops.length} عملية'
                    : 'Search results across all dates — ${_ops.length} sale(s)',
                style: IntesharType.sans(12, color: cs.onSurfaceVariant),
              ),
            )
          else ...[
            // UX-50: one tap for the windows that are actually asked for.
            _presetRow(ar, cs),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pickRange,
                  icon: const Icon(Icons.date_range, size: 18),
                  label: Text('${_day(_range.start)} → ${_day(_range.end)}',
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
              const SizedBox(width: 8),
              // End-of-day recovery: show only the cards whose print was never confirmed.
              FilterChip(
                selected: _notPrintedOnly,
                onSelected: (v) => setState(() => _notPrintedOnly = v),
                avatar: Icon(Icons.print_disabled_outlined, size: 16,
                    color: _notPrintedOnly ? cs.onSecondaryContainer : cs.onSurfaceVariant),
                label: Text(ar ? 'غير المطبوعة' : 'Not printed'),
              ),
            ]),
          ],
          if (_reloading)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          const SizedBox(height: 12),
          // A search result set is not a report of a window, so the window's
          // summary (and its Print/Share) would describe the wrong thing.
          if (!_searching) ...[
            _summaryCard(ar, cs),
            const SizedBox(height: 12),
          ],
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Text(
                  _searching
                      ? (ar
                          ? 'لا توجد عملية مطابقة لـ "$_q".'
                          : 'No sale matches "$_q".')
                      : _notPrintedOnly
                          ? (ar ? 'لا توجد بطاقات غير مطبوعة.' : 'No unprinted cards.')
                          : (ar ? 'لا توجد بطاقات في هذه الفترة.' : 'No cards in this window.'),
                  textAlign: TextAlign.center,
                  style: IntesharType.sans(14, color: cs.onSurfaceVariant),
                ),
              ),
            )
          else
            for (final op in shown) _opCard(op, ar, cs),
          // Load the next page. When filtering, the hint reminds the operator that
          // more unprinted cards may still be further back in the window.
          if (_hasMore) ...[
            const SizedBox(height: 4),
            Center(
              child: _loadingMore
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))
                  : TextButton.icon(
                      onPressed: _loadMore,
                      icon: const Icon(Icons.expand_more, size: 18),
                      label: Text(ar ? 'تحميل المزيد' : 'Load more'),
                    ),
            ),
          ],
        ],
      ),
    );
  }

  /// UX-56: the search box. Matches a voucher serial (any part of it) or an
  /// exact receipt number, server-side, over the shop's whole history.
  Widget _searchField(bool ar, ColorScheme cs) => TextField(
        controller: _searchCtrl,
        textInputAction: TextInputAction.search,
        onChanged: _onSearchChanged,
        onSubmitted: (_) => _submitSearch(),
        style: IntesharType.sans(14, color: cs.onSurface),
        decoration: InputDecoration(
          isDense: true,
          hintText: ar
              ? 'ابحث برقم العملية أو رقم البطاقة'
              : 'Search by receipt # or serial',
          prefixIcon: const Icon(Icons.search, size: 20),
          suffixIcon: _searchCtrl.text.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  tooltip: ar ? 'مسح' : 'Clear',
                  onPressed: _clearSearch,
                ),
        ),
      );

  /// UX-50: اليوم / أمس / ٧ أيام / الشهر, one tap each.
  Widget _presetRow(bool ar, ColorScheme cs) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final (p, label) in [
            (_RangePreset.today, ar ? 'اليوم' : 'Today'),
            (_RangePreset.yesterday, ar ? 'أمس' : 'Yesterday'),
            (_RangePreset.week, ar ? '٧ أيام' : '7 days'),
            (_RangePreset.month, ar ? 'الشهر' : 'Month'),
          ])
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: ChoiceChip(
                selected: _preset == p,
                onSelected: (_) => _applyPreset(p),
                label: Text(label),
                labelStyle: IntesharType.sans(12,
                    color: _preset == p ? cs.onSecondaryContainer : cs.onSurfaceVariant,
                    w: FontWeight.w700),
              ),
            ),
        ]),
      );

  /// سستم التقارير!A1 + A4: who the report belongs to, what the window totals,
  /// and the ability to put it on paper / share it — none of which the panel had.
  Widget _summaryCard(bool ar, ColorScheme cs) {
    final s = _summary;
    return InkCard(
      // UX-135: `all(14)` is on no scale; `CardDensity.normal` (16) is what a
      // summary card asks for.
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (!_identity.isEmpty) ...[
          if (_identity.shopName.trim().isNotEmpty)
            Text(_identity.shopName.trim(),
                style: IntesharType.sans(16, color: cs.onSurface, w: FontWeight.w800)),
          for (final line in [
            if (_identity.ownerName.trim().isNotEmpty)
              '${ar ? 'صاحب النقطة' : 'Owner'}: ${_identity.ownerName.trim()}',
            if (_identity.subAgentName.trim().isNotEmpty)
              '${ar ? 'الوكيل الفرعي' : 'Sub agent'}: ${_identity.subAgentName.trim()}',
            if (_identity.mainAgentName.trim().isNotEmpty)
              '${ar ? 'الوكيل الرئيسي' : 'Main agent'}: ${_identity.mainAgentName.trim()}',
          ])
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(line,
                  style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
            ),
          const SizedBox(height: 10),
        ],
        if (_summaryError != null)
          // Not "0 cards". A total the server never sent is unknown, and on the
          // screen a shop reconciles its till against, unknown must not look
          // like nothing sold.
          Row(children: [
            Expanded(
              child: Text(
                ar
                    ? 'تعذّر حساب مجموع الفترة — ${friendlyError(_summaryError!, context)}'
                    : 'The window total could not be loaded — ${friendlyError(_summaryError!, context)}',
                style: IntesharType.sans(12,
                    color: context.status.danger, w: IntesharWeight.semibold),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: _summaryLoading ? null : _loadSummary,
              child: Text(ar ? 'إعادة المحاولة' : 'Retry',
                  style: IntesharType.sans(12, color: cs.primary, w: FontWeight.w700)),
            ),
          ])
        else
          Row(children: [
            // While the totals are in flight they are shown as unknown, NOT as
            // the previous window's figures: switching from الشهر to اليوم would
            // otherwise display a month's takings under today's dates for as
            // long as the request takes.
            _stat(ar ? 'عدد الكروت' : 'Cards',
                _summaryLoading ? '—' : '${s.cards}', cs),
            _stat(ar ? 'المجموع' : 'Total',
                _summaryLoading ? '—' : Formatters.iqd(s.total.round()), cs),
            if (!_summaryLoading && s.notPrinted > 0)
              _stat(ar ? 'لم تُطبع' : 'Not printed', '${s.notPrinted}', cs,
                  tint: context.status.danger),
          ]),
        if (!_summaryLoading && s.unpriced > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              ar
                  ? '${s.unpriced} بطاقة بدون سعر مسجل — غير محتسبة في المجموع'
                  : '${s.unpriced} card(s) have no recorded price — not counted in the total',
              style: IntesharType.sans(11, color: cs.onSurfaceVariant),
            ),
          ),
        // UX-58: "how many Asiacell 5,000 did I sell?" — the breakdown was already
        // computed here and already printed on the paper report, and was the one
        // thing the screen didn't show. It costs no extra request.
        if (!_summaryLoading && s.byCategory.isNotEmpty) ...[
          const SizedBox(height: 12),
          Divider(height: 1, color: cs.outlineVariant),
          const SizedBox(height: 8),
          Text(ar ? 'حسب الفئة' : 'By category',
              style: IntesharType.sans(11, color: cs.onSurfaceVariant, w: FontWeight.w700)),
          const SizedBox(height: 4),
          for (final line in (_categoriesExpanded
              ? s.byCategory
              : s.byCategory.take(_categoryPreview)))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Expanded(
                  child: Text(line.category,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IntesharType.sans(12, color: cs.onSurface, w: IntesharWeight.semibold)),
                ),
                const SizedBox(width: 8),
                Text('×${line.cards}',
                    style: IntesharType.mono(12, color: cs.onSurfaceVariant, w: FontWeight.w700)),
                const SizedBox(width: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 120),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(Formatters.iqd(line.total.round()),
                        maxLines: 1,
                        style: IntesharType.mono(12, color: cs.onSurface)),
                  ),
                ),
              ]),
            ),
          if (s.byCategory.length > _categoryPreview)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => setState(() => _categoriesExpanded = !_categoriesExpanded),
                // UX-119: compact density shrinks the padded tap target to
                // 40dp; the tight padding alone gives the same look at 48.
                style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8)),
                child: Text(
                  _categoriesExpanded
                      ? (ar ? 'عرض أقل' : 'Show less')
                      : (ar
                          ? 'عرض الكل (${s.byCategory.length})'
                          : 'Show all (${s.byCategory.length})'),
                  style: IntesharType.sans(12, color: cs.primary, w: FontWeight.w700),
                ),
              ),
            ),
        ],
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: (_printingReport || _summaryLoading || s.cards == 0)
                  ? null
                  : _printReport,
              // The spinner now also covers the print itself, not just the
              // summary walk — the control that was tapped is the one that
              // reports back.
              icon: (_summaryLoading || _printingReport)
                  ? const SizedBox(
                      width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.print_outlined, size: 16),
              label: Text(ar ? 'طباعة التقرير' : 'Print report'),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: (_summaryLoading || s.cards == 0) ? null : _shareReport,
            icon: const Icon(Icons.share_outlined, size: 16),
            label: Text(ar ? 'مشاركة' : 'Share'),
          ),
        ]),
      ]),
    );
  }

  /// UX-130: was a hand-rolled label+figure column. `FigureBlock` renders the
  /// same thing — including the scale-down that keeps a 25,876,000 IQD total a
  /// NUMBER rather than "25,876…" — so this is now a thin adapter that supplies
  /// the Expanded these sit in.
  Widget _stat(String label, String value, ColorScheme cs, {Color? tint}) =>
      Expanded(
        child: FigureBlock(
          label: label,
          value: value,
          size: FigureSize.small,
          monoValue: true,
          showDot: false,
          valueColor: tint,
        ),
      );

  Future<void> _printReport() async {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    setState(() => _printingReport = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final job = await buildSalesReportPrintJob(
        identity: _identity,
        summary: _summary,
        fromDay: _day(_range.start),
        toDay: _day(_range.end),
        printedAt: DateTime.now(),
        ar: ar,
      );
      await ref.read(printQueueProvider).enqueue(job);
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text(ar ? 'تمت الطباعة' : 'Printed')));
      }
    } catch (e) {
      // PROD-079: a printer failure, not a network one (UX-49).
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(printerErrorMessage(e, ar: ar))));
    } finally {
      if (mounted) setState(() => _printingReport = false);
    }
  }

  Future<void> _shareReport() async {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final text = buildSalesReportText(
      identity: _identity,
      summary: _summary,
      fromDay: _day(_range.start),
      toDay: _day(_range.end),
      printedAt: DateTime.now(),
      ar: ar,
    );
    try {
      await shareText(text);
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(ar ? 'نُسخ التقرير' : 'Report copied')));
      }
    }
  }

  Widget _opCard(PrintOperation op, bool ar, ColorScheme cs) {
    // UX-83: the spinner belongs to the row that was tapped, and only that row
    // is disabled — the rest of the report stays usable.
    final busy = _busyOpId == op.id;
    final when = op.createdAt.length >= 16
        ? Formatters.baghdadIso(op.createdAt) // PROD-069: Baghdad time, not the server's UTC
        : op.createdAt;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkCard(
        // UX-135: 12 named, not spelled — this is a repeated report row.
        density: CardDensity.dense,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: OwnDirectionText('${op.productName.isNotEmpty ? op.productName : op.sku}  ·  #${op.receiptNo}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
            ),
            if (op.waiting)
              // PROD-133: the supplier has not answered: there is nothing to print yet, and it may still not go through.
              StampPill(label: ar ? 'بانتظار التأكيد' : 'Waiting for confirmation', color: context.status.warn)
            else if (!op.printed)
              StampPill(
                  label: ar ? 'لم تتم الطباعة' : 'Not printed',
                  color: context.status.danger)
            else if (op.copied)
              // PROD-074: sold by «بيع ونسخ» — the PIN left as text, not on paper.
              StampPill(label: ar ? 'نُسخ' : 'Copied', color: context.tones.brandInk),
          ]),
          const SizedBox(height: 3),
          // UX-147: the serial is the string an operator reads ALOUD to their
          // agent to trace a card — 11.5px was the smallest type in this panel
          // and it carried the one value that has to be transcribed exactly.
          if (op.byNumber)
            // PROD-057: no card. The number is masked in the list; the sale's own sheet shows it whole.
            Text(op.sentTo ?? '',
                textDirection: TextDirection.ltr,
                style: IntesharType.mono(14, color: cs.onSurface, w: FontWeight.w600))
          else if (op.serialNumber.isNotEmpty)
            Text('SN ${op.serialNumber}',
                style: IntesharType.mono(14, color: cs.onSurface, w: FontWeight.w600)),
          Row(children: [
            Expanded(
                child: Text(when,
                    style: IntesharType.mono(12, color: cs.onSurfaceVariant))),
            if (op.soldPrice != null)
              Text(Formatters.iqd(op.soldPrice!.round()),
                  style: IntesharType.mono(12, color: cs.onSurface)),
          ]),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: OutlinedButton.icon(
              onPressed: busy ? null : () => op.waiting ? _lookUp(op) : _reprint(op),
              icon: busy
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(op.waiting ? Icons.refresh : Icons.print_outlined, size: 16),
              label: Text(op.waiting
                  ? (busy ? (ar ? 'جارٍ التحقق…' : 'Checking…') : (ar ? 'تحقق الآن' : 'Check now'))
                  : busy
                      ? (ar ? 'جارٍ التحضير…' : 'Preparing…')
                      : (ar ? 'إعادة طباعة / مشاركة' : 'Reprint / share')),
            ),
          ),
        ]),
      ),
    );
  }
}

/// PROD-057: a top-up or bundle read again — its receipt, to print or to share.
class _TopUpSheet extends ConsumerWidget {
  const _TopUpSheet({required this.sale, required this.op, required this.onPrinted});
  final RevealResult sale;
  final PrintOperation op;
  final VoidCallback onPrinted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final soldAt = Formatters.baghdadIso(op.createdAt);
    return SheetFrame(
      eyebrow: ar ? 'الوصل' : 'Receipt',
      title: topUpName(sale),
      child: TopUpReceiptView(
        sale: sale,
        soldAt: soldAt,
        onPrinted: () {
          onPrinted();
          if (!context.mounted) return;
          showPrintedSnack(ScaffoldMessenger.of(context), ar ? 'تمت الطباعة' : 'Printed');
          Navigator.pop(context);
        },
        second: BrandCTAButton(
          label: ar ? 'مشاركة' : 'Share',
          leading: Icons.share_outlined,
          variant: BrandCTAVariant.outline,
          onPressed: () async {
            final text = topUpShareText(sale,
                soldAt: soldAt, shop: ref.read(authStateProvider).signedIn?.entity.meta.name ?? '', ar: ar);
            try {
              await shareText(text);
            } catch (_) {
              await Clipboard.setData(ClipboardData(text: text));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(ar ? 'نُسخ الوصل: الصقه في أي تطبيق' : 'Receipt copied: paste it anywhere')));
              }
            }
          },
        ),
      ),
    );
  }
}

/// A card this shop has sold, to print, copy or share.
Future<void> showSoldCard(BuildContext context, RevealResult sold, {String? saleId, required VoidCallback onPrinted}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ReprintSheet(recovered: sold, saleId: sold.operationId ?? saleId ?? '', onPrinted: onPrinted),
    );

/// PROD-213: the picture of a card this shop has sold, for its customer. HQ's template decides what stands on it, as on the
/// receipt. Null when it can't be drawn: the text goes alone then.
Future<Uint8List?> pictureOfSoldCard(BuildContext context, WidgetRef ref, RevealResult sold) async {
  final l = AppLocalizations.of(context)!;
  final ar = Localizations.localeOf(context).languageCode == 'ar';
  final p = sold.product, def = p.productDefinition, t = def.template;
  String? shown(bool show, String? text) => show && (text ?? '').trim().isNotEmpty ? text!.trim() : null;
  final serial = shown(t.showSerial, p.serialNumber), expiry = shown(t.showExpiry, p.expiryDate);
  final card = CardPicture(
    brand: ref.read(brandThemeProvider).light.colorScheme.primary,
    direction: ar ? TextDirection.rtl : TextDirection.ltr,
    logoUrl: shown(t.showAgentLogo, sold.agentLogoUrl),
    header: shown(true, t.headerText),
    shop: ref.read(authStateProvider).signedIn?.entity.meta.name.trim() ?? '',
    cardUrl: def.imageUrl,
    companyLogoUrl: shown(t.showCompanyLogo, sold.companyLogoUrl),
    company: shown(t.showCompanyName, sold.companyName),
    name: shown(t.showProductName, def.name) ?? shown(t.showCategoryName, sold.categoryName ?? def.name),
    price: t.showPrice ? Formatters.iqd(def.defaultPrice) : null,
    codeLabel: l.posPin,
    code: shown(t.showPin, p.pin),
    qr: t.qrEnabled ? t.qrPayload(pin: p.pin, serial: p.serialNumber) : null,
    howTo: qrCaption(t),
    details: [
      if (serial != null) (label: l.posSerial, value: serial),
      if (expiry != null) (label: ar ? 'تاريخ الانتهاء' : 'Expiry', value: expiry),
      if (sold.receiptNo > 0) (label: ar ? 'رقم العملية' : 'Receipt #', value: '${sold.receiptNo}'),
    ],
    footer: shown(true, t.footerText),
  );
  try {
    return await ref.read(drawCardPictureProvider)(card);
  } catch (_) {
    return null;
  }
}

/// Bottom sheet for a recovered sale: print again (confirms the print outcome),
/// copy the PIN, or share the card: its picture with the receipt as text.
class _ReprintSheet extends ConsumerStatefulWidget {
  const _ReprintSheet({required this.recovered, required this.saleId, required this.onPrinted});
  final RevealResult recovered;
  final String saleId;
  final VoidCallback onPrinted;

  @override
  ConsumerState<_ReprintSheet> createState() => _ReprintSheetState();
}

class _ReprintSheetState extends ConsumerState<_ReprintSheet> {
  bool _printing = false;
  bool _drawing = false; // the picture for the customer is not ready yet
  Future<Uint8List?>? _picture;
  ({String text, bool done})? _note;

  Future<Uint8List?> _cardPicture() => _picture ??= pictureOfSoldCard(context, ref, widget.recovered);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (onIPhone) unawaited(_cardPicture()); // ready before the tap
  }

  void _say(String text, {required bool done}) {
    if (mounted) setState(() => _note = (text: text, done: done));
  }

  /// PROD-213: the card's picture with the receipt as text, in the phone's own share window. Without one (a computer) the
  /// text is copied.
  Future<void> _share() async {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    setState(() {
      _drawing = true;
      _note = null;
    });
    final picture = await _cardPicture();
    if (!mounted) return;
    setState(() => _drawing = false);
    final (:shared, :copied) = await shareOrCopy(_receiptText(), picture: picture);
    if (shared == false || (shared == true && !copied)) return;
    _say(
      switch (shared) {
        true => ar ? 'النص منسوخ أيضاً: الصقه تحت الصورة.' : 'The text is copied too: paste it under the picture.',
        _ when copied =>
          ar ? 'نُسخ الإيصال — ألصقه في أي تطبيق للمشاركة' : 'Receipt copied — paste it anywhere to share',
        _ => ar ? 'الهاتف لم يفتح المشاركة. اضغط «مشاركة».' : 'The phone did not open sharing. Press “Share”.',
      },
      done: copied,
    );
  }

  String _receiptText() {
    final p = widget.recovered.product;
    final def = p.productDefinition;
    return [
      widget.recovered.companyName ?? '',
      def.name,
      'SN: ${p.serialNumber}',
      'PIN: ${p.pin}',
      if (p.expiryDate != null && p.expiryDate!.isNotEmpty) 'EXP: ${p.expiryDate}',
      '#${widget.recovered.receiptNo}',
    ].where((s) => s.isNotEmpty).join('\n');
  }

  Future<void> _print() async {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    // Same labels as the on-screen voucher; read before any await.
    final l = AppLocalizations.of(context)!;
    final labelExpiry = ar ? 'تاريخ الانتهاء' : 'Expiry';
    final labelReceiptNo = ar ? 'رقم العملية' : 'Receipt #';
    setState(() => _printing = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final auth = ref.read(authStateProvider).signedIn;
      final p = widget.recovered.product;
      final def = p.productDefinition;
      final t = def.template;
      // UX-59: time-boxed. A reprint is for a customer standing at the counter
      // holding a card that already failed once — a logo download is not allowed
      // to be the reason the paper is slow a second time.
      final agentLogo = t.showAgentLogo ? await receiptLogoForPrinting(widget.recovered.agentLogoUrl) : null;
      final companyLogo = t.showCompanyLogo ? await receiptLogoForPrinting(widget.recovered.companyLogoUrl) : null;
      // CR-06: the reprint used to build ESC/POS only, so on a vendor-intent
      // terminal it threw "no printer" instead of reprinting. One job now covers
      // every transport.
      final job = await buildVoucherPrintJob(
        template: t,
        headerFallback: auth?.entity.meta.name ?? 'POS',
        shopName: auth?.entity.meta.name ?? 'Store',
        productName: def.name,
        price: Formatters.iqd(def.defaultPrice),
        serial: p.serialNumber,
        pin: p.pin,
        timestamp: DateTime.now(),
        agentLogo: agentLogo,
        companyLogo: companyLogo,
        companyName: widget.recovered.companyName,
        categoryName: widget.recovered.categoryName ?? def.name,
        expiry: p.expiryDate,
        receiptNo: widget.recovered.receiptNo,
        labelSerial: l.posSerial,
        labelPin: l.posPin,
        labelExpiry: labelExpiry,
        labelReceiptNo: labelReceiptNo,
      );
      await ref.read(printQueueProvider).enqueue(job);
      // B-054: a successful physical print confirms the sale's print outcome.
      final opId = widget.saleId;
      if (opId.isNotEmpty) {
        try {
          await ProductRepository(ref.read(apiClientProvider))
              .confirmPrint(opId, printed: true);
        } catch (_) {}
      }
      widget.onPrinted();
      if (mounted) showPrintedSnack(messenger, ar ? 'تمت الطباعة' : 'Printed');
    } catch (e) {
      // PROD-079: this said «مشكلة في الاتصال — تحقق من الشبكة» for a printer that refused the receipt.
      _say(printerErrorMessage(e, ar: ar), done: false);
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final cs = Theme.of(context).colorScheme;
    final p = widget.recovered.product;
    // UX-131: this sheet hand-rolled the 36×4 grab pill, its own title block, its
    // own keyboard inset and no height cap — the four things SheetFrame decides
    // once. It is safe to migrate where the voucher sheets in pos_home_page are
    // not: this card is ALREADY sold, so there is no PopScope / enableDrag:false
    // contract here that a change in sheet chrome could undermine.
    return SheetFrame(
      eyebrow: ar ? 'إعادة الطباعة' : 'Reprint',
      title: widget.recovered.categoryName ?? p.productDefinition.name,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // Kept mono and in the body rather than passed as SheetFrame's
        // `subtitle`: a serial is transcribed digit by digit onto a dispute, and
        // the subtitle slot is proportional body text.
        Text('SN ${p.serialNumber}',
            textAlign: TextAlign.center,
            style: IntesharType.mono(IntesharScale.body, color: cs.onSurfaceVariant)),
        const SizedBox(height: 6),
        SelectableText(p.pin,
            textAlign: TextAlign.center,
            style: IntesharType.mono(22, color: cs.onSurface, letterSpacing: 2)),
        const SizedBox(height: IntesharSpacing.lg),
        // UX-91: a retry looks exactly like a hang unless it says so.
        const PrintQueueLine(),
        FilledButton.icon(
          onPressed: _printing ? null : _print,
          icon: const Icon(Icons.print_outlined, size: 18),
          label: Text(ar ? 'طباعة' : 'Print'),
        ),
        const SizedBox(height: 8),
        if (_note case final note?) ...[
          PosNote(note.text, done: note.done),
          const SizedBox(height: 8),
        ],
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () async {
                final copied = await copyText(p.pin);
                _say(
                  copied
                      ? (ar ? 'تم النسخ' : 'Copied')
                      : (ar ? 'الهاتف لم يسمح بالنسخ. حاول مرة أخرى.' : 'The phone did not allow the copy. Try again.'),
                  done: copied,
                );
              },
              icon: const Icon(Icons.copy, size: 16),
              label: Text(ar ? 'نسخ الرمز' : 'Copy PIN'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _drawing ? null : _share,
              icon: const Icon(Icons.share_outlined, size: 16),
              label: Text(ar ? 'مشاركة' : 'Share'),
            ),
          ),
        ]),
      ]),
    );
  }
}
