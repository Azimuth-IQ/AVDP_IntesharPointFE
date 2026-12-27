import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/files/report_export.dart';
import 'package:inteshar/core/geo/governorates.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/agents/data/agent_repository.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/companies/data/company_repository.dart';
import 'package:inteshar/features/price_log/data/price_log_repository.dart';
import 'package:inteshar/features/price_log/domain/price_change.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/shared/widgets/empty_state.dart';
import 'package:inteshar/shared/widgets/error_state.dart';

/// PROD-040: HQ's log of every price change — who changed which price, from what to what, when
/// and how. The client (28 Nov 2026): «اريد سجل باي تغيير يحصل على الاسعار غير قابل للتعديل».
///
/// Read-only: nothing on this page (or anywhere) edits or deletes a row. Only HQ users with the
/// "سجل تغيير الأسعار" permission reach it; the server checks it again.
class PriceLogPage extends ConsumerStatefulWidget {
  /// Tests inject a repository; the app builds one from the API client.
  final PriceLogRepository? repository;
  final Future<List<(String, String)>> Function()? loadAgents;
  final Future<List<(String, String)>> Function()? loadCompanies;

  const PriceLogPage({super.key, this.repository, this.loadAgents, this.loadCompanies});

  @override
  ConsumerState<PriceLogPage> createState() => _PriceLogPageState();
}

class _PriceLogPageState extends ConsumerState<PriceLogPage> {
  late DateTime _from;
  late DateTime _to;
  String? _kind;
  String? _entityId;
  String? _companyId;
  List<(String, String)> _agents = const [];
  List<(String, String)> _companies = const [];

  final List<PriceChange> _rows = [];
  int _page = 0;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;
  bool _exporting = false;
  int _generation = 0;

  PriceLogRepository get _repo => widget.repository ?? PriceLogRepository(ref.read(apiClientProvider));

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';
  String _t(String ar, String en) => _ar ? ar : en;

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  void initState() {
    super.initState();
    final today = _day(DateTime.now());
    _from = today.subtract(const Duration(days: 6));
    _to = today;
    _loadPickers();
    _reload();
  }

  Future<void> _loadPickers() async {
    try {
      final agents = await (widget.loadAgents ?? _defaultAgents)();
      if (mounted) setState(() => _agents = agents);
    } catch (_) {}
    try {
      final companies = await (widget.loadCompanies ?? _defaultCompanies)();
      if (mounted) setState(() => _companies = companies);
    } catch (_) {}
  }

  Future<List<(String, String)>> _defaultAgents() async {
    final repo = AgentRepository(ref.read(apiClientProvider));
    final mains = await repo.listAll('AGENT1');
    final subs = await repo.listAll('AGENT2');
    return [
      ...mains.map((e) => (e.id, e.name)),
      ...subs.map((e) => (e.id, e.name)),
    ];
  }

  Future<List<(String, String)>> _defaultCompanies() async {
    final list = await CompanyRepository(ref.read(apiClientProvider)).readAll();
    return [for (final c in list) (c.id, c.name)];
  }

  Future<void> _reload() async {
    final gen = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
      _rows.clear();
      _page = 0;
      _hasMore = false;
    });
    try {
      final p = await _read(0);
      if (!mounted || gen != _generation) return;
      setState(() {
        _rows.addAll(p.items);
        _hasMore = p.hasMore;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _more() async {
    if (_loadingMore || !_hasMore) return;
    final gen = _generation;
    setState(() => _loadingMore = true);
    try {
      final p = await _read(_page + 1);
      if (!mounted || gen != _generation) return;
      setState(() {
        _page++;
        _rows.addAll(p.items);
        _hasMore = p.hasMore;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<PriceChangePage> _read(int page) => _repo.read(
        from: Formatters.date(_from),
        to: Formatters.date(_to),
        entityId: _entityId,
        companyId: _companyId,
        kind: _kind,
        page: page,
      );

  void _setRange(DateTime from, DateTime to) {
    _from = _day(from);
    _to = _day(to);
    _reload();
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: _day(now),
      initialDateRange: DateTimeRange(start: _from, end: _to),
    );
    if (picked != null) _setRange(picked.start, picked.end);
  }

  // ── wording ──────────────────────────────────────────────────────────────

  /// The name at the top of a supplier's page.
  String _title(Supplier x) => NojoomStrings.forLanguage(x, ar: _ar).title;
  static Supplier _supplier(PriceChange c) => Supplier.byId(c.supplierId) ?? Supplier.rabiaa;

  String _via(PriceChange c) => switch (c.via) {
        PriceChange.viaPage => _t('صفحة الأسعار', 'Price page'),
        PriceChange.viaSheet => _t('ملف Excel', 'Excel sheet'),
        PriceChange.viaCategory => _t('شاشة الفئات', 'Categories screen'),
        PriceChange.viaCompany => _t('شاشة الشركات', 'Companies screen'),
        PriceChange.viaApiCards => _t('صفحة ${_title(_supplier(c))}', '${_title(_supplier(c))} page'),
        _ => _t('غير محدد', 'Not stated'),
      };

  /// A price set on a supplier's page is named after it: a row's own, or, for the filter, all that are switched on.
  String _apiPrice(List<Supplier> of) =>
      _t('سعر ${of.map(_title).join(' أو ')}', '${of.map(_title).join(' or ')} price');

  String _kindOf(PriceChange c) => c.kind == PriceChange.apiPrice ? _apiPrice([_supplier(c)]) : _kindLabel(c.kind);

  String _kindLabel(String kind) => switch (kind) {
        PriceChange.agentPrice => _t('سعر وكيل', 'Agent price'),
        PriceChange.officialPrice => _t('السعر الرسمي', 'Official price'),
        PriceChange.priceFloor => _t('حد السعر (آسيا / زين)', 'Price floor (Asiacell / Zain)'),
        PriceChange.apiPrice => _apiPrice(suppliersOf(ref.read(authStateProvider).signedIn?.entity)),
        _ => kind,
      };

  String _tier(String type) => switch (type) {
        'INTESHAR' => _t('الإدارة', 'HQ'),
        'AGENT1' => _t('وكيل رئيسي', 'Main agent'),
        'AGENT2' => _t('وكيل فرعي', 'Sub agent'),
        'STORE' => _t('نقطة بيع', 'Shop'),
        _ => type,
      };

  /// Whose number it is: an agent's, or HQ's for everyone.
  String _for(PriceChange c) => c.forEntityName.isNotEmpty
      ? c.forEntityName
      : c.forEntityId.isNotEmpty
          ? c.forEntityId
          : (c.kind == PriceChange.apiPrice ? _t('الجميع', 'Everyone') : '');

  /// The card, with its governorate when the number is for that one alone.
  String _card(PriceChange c) => c.governorate.isEmpty
      ? c.category
      : '${c.category} · ${governorateLabel(c.governorate, _t('ar', 'en'))}';

  /// Whose price / what rule changed.
  String _subject(PriceChange c) => switch (c.kind) {
        PriceChange.apiPrice => '${_for(c)} — ${_card(c)}',
        PriceChange.agentPrice =>
          '${c.forEntityName.isEmpty ? c.forEntityId : c.forEntityName} — ${c.category}',
        PriceChange.officialPrice => '${_t('السعر الرسمي', 'Official price')} — ${c.category}',
        PriceChange.priceFloor =>
          '${c.companyName.isEmpty ? c.companyId : c.companyName} — ${_t('لا يبيع الوكيل بأقل من سعر الجهة الأعلى', 'No agent below its parent\'s price')}',
        _ => c.category,
      };

  String _price(num? v) => v == null ? '—' : Formatters.money(v);

  String _onOff(bool? v) => v == true ? _t('مفعّل', 'On') : _t('متوقف', 'Off');

  /// "1,375 → 1,400", "— → 5,000" (no price before), "5,000 → —" (category deleted), "Off → On".
  String _change(PriceChange c) => c.kind == PriceChange.priceFloor
      ? '${_onOff(c.floorBefore)} → ${_onOff(c.floorAfter)}'
      : '${_price(c.oldPrice)} → ${_price(c.newPrice)}';

  String _by(PriceChange c) {
    final name = c.byEntityName.isEmpty ? _t('النظام', 'System') : c.byEntityName;
    return c.byPhone.isEmpty ? name : '$name · ${c.byPhone}';
  }

  String _when(PriceChange c) => c.at == null ? '' : Formatters.dateTime(Formatters.baghdad(c.at!)); // PROD-069

  // ── export ───────────────────────────────────────────────────────────────

  Future<void> _export() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _exporting = true);
    final from = Formatters.date(_from), to = Formatters.date(_to);
    try {
      final (rows, cut) = await _repo.readAll(
          from: from, to: to, entityId: _entityId, companyId: _companyId, kind: _kind);
      if (rows.isEmpty) {
        messenger.showSnackBar(SnackBar(content: Text(_t('لا يوجد ما يُحفظ', 'Nothing to save'))));
        return;
      }
      String pick(List<(String, String)> list, String? id) =>
          id == null ? _t('الكل', 'All') : list.firstWhere((e) => e.$1 == id, orElse: () => (id, id)).$2;
      final path = await exportRowsToXlsx(
        fileName: 'price-changes-${from}_$to',
        sheetName: 'price changes',
        headers: [
          _t('الوقت', 'Time'),
          _t('النوع', 'Kind'),
          _t('من غيّر', 'Changed by'),
          _t('الرقم', 'Phone'),
          _t('سعر من', 'Whose price'),
          _t('نوع الحساب', 'Tier'),
          _t('الفئة', 'Category'),
          _t('الشركة', 'Company'),
          _t('القديم', 'Old'),
          _t('الجديد', 'New'),
          _t('الطريقة', 'How'),
        ],
        rows: [
          for (final c in rows)
            [
              _when(c),
              _kindOf(c),
              c.byEntityName.isEmpty ? _t('النظام', 'System') : c.byEntityName,
              c.byPhone,
              _for(c),
              c.forEntityType.isEmpty ? '' : _tier(c.forEntityType),
              c.kind == PriceChange.priceFloor ? '' : _card(c),
              c.companyName,
              if (c.kind == PriceChange.priceFloor) _onOff(c.floorBefore) else c.oldPrice ?? '',
              if (c.kind == PriceChange.priceFloor) _onOff(c.floorAfter) else c.newPrice ?? '',
              _via(c),
            ],
        ],
        provenance: [
          (_t('التقرير', 'Report'), _t('سجل تغيير الأسعار', 'Price-change log')),
          (_t('الفترة', 'Dates'), '$from → $to'),
          (_t('النوع', 'Kind'), _kind == null ? _t('الكل', 'All') : _kindLabel(_kind!)),
          (_t('الوكيل', 'Agent'), pick(_agents, _entityId)),
          (_t('الشركة', 'Company'), pick(_companies, _companyId)),
          (_t('عدد التغييرات', 'Changes'), Formatters.money(rows.length)),
          if (cut) (_t('ملاحظة', 'Note'), _t('الملف يضم أحدث 20,000 تغيير فقط', 'Only the latest 20,000 changes')),
          (_t('وقت الإصدار', 'Generated'), Formatters.dateTime(DateTime.now())),
        ],
      );
      if (mounted) {
        messenger.showSnackBar(SnackBar(
            content: Text(path == null ? _t('أُلغي الحفظ', 'Save cancelled') : _t('تم حفظ الملف', 'File saved'))));
      }
    } catch (e) {
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  // ── layout ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(_t('سجل تغيير الأسعار', 'Price-change log')),
        actions: [
          IconButton(
            tooltip: _t('حفظ Excel', 'Save Excel'),
            onPressed: _exporting || _loading ? null : _export,
            icon: _exporting
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.download_outlined),
          ),
          const SizedBox(width: IntesharSpacing.sm),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: Column(children: [
            _filters(cs),
            Expanded(child: _results(cs)),
          ]),
        ),
      ),
    );
  }

  Widget _filters(ColorScheme cs) {
    final today = _day(DateTime.now());
    bool isRange(DateTime f, DateTime t) => _from == f && _to == t;
    Widget chip(String label, DateTime f, DateTime t) => ChoiceChip(
          label: Text(label),
          selected: isRange(f, t),
          onSelected: (_) => _setRange(f, t),
        );
    Widget dropdown(String label, String? value, List<(String, String)> items, ValueChanged<String?> onChanged,
            {required String all}) =>
        DropdownButtonFormField<String?>(
          key: ValueKey('$label-${items.length}'),
          initialValue: items.any((e) => e.$1 == value) ? value : null,
          isExpanded: true,
          decoration: InputDecoration(isDense: true, labelText: label),
          items: [
            DropdownMenuItem<String?>(value: null, child: Text(all)),
            for (final (id, name) in items)
              DropdownMenuItem<String?>(value: id, child: Text(name, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: onChanged,
        );
    final kinds = [
      (PriceChange.agentPrice, _kindLabel(PriceChange.agentPrice)),
      (PriceChange.officialPrice, _kindLabel(PriceChange.officialPrice)),
      (PriceChange.priceFloor, _kindLabel(PriceChange.priceFloor)),
      if (suppliersOf(ref.watch(authStateProvider).signedIn?.entity).isNotEmpty)
        (PriceChange.apiPrice, _kindLabel(PriceChange.apiPrice)),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: IntesharSpacing.sm, runSpacing: IntesharSpacing.sm, children: [
          chip(_t('اليوم', 'Today'), today, today),
          chip(_t('آخر 7 أيام', 'Last 7 days'), today.subtract(const Duration(days: 6)), today),
          chip(_t('هذا الشهر', 'This month'), DateTime(today.year, today.month), today),
          chip(_t('آخر 90 يوماً', 'Last 90 days'), today.subtract(const Duration(days: 89)), today),
        ]),
        const SizedBox(height: IntesharSpacing.sm),
        LayoutBuilder(builder: (context, c) {
          final range = OutlinedButton.icon(
            icon: const Icon(Icons.date_range, size: 18),
            label: Text(
              _from == _to ? Formatters.date(_from) : '${Formatters.date(_from)} → ${Formatters.date(_to)}',
              overflow: TextOverflow.ellipsis,
            ),
            onPressed: _pickRange,
          );
          final fields = [
            dropdown(_t('النوع', 'Kind'), _kind, kinds, (v) {
              _kind = v;
              _reload();
            }, all: _t('كل الأنواع', 'All kinds')),
            dropdown(_t('الوكيل', 'Agent'), _entityId, _agents, (v) {
              _entityId = v;
              _reload();
            }, all: _t('كل الوكلاء', 'All agents')),
            dropdown(_t('الشركة', 'Company'), _companyId, _companies, (v) {
              _companyId = v;
              _reload();
            }, all: _t('كل الشركات', 'All companies')),
          ];
          if (c.maxWidth >= 760) {
            return Row(children: [
              Expanded(child: range),
              for (final f in fields) ...[const SizedBox(width: IntesharSpacing.sm), Expanded(child: f)],
            ]);
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            range,
            for (final f in fields) ...[const SizedBox(height: IntesharSpacing.sm), f],
          ]);
        }),
      ]),
    );
  }

  Widget _results(ColorScheme cs) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      // Not allowed: say what to do, in the user's language (the server's text is for developers).
      if (ApiException.from(_error)?.statusCode == 403) {
        return EmptyState(
          icon: Icons.lock_outline,
          message: _t('ليست لديك صلاحية «سجل تغيير الأسعار». يفعّلها لك مدير الإدارة من «المستخدمون».',
              'You do not have the "Price-change log" permission. An HQ admin can turn it on for you in Users.'),
        );
      }
      return ErrorState(error: _error!, onRetry: _reload);
    }
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (_rows.isEmpty)
            EmptyState(
              icon: Icons.price_change_outlined,
              message: _t('لا توجد تغييرات على الأسعار في هذه الفترة', 'No price changes in these dates'),
              dense: true,
            )
          else
            for (final c in _rows) _row(cs, c),
          if (_hasMore)
            Padding(
              padding: const EdgeInsets.only(top: IntesharSpacing.sm),
              child: Center(
                child: OutlinedButton(
                  onPressed: _loadingMore ? null : _more,
                  child: _loadingMore
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(_t('عرض المزيد', 'Show more')),
                ),
              ),
            ),
          const SizedBox(height: IntesharSpacing.lg),
          Text(
            _t('لا يمكن لأحد تعديل أو حذف أي سطر في هذا السجل. يبدأ السجل من يوم تشغيله: التغييرات التي سبقته لم تُسجَّل.',
                'Nobody can edit or delete a line of this log. It starts on the day it went live: earlier changes were never recorded.'),
            style: IntesharType.sans(12, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _row(ColorScheme cs, PriceChange c) {
    final dir = c.direction;
    final changeColor = dir > 0 ? cs.tertiary : (dir < 0 ? cs.error : cs.onSurface);
    final arrow = dir > 0 ? Icons.arrow_upward : (dir < 0 ? Icons.arrow_downward : Icons.swap_horiz);
    return Container(
      margin: const EdgeInsets.only(bottom: IntesharSpacing.sm),
      padding: const EdgeInsets.all(IntesharSpacing.md),
      decoration: BoxDecoration(
        border: Border.all(color: cs.outlineVariant),
        borderRadius: BorderRadius.circular(IntesharRadii.md),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_subject(c), style: IntesharType.sans(14, w: IntesharWeight.bold)),
            const SizedBox(height: 2),
            Text(
              [
                if ((c.kind == PriceChange.agentPrice || c.kind == PriceChange.apiPrice) && c.forEntityType.isNotEmpty)
                  _tier(c.forEntityType),
                if (c.kind != PriceChange.priceFloor && c.companyName.isNotEmpty) c.companyName,
              ].join(' · '),
              style: IntesharType.sans(12, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: IntesharSpacing.xs),
            Text('${_t('بواسطة', 'By')}: ${_by(c)}', style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
            Text('${_when(c)} · ${_via(c)}', style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
          ]),
        ),
        const SizedBox(width: IntesharSpacing.sm),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(arrow, size: 16, color: changeColor),
            const SizedBox(width: 4),
            Text(_change(c), style: IntesharType.sans(15, w: IntesharWeight.bold, color: changeColor)),
          ]),
          const SizedBox(height: 2),
          Text(_kindOf(c), style: IntesharType.sans(11, color: cs.onSurfaceVariant)),
        ]),
      ]),
    );
  }
}
