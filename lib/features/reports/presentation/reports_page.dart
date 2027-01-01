import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/error_mapper.dart';
import 'package:inteshar/core/api/paged.dart';
import 'package:inteshar/core/files/report_export.dart';
import 'package:inteshar/core/geo/governorates.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/agents/data/agent_repository.dart';
import 'package:inteshar/features/companies/data/company_repository.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/data/entity_repository.dart';
import 'package:inteshar/features/inventory/data/definition_repository.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/inventory/domain/sku_summary.dart';
import 'package:inteshar/features/pricing/domain/pricing_models.dart';
import 'package:inteshar/features/reports/data/reports_repository.dart';
import 'package:inteshar/features/reports/domain/catalog_order.dart';
import 'package:inteshar/features/reports/domain/report_filters.dart';
import 'package:inteshar/features/reports/domain/report_rows.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/empty_state.dart';
import 'package:inteshar/shared/widgets/entity_search_picker.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';
import 'package:inteshar/shared/widgets/responsive.dart';
import 'package:inteshar/core/utils/image_decode.dart';
import 'package:inteshar/core/images/net_picture.dart';

/// The Reports section (client spec `Docs/spec/سستم.xlsx` → التقارير). Phase 1 (Prices #7,
/// Stock #8, Detailed #9) + Phase 2 (POS balances #1, Agent balances #2, Transfers #3).
/// Sales/upload reports (#4-6) + export land in Phase 3-4 — see
/// `Docs/plans/REPORTING-MODULE-BUILD-MAP.md`.
class ReportsPage extends ConsumerStatefulWidget {
  const ReportsPage({super.key});

  @override
  ConsumerState<ReportsPage> createState() => _ReportsPageState();
}

class _RS {
  final bool ar;
  const _RS(this.ar);
  factory _RS.of(BuildContext c) => _RS(Localizations.localeOf(c).languageCode == 'ar');
  String p(String en, String arT) => ar ? arT : en;

  // PROD-191: a retired shop stays in the balances while it still holds money; its name says so.
  String get archived => p('Archived', 'مؤرشفة');
  String accountName(BalanceRosterRow r) => r.archived ? '${r.name} · $archived' : r.name;

  String get eyebrow => p('Reports', 'التقارير');
  String get title => p('Reports', 'التقارير');
  // UX-105: Reports and System Activity are both in Oversight, both show
  // transfers/entities/users, and neither said which to open. The stated split:
  // reports = TOTALS over a period; activity = individual events as they land.
  String get subtitle => p(
      'Totals over a period — balances, transfers, prices and stock',
      'مجاميع على مدة زمنية — الأرصدة والتحويلات والأسعار والمخزون');
  String get goActivity => p('System Activity', 'نشاط النظام');
  String get goActivityHint => p(
      'Looking for a single event as it happened? That is System Activity.',
      'تبحث عن حدث مفرد لحظة وقوعه؟ ذلك في نشاط النظام.');
  String get tabPrices => p('Prices', 'الأسعار');
  String get tabStock => p('Stock', 'المخزون');
  String get tabDetailed => p('Detailed', 'مفصّل');
  String get tabPosBalances => p('POS balances', 'أرصدة نقاط البيع');
  String get tabAgentBalances => p('Agent balances', 'أرصدة الوكلاء');
  String get tabTransfers => p('Transfers', 'التحويلات');
  String get viewFor => p('Report for', 'التقرير لـ');
  // UX-29: the dropdown only ever held self + DIRECT children, so a Main Agent
  // could scope a report to a sub-agent but never to one of the shops beneath
  // it — the leaves where selling actually happens. The read routes are already
  // self-or-descendant scoped, so the whole subtree is reachable; it just needed
  // a way to reach it that isn't a list of every descendant.
  String get searchAccounts =>
      p('Search any account below you', 'ابحث في أي حساب تابع لك');
  String get self => p('Me', 'أنا');
  String get everyone => p('All', 'الكل'); // PROD-054
  String get company => p('Company', 'الشركة');
  String get category => p('Category', 'الفئة');
  String get base => p('Base', 'الأساسي');
  String get agent => p('Agent', 'الوكيل');
  String get effective => p('Effective', 'الفعلي');
  String get available => p('Available', 'المتوفر');
  String get total => p('Total', 'الكلي');
  String get used => p('Used', 'مُستخدَم');
  String get value => p('Value', 'القيمة');
  // UX-36: this is `PricingCatalog.inventoryWorth` — the SAME server figure, on
  // the SAME basis, that the pricing screen labels قيمة المخزون. Calling it
  // "المجموع الكلي (الرصيد القابل للتحويل)" here made one number look like two
  // different things, and implied a relationship to the virtual balance it does
  // not have. Named after what it is, with its basis stated beneath.
  String get grandTotal => p('Stock value', 'قيمة المخزون');
  String get grandTotalBasis => p(
      'Available cards × their effective price — not the transferable balance.',
      'الكروت المتوفرة × سعرها الفعلي — وليس الرصيد القابل للتحويل.');
  String get untagged => p('No region', 'بدون محافظة');
  String get uncategorized => p('Uncategorized', 'بدون شركة');
  String get empty => p('Nothing to report yet.', 'لا توجد بيانات للتقرير بعد.');
  String get owner => p('Owner', 'المالك');
  String get phone => p('Phone', 'الهاتف');
  String get balance => p('Balance', 'الرصيد');
  // Export-only columns: the table has no room for them, the sheet does.
  String get spent => p('Spent', 'المصروف');
  String get posPoints => p('POS points', 'نقاط البيع');
  String get mainAgent => p('Main agent', 'الوكيل الرئيسي');
  String get subAgent => p('Sub agent', 'الوكيل الفرعي');
  String get governorate => p('Governorate', 'المحافظة');
  String get transferAmount => p('Transfer', 'التحويل');
  String get balanceAfter => p('After (credits)', 'بعد (إيداعات)');
  String get allDates => p('All dates', 'كل التواريخ');
  String get pickRange => p('Date range', 'المدة');
  String get tabSold => p('Sold cards', 'الكروت المباعة');
  String get tabTotalSold => p('Total sold', 'إجمالي المباع');
  String get tabUploaded => p('Uploaded', 'المرفوعة');
  String get cards => p('Cards', 'الكروت');
  // Align on the canonical store term (متجر), not المكتب (= office) — B-079.
  String get store => p('Store', 'المتجر');
  // PROD-178: the figure beside the total says what it counts.
  String get shopsThatSold => p('Stores that sold', 'متاجر باعت');
  String get export => p('Export', 'تصدير');
  String get exported => p('Report exported', 'تم تصدير التقرير');
  String get nothingToExport => p('Nothing to export', 'لا توجد بيانات للتصدير');
  // PROD-205: one file for a main agent, a column for each of its sub-agents.
  String get exportAllAgents => p('Export all agents', 'تصدير كل الوكلاء');
  String get price => p('Price', 'السعر');
  String get priceMeaning => p("What each agent's shops pay", 'ما تدفعه متاجر كل وكيل');
  String get hiddenCard => p('Hidden', 'مخفية');
  String get noPrice => p('No price', 'بدون سعر');
  // UX-81: an export walks EVERY page of a paged feed — up to 200 sequential
  // requests — and used to change nothing on screen while it did.
  String get exporting => p('Exporting…', 'جارٍ التصدير…');
  String exportingRows(int n) =>
      p('Exporting… $n rows', 'جارٍ التصدير… $n صف');
  String get exportCancelled =>
      p('Export cancelled — no file saved', 'أُلغي التصدير — لم يُحفظ أي ملف');
  String get date => p('Date', 'التاريخ');
  String get time => p('Time', 'الوقت');
  String get from => p('From', 'من');
  String get to => p('To', 'إلى');
  String get source => p('Source', 'المصدر');
  String get destination => p('Destination', 'الوجهة');
  String get agentLabel => p('Agent', 'الوكيل');
  String get loadMore => p('Load more', 'تحميل المزيد');
  String get totalMoved => p('Total moved', 'إجمالي المحوَّل');
  String get totalSoldCards => p('Total cards sold', 'إجمالي الكروت المباعة');
  String get totalUploaded => p('Total cards uploaded', 'إجمالي الكروت المرفوعة');
  // PROD-045: the per-upload rows — the date and the time as two columns, on screen and in Excel.
  String get uploadDate => p('Date', 'التاريخ');
  String get uploadTime => p('Time (Baghdad)', 'الوقت (بغداد)');
  String get uploadsCount => p('Uploads', 'عمليات الرفع');
  String get emptyInRange =>
      p('Nothing in this date range.', 'لا توجد بيانات ضمن هذه المدة.');
  String get searchAllDates => p('Search all dates', 'ابحث في كل التواريخ');
  String get searchRoster => p('Search name, owner, phone…', 'ابحث بالاسم أو المالك أو الهاتف…');
  String get allGovernorates => p('All', 'الكل');
  String get familyMoney => p('Money', 'الأموال');
  String get familyStock => p('Stock', 'المخزون');
  String get familyActivity => p('Activity', 'الحركة');
  String get noMatchLoaded => p(
      'No match in the rows loaded so far — try Load more.',
      'لا نتائج ضمن الصفوف المحمّلة — جرّب تحميل المزيد.');
  String get generatedAt => p('Generated', 'تاريخ الإنشاء');
  String get exportTruncated =>
      p('Export stopped at the row cap — the sheet is incomplete',
        'توقّف التصدير عند الحد الأقصى للصفوف — الملف غير مكتمل');
  // UX-34: the roster serves BOTH balance tabs, so the tier has to be on the row —
  // otherwise a Main Agent and a Sub Agent are indistinguishable.
  String get tier => p('Type', 'النوع');
  String get hq => p('Headquarters', 'الإدارة');
  // UX-35: `ordersSpent` / `grantsOut` / `storeCount` were parsed, exported and
  // never shown — so the roster gave one number per account and no answer to
  // "made of what". Same three words the dashboard balance card uses (UX-20),
  // so the two screens describe the same money the same way.
  // PROD-198 (the client, 31 Dec): «إضافة الرصيد المستلم بالنسبة للوكيل الفرعي».
  String get received => p('Received', 'الرصيد المستلم');
  String get givenOut => p('Given out', 'المُحوَّل');
  String get rosterComposition => p(
      'Balance = received − given to its own accounts − spent.',
      'الرصيد = المستلم − المُحوَّل إلى حساباته − المصروف.');
  /// The report's own account inside the transfers on screen: what came in and what it gave on.
  String receivedAndGiven(String account, String got, String gave) =>
      p('$account: received $got · given out $gave', '$account: استلم $got · حوّل $gave');
  // UX-43: the pricing screen states its export scope on screen; the reports now
  // do the same, so a filtered view and its sheet can't quietly differ.
  String exportFollows(String scope) =>
      p('Export follows: $scope', 'التصدير يتبع: $scope');
  // UX-39: a sorted column over a paged feed is sorted over what is LOADED.
  String sortedOf(int n) => p(
      'Sorted over the $n rows loaded so far — not the whole report.',
      'الترتيب على $n صفًا محمّلًا فقط — وليس على كامل التقرير.');
  String get sortBy => p('Sort', 'ترتيب');
  String get sortNone => p('Original order', 'الترتيب الأصلي');
  // UX-33: a paged total is a total of what is LOADED, not of what exists. Say so
  // on screen rather than letting a finance user read page 1 as the whole figure.
  String partialOf(int n) => p(
      'Partial — over the $n rows loaded so far. Load more, or export for the full figure.',
      'جزئي — على $n صفًا محمّلًا حتى الآن. حمّل المزيد، أو صدّر الملف للرقم الكامل.');
  // UX-40: every figure in the app was a snapshot or a single-window sum, so
  // "did we sell more than last week" needed two exports and Excel. The dated
  // reports already carry a window, so the previous EQUAL window is one more
  // request away — and the comparison is only ever stated when both ends of it
  // are complete figures.
  String vsPrevious(String range) =>
      p('vs the previous period ($range)', 'مقارنة بالمدة السابقة ($range)');
  /// "30 days" / "30 يوم" — the length of the window being compared.
  String windowOfDays(int n) => n == 1 ? p('1 day', 'يوم واحد') : lastDays(n);
  // PROD-198: the periods one press away.
  String get today => p('Today', 'اليوم');
  String get yesterday => p('Yesterday', 'أمس');
  String lastDays(int n) => p('$n days', n <= 10 ? '$n أيام' : '$n يوم');
  /// Today isn't over, so «38% less than yesterday» would be said every morning. The whole of yesterday is told instead.
  String yesterdayWhole(String value) => p('Yesterday, the whole day: $value', 'أمس، اليوم كاملاً: $value');
  // PROD-127: the button that stays in view.
  String get refresh => p('Refresh', 'تحديث');
  String get allCompanies => p('All companies', 'كل الشركات');
  String get allCards => p('All cards', 'كل الفئات');
  String get comparing =>
      p('Comparing with the previous period…', 'جارٍ المقارنة بالمدة السابقة…');
  String get deltaUnavailable => p('Previous period could not be loaded',
      'تعذّر تحميل بيانات المدة السابقة');
  // The transfers total is flagged partial while more pages exist; a change
  // computed from a partial total would be a lie, so say why there isn't one.
  String get deltaNeedsFullTotal => p(
      'No comparison while the total is partial — load more, or export.',
      'لا تتوفر مقارنة على مجموع جزئي — حمّل المزيد، أو صدّر الملف.');
  String get deltaPrevPartial => p(
      'The previous period is larger than one page — export to compare.',
      'المدة السابقة أكبر من صفحة واحدة — صدّر الملف للمقارنة.');
  String get more => p('more', 'أكثر');
  String get less => p('less', 'أقل');
  String get unchanged => p('no change', 'بلا تغيير');
  String get fromNothing =>
      p('up from nothing', 'ارتفاع من لا شيء');
  String get toNothing => p('down to nothing', 'انخفاض إلى لا شيء');
  /// The previous window itself, so the comparison names the dates it used.
  String previousWas(String range, String value) =>
      p('$range: $value', '$range: $value');
}

/// B-103: the 9 reports are really three families. Flat, they wrapped to FOUR rows
/// of chips (~140px) on a 360dp phone — with the page header, target picker and
/// date bar that was ~325px of chrome before the first data row.
enum _Family { money, stock, activity }

class _Tab {
  final String key;
  final String label;
  final _Family family;
  const _Tab(this.key, this.label, this.family);
}

/// A built sheet. UX-42: a cell is a `String` (identity: names, phones, dates) or
/// a `num` (a REAL number in the workbook — see `XlsxCell`). Amounts are handed
/// over unformatted; the number format does the grouping, so the sheet reads like
/// the screen and still sums, sorts and pivots.
class _Export {
  final List<String> headers;
  final List<List<XlsxCell>> rows;
  final String file;
  const _Export(this.headers, this.rows, this.file);
}

/// UX-40: the same headline figure, over the window immediately before the one on
/// screen.
///
/// [value] is null when it could not be established at all (no window selected,
/// or the request failed). [partial] means the previous window itself has more
/// pages behind it, so the figure is a page-1 sum — the caller must NOT compare
/// against it, for the same reason a partial current total cannot be compared.
class _PrevTotal {
  final num? value;
  final bool partial;
  const _PrevTotal(this.value, {this.partial = false});
  const _PrevTotal.unavailable()
      : value = null,
        partial = false;
}

/// UX-40: everything the total strip needs to say "and that is N% more than the
/// previous equal period" — or to say honestly why it cannot.
///
/// The current figure is folded by the page (it already does this for the export
/// stamp); the previous one is a future, so a slow second request never blocks
/// the report from rendering.
class _DeltaSpec {
  /// The on-screen headline total, as a number.
  final num current;

  /// The same total over the preceding window of equal length.
  final Future<_PrevTotal> previous;

  /// `yyyy-MM-dd → yyyy-MM-dd` for that preceding window.
  final String previousRange;

  /// Its length in days, for the caption ("vs the previous 30 days").
  final int days;

  /// PROD-198: the window is today alone, which is still running.
  final bool runningDay;

  /// The on-screen total is folded over loaded pages only (UX-33). A change
  /// computed from it would be a lie, so the strip says so instead.
  final bool currentPartial;

  /// Formats a figure exactly the way the headline above it is formatted.
  final String Function(num) fmt;

  /// The strings — the strip renders several sentences about this comparison.
  final _RS s;

  const _DeltaSpec({
    required this.current,
    required this.previous,
    required this.previousRange,
    required this.days,
    required this.currentPartial,
    required this.fmt,
    required this.s,
    this.runningDay = false,
  });
}

/// One date, or the first and the last of a period.
String _rangeText(String? from, String? to) => from == to ? '$from' : '$from → $to';

class _ReportsPageState extends ConsumerState<ReportsPage> {
  int _tab = 0;
  String? _targetId; // null = own entity
  DateTime? _from;
  DateTime? _to;

  List<(String, String)> _pickables = const []; // (id, label) for the agent target picker
  /// B-091: sku -> card artwork, for the stock report's image grid. SkuSummary
  /// carries no image, so the catalog is joined client-side (one read at boot).
  Map<String, String> _artBySku = const {};
  /// PROD-103: HQ's company + category «الترتيب», so the stock, prices and detailed reports (and their sheets) list
  /// the cards in the POS's order. A→Z until — or if never — the two lists load.
  CatalogOrder _order = CatalogOrder.byName;
  final Map<String, Future<dynamic>> _cache = {}; // per-tab futures, cleared on scope/date change
  bool _booting = true;

  ReportsRepository get _repo => ReportsRepository(ref.read(apiClientProvider));
  Entity? get _me => ref.read(authStateProvider).signedIn?.entity;
  bool get _isHq => _me?.type == EntityType.INTESHAR;
  String get _effectiveId => _targetId ?? _me?.id ?? '';

  /// PROD-054 (client, 1 Dec): a Main Agent's picker reads «الكل» (the whole network — the default, and what «أنا»
  /// used to show) then «أنا · name» (its OWN shops only, `direct=true`), then each sub-agent / shop.
  static const _allKey = '__all__';
  bool get _splitsMe => _me?.type == EntityType.AGENT1;
  bool get _direct => _splitsMe && _targetId != null && _targetId == _me?.id;

  /// PROD-127 (the client, 18 Dec): HQ holds no cards itself, so «المخزون» opened on «لا توجد بيانات» until somebody
  /// picked «الانتشار». While nobody has picked an account, HQ's two stock reports open on the first main agent that
  /// holds cards; the money and sales reports keep opening on HQ, which is everybody.
  List<String> _mainAgentIds = const [];
  String? _stockHolder;
  bool _holderSought = false;
  bool _opensOnHolder(String src) => _isHq && _targetId == null && (src == 'stock' || src == 'detailed');

  /// PROD-205: whose agents' prices go into one file: a main agent's own, whichever account it is reading; for HQ the
  /// account it reads. Null when that one has no agents.
  String? get _agentsOf {
    if (_splitsMe) return _me?.id;
    final id = _effectiveId;
    return _isHq && (id == _me?.id || _mainAgentIds.contains(id)) ? id : null;
  }

  /// The account the report [src] is about.
  String _idFor(String src) => _opensOnHolder(src) ? (_stockHolder ?? _effectiveId) : _effectiveId;

  /// Finds [_stockHolder] once, and answers with its stock (HQ's own, empty, when nobody holds any).
  Future<List<SkuSummary>> _seekHolder() async {
    var stock = const <SkuSummary>[];
    for (final id in [_effectiveId, ..._mainAgentIds]) {
      stock = await _repo.stockSummary(entityId: id);
      if (stock.any((k) => k.available > 0)) {
        _stockHolder = id;
        break;
      }
    }
    _holderSought = true;
    if (mounted) setState(() {}); // the picker above names the account
    return stock;
  }

  /// PROD-204: of HQ's three groups, those open to this user.
  List<_Tab> _tabsFor(_RS s) => [for (final t in _everyTab(s)) if (ref.shows('hq.reports.${t.family.name}')) t];

  List<_Tab> _everyTab(_RS s) => [
        // Money — what each account is worth and what moved between them.
        _Tab('posBalances', s.tabPosBalances, _Family.money),
        // #2 agent balances: admin + main agent only.
        if (_isHq || _me?.type == EntityType.AGENT1)
          _Tab('agentBalances', s.tabAgentBalances, _Family.money),
        _Tab('transfers', s.tabTransfers, _Family.money),
        // Stock & prices — what we hold and what it is worth.
        _Tab('prices', s.tabPrices, _Family.stock),
        // Stock + Detailed (inventory worth) only for tiers that hold cards
        // (HQ / Main Agent). Sub Agents & Stores draw-on-print → always empty (B-068).
        if (_me?.type.inventoryBacked ?? false) _Tab('stock', s.tabStock, _Family.stock),
        if (_me?.type.inventoryBacked ?? false) _Tab('detailed', s.tabDetailed, _Family.stock),
        // Activity — what happened over a window.
        _Tab('sold', s.tabSold, _Family.activity),
        _Tab('totalSold', s.tabTotalSold, _Family.activity),
        // #6 uploaded cards: admin + main agent only.
        if (_isHq || _me?.type == EntityType.AGENT1)
          _Tab('uploaded', s.tabUploaded, _Family.activity),
      ];

  String _familyLabel(_Family f, _RS s) => switch (f) {
        _Family.money => s.familyMoney,
        _Family.stock => s.familyStock,
        _Family.activity => s.familyActivity,
      };

  // sold + totalSold share one /sales fetch; everything else is its own source.
  String _sourceKey(String tab) => (tab == 'sold' || tab == 'totalSold') ? 'sales' : tab;
  bool _isDated(String key) =>
      key == 'transfers' || key == 'sold' || key == 'totalSold' || key == 'uploaded';

  @override
  void initState() {
    super.initState();
    // PROD-198 (the client, 31 Dec: «ديفلت تاريخ اليوم»): the dated reports open on today; the last 7 and 30 days are
    // one press away. B-097: clearing the range sends allDates=true EXPLICITLY — omitting from/to
    // used to fall through to the server's own 30-day default while the bar read
    // "All dates", so the report said "all" and returned a month.
    _from = _to = _today;
    // The labels come from the locale, which initState may not read (a debug assertion; first hit by PROD-054's
    // page test), so the boot starts right after the first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _boot();
    });
  }

  /// Label of the entity the report is currently scoped to (the picked agent, or self).
  String _agentLabelFor(String src) {
    if (_splitsMe && _targetId == null) return _RS.of(context).everyone;
    for (final (id, label) in _pickables) {
      if (id == _idFor(src)) return label;
    }
    return _me?.meta.name ?? '';
  }

  /// The name of the account itself, also where the list calls it «أنا» or «الكل».
  String _accountName(String src) => _idFor(src) == _me?.id ? (_me?.meta.name ?? '') : _agentLabelFor(src);

  Future<void> _boot() async {
    // B-091: the spec marks most report sheets "يضاف للكل" with an agent selector —
    // so a Main Agent gets one too, scoped to its OWN subtree (HQ sees everyone).
    final selfLabel = _RS.of(context).self;
    final allLabel = _RS.of(context).everyone;
    final archivedLabel = _RS.of(context).archived;
    final me = _me;
    if (_isHq) {
      try {
        final repo = AgentRepository(ref.read(apiClientProvider));
        final mains = await repo.listAll('AGENT1');
        final subs = await repo.listAll('AGENT2');
        _mainAgentIds = [for (final e in mains) e.id];
        _pickables = [
          if (me != null) (me.id, '$selfLabel · ${me.meta.name}'),
          ...mains.map((e) => (e.id, e.name)),
          ...subs.map((e) => (e.id, e.name)),
        ];
      } catch (_) {}
    } else if (me != null &&
        (me.type == EntityType.AGENT1 || me.type == EntityType.AGENT2)) {
      // UX-29: AGENT2 used to fall through here with no branch at all, so a Sub
      // Agent got no picker and could never isolate one of its own shops. Its
      // direct children ARE the shops, so the same query serves both tiers; a
      // Main Agent reaches ITS shops (grandchildren) through the search button.
      try {
        final children = await EntityRepository(ref.read(apiClientProvider))
            .children(me.id, size: 200, withArchived: true); // PROD-191: a retired shop's past sales stay readable
        _pickables = [
          if (me.type == EntityType.AGENT1) (_allKey, allLabel),
          (me.id, '$selfLabel · ${me.meta.name}'),
          ...children.items.map((e) => (e.id, e.archived ? '${e.label} · $archivedLabel' : e.label)),
        ];
      } catch (_) {}
    }
    try {
      final defs = await DefinitionRepository(ref.read(apiClientProvider)).readAll();
      _artBySku = {
        for (final d in defs)
          if (d.sku.isNotEmpty && d.imageUrl.isNotEmpty) d.sku: d.imageUrl,
      };
      // PROD-103: the categories' order alone still applies when the company list cannot be read.
      _order = CatalogOrder.from(definitions: defs);
      try {
        final companies = await CompanyRepository(ref.read(apiClientProvider)).readAll();
        _order = CatalogOrder.from(companies: companies, definitions: defs);
      } catch (_) {}
    } catch (_) {
      // Non-fatal — the grid falls back to a neutral placeholder tile, A→Z.
    }
    if (mounted) setState(() => _booting = false);
  }

  // B-097: the two paged feeds accumulate across pages. The report widgets still
  // take a plain List, so the accumulator IS the future's value and Load-more just
  // republishes it.
  final Map<String, List<dynamic>> _acc = {};
  final Map<String, int> _accPage = {};
  final Map<String, bool> _accMore = {};
  String? _loadingMoreFor;

  /// True when the user cleared the range. B-097: this is now sent EXPLICITLY as
  /// `allDates` — omitting from/to silently meant "last 30 days" on the server
  /// while the bar said "All dates".
  bool get _allDates => _from == null || _to == null;

  /// B-103: the stock report's governorate filter used to live INSIDE its body
  /// while the date range sat in the toolbar — two filters, two places. Hoisted
  /// so both sit in one filter row. '' = every governorate.
  String _stockGov = '';

  /// PROD-036: the uploaded-cards report narrowed to one company (Asiacell, Zain) and one
  /// governorate, so HQ can send each company its own figures. Null = all; '' in
  /// [_upGov] = the region-free cards. The table, its total, the comparison and the Excel
  /// file all follow both.
  String? _upCompany;
  String? _upGov;

  bool Function(UploadsRow) _uploadsFilter() {
    final company = _upCompany, gov = _upGov;
    return (r) => (company == null || r.companyName == company) && (gov == null || r.governorate == gov);
  }

  List<UploadsRow> _uploadsIn(dynamic data) =>
      rowsOf<UploadsRow>(data).where(_uploadsFilter()).toList();

  /// PROD-198 (the client, 31 Dec: «تحديد لفئة او شركة معينة»): the two sold-cards reports narrowed to one company, then to
  /// one of its cards. Everything follows, as for the uploads: the shops, the total, the comparison and the Excel file.
  String? _soldCompany;
  String? _soldCard;

  bool Function(SalesRow) _soldFilter() {
    final company = _soldCompany, card = _soldCard;
    return (r) => (company == null || r.companyName == company) && (card == null || r.category == card);
  }

  List<SalesRow> _salesIn(dynamic data) =>
      rowsOf<SalesRow>(data).where(_soldFilter()).toList();

  /// Counts the changes of account and dates, so an answer to an earlier question never lands under a later one.
  int _epoch = 0;

  void _invalidate() => setState(() {
        _epoch++;
        _cache.clear();
        _acc.clear();
        _accPage.clear();
        _accMore.clear();
        _prevCache.clear();
        _prevRows.clear();
      });

  // ── UX-40: change over time ────────────────────────────────────────────────
  //
  // The dated reports each present ONE bucket, so "did we sell more than last
  // week" could only be answered by exporting twice and subtracting in Excel.
  // The window is already on screen; shifting it back by its own length gives
  // the comparison for one extra request. Deliberately no series and no chart —
  // there is no chart package here, and a single honest delta answers the
  // question the owner actually asks.

  /// Previous-window totals, keyed by source + window + scope, so switching the
  /// date range or the target agent can never show one window's comparison under
  /// another window's total.
  final Map<String, Future<_PrevTotal>> _prevCache = {};
  final Map<String, Future<List<dynamic>>> _prevRows = {};

  /// Today in Baghdad: a report's day is a Baghdad day, on the server too.
  static DateTime get _today {
    final b = Formatters.baghdad(DateTime.now());
    return DateTime(b.year, b.month, b.day);
  }

  /// The window immediately before the selected one, of equal length. Null when
  /// the range has been cleared — "all dates" has no "before".
  (DateTime, DateTime)? get _previousWindow {
    final f = _from, t = _to;
    if (f == null || t == null) return null;
    // Inclusive span: 1 Jan → 30 Jan is 30 days, so the previous window is
    // 2 Dec → 31 Dec. Anchored on `from - 1 day` so the two never overlap.
    final span = t.difference(f).inDays;
    final prevTo = f.subtract(const Duration(days: 1));
    return (prevTo.subtract(Duration(days: span)), prevTo);
  }

  /// The headline figure for [key] as a NUMBER. `_exportTotal` returns the same
  /// quantity already formatted; this is the one the arithmetic runs on.
  num? _headlineValue(String key, dynamic data) => switch (key) {
        'transfers' => (rowsOf<TransferRow>(data))
            .fold<num>(0, (a, r) => a + r.amount),
        'sold' || 'totalSold' => _salesIn(data)
            .fold<int>(0, (a, r) => a + r.count),
        'uploaded' => _uploadsIn(data)
            .fold<int>(0, (a, r) => a + r.count),
        _ => null,
      };

  /// The same total over [_previousWindow].
  ///
  /// Sales and uploads come back whole, so their previous total is exact.
  /// Transfers are paged: this reads page 0 only and reports `partial` when more
  /// exist rather than walking up to 200 pages behind the user's back — and a
  /// partial previous total is refused, not shown.
  Future<_PrevTotal> _previousTotal(String key) {
    final win = _previousWindow;
    if (win == null) return Future.value(const _PrevTotal.unavailable());
    final src = _sourceKey(key);
    final id = _effectiveId;
    final direct = _direct;
    final from = _ymd(win.$1), to = _ymd(win.$2);
    // PROD-036 and PROD-198: the comparison follows the filters too. The rows of the previous window are read once and
    // counted again for each choice.
    final scope = '$src|$id|$direct|$from|$to';
    final narrow = switch (src) {
      'uploaded' => '|${_upCompany ?? '*'}|${_upGov ?? '*'}',
      'sales' => '|${_soldCompany ?? '*'}|${_soldCard ?? '*'}',
      _ => '',
    };
    final sold = _soldFilter(), uploaded = _uploadsFilter();
    return _prevCache.putIfAbsent('$scope$narrow', () async {
      switch (src) {
        case 'sales':
          final rows = await (_prevRows[scope] ??=
              _repo.sales(rootId: id, from: from, to: to, direct: direct));
          return _PrevTotal(rowsOf<SalesRow>(rows).where(sold).fold<int>(0, (a, r) => a + r.count));
        case 'uploaded':
          final rows = await (_prevRows[scope] ??= _repo.uploads(rootId: id, from: from, to: to));
          return _PrevTotal(rowsOf<UploadsRow>(rows).where(uploaded).fold<int>(0, (a, r) => a + r.count));
        case 'transfers':
          final page = await _repo.transfers(
              rootId: id, from: from, to: to, direct: direct, page: 0, size: _pageSize);
          return _PrevTotal(
              page.items.fold<num>(0, (a, r) => a + r.amount),
              partial: page.hasMore);
        default:
          return const _PrevTotal.unavailable();
      }
    });
  }

  /// The comparison to hang on [key]'s total strip, or null when the report has
  /// no single total or the range has been cleared.
  _DeltaSpec? _deltaFor(String key, dynamic data, _RS s, {required bool partial}) {
    if (!_isDated(key)) return null;
    final win = _previousWindow;
    if (win == null) return null;
    final current = _headlineValue(key, data);
    if (current == null) return null;
    final money = key == 'transfers';
    return _DeltaSpec(
      current: current,
      previous: _previousTotal(key),
      previousRange: _rangeText(_ymd(win.$1), _ymd(win.$2)),
      days: win.$2.difference(win.$1).inDays + 1,
      runningDay: _ymd(_from) == _ymd(_to) && _ymd(_to) == _ymd(_today),
      currentPartial: partial,
      fmt: (v) => money ? Formatters.iqd(v.round()) : Formatters.money(v),
      s: s,
    );
  }

  static const _pageSize = 100;

  /// Loads the first [pages] pages of a paged feed into the accumulator and returns its rows.
  Future<List<dynamic>> _readPages(String src, int pages) async {
    final epoch = _epoch;
    final rows = <dynamic>[];
    var page = 0;
    var more = false;
    do {
      final p = await _fetchPage(src, page++);
      rows.addAll(_filterPage(src, p.items));
      more = p.hasMore;
    } while (more && page < pages);
    if (epoch == _epoch) {
      _acc[src] = rows;
      _accPage[src] = page - 1;
      _accMore[src] = more;
    }
    return List<dynamic>.of(rows);
  }

  Future<Paged<dynamic>> _fetchPage(String src, int page) {
    final id = _effectiveId;
    switch (src) {
      case 'posBalances':
        return _repo.balancesRoster(rootId: id, type: 'STORE', direct: _direct, page: page, size: _pageSize);
      case 'agentBalances':
        // Agents alone: asked for everybody, the shops came along page after page and were thrown away here.
        return _repo.balancesRoster(rootId: id, type: 'AGENT1,AGENT2', direct: _direct, page: page, size: _pageSize);
      default:
        return _repo.transfers(
            rootId: id,
            from: _ymd(_from),
            to: _ymd(_to),
            allDates: _allDates,
            direct: _direct,
            page: page,
            size: _pageSize);
    }
  }

  /// Agent-balance rows are filtered client-side, so filter each page as it lands
  /// rather than the page-0 slice only.
  List<dynamic> _filterPage(String src, List<dynamic> items) => src == 'agentBalances'
      ? items.where((r) => r.tier == 'AGENT1' || r.tier == 'AGENT2').toList()
      : items;

  Future<void> _loadMore(String src) async {
    if (_loadingMoreFor != null || !(_accMore[src] ?? false)) return;
    final epoch = _epoch;
    setState(() => _loadingMoreFor = src);
    try {
      final next = await _fetchPage(src, (_accPage[src] ?? 0) + 1);
      if (!mounted) return;
      setState(() {
        _loadingMoreFor = null;
        if (epoch != _epoch) return;
        _acc[src] = [...?_acc[src], ..._filterPage(src, next.items)];
        _accPage[src] = (_accPage[src] ?? 0) + 1;
        _accMore[src] = next.hasMore;
        // Synchronous: an ordinary future shows the spinner for one frame, and the list then starts again at its top.
        _cache[src] = SynchronousFuture<dynamic>(List<dynamic>.from(_acc[src]!));
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loadingMoreFor = null);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(e, context))));
      }
    }
  }

  /// Pages a feed to EXHAUSTION for export. A sheet that silently stops at page 0
  /// while looking complete is worse than no sheet — so this walks every page, and
  /// the hard cap exists only so a runaway cannot hang the app. [onCapped] fires if
  /// the cap is ever reached, and the caller warns instead of pretending.
  /// [onProgress] reports the running row count so the Export button can say how
  /// far it has got (UX-81) — 200 silent round-trips is what made users re-tap.
  Future<List<dynamic>> _fetchAllPages(String src,
      {required void Function() onCapped, void Function(int)? onProgress}) async {
    const maxPages = 200; // 20k rows at _pageSize
    final out = <dynamic>[];
    for (var p = 0; p < maxPages; p++) {
      final res = await _fetchPage(src, p);
      out.addAll(_filterPage(src, res.items));
      onProgress?.call(out.length);
      if (!res.hasMore) return out;
    }
    onCapped();
    return out;
  }

  Future<dynamic> _futureFor(String tab) {
    final src = _sourceKey(tab);
    return _cache.putIfAbsent(src, () => _load(src));
  }

  /// One report's numbers from the server; [pages] = how many pages of a paged one.
  Future<dynamic> _load(String src, {int pages = 1}) async {
    if (_opensOnHolder(src) && !_holderSought) {
      final stock = await _seekHolder();
      if (src == 'stock') return stock;
    }
    final id = _idFor(src);
    switch (src) {
      case 'prices':
      case 'detailed':
        return _repo.priceCatalog(entityId: id);
      case 'stock':
        return _repo.stockSummary(entityId: id);
      case 'posBalances':
      case 'agentBalances':
      case 'transfers':
        return _readPages(src, pages);
      case 'sales':
        return _repo.sales(
            rootId: id, from: _ymd(_from), to: _ymd(_to), allDates: _allDates, direct: _direct);
      case 'uploaded':
        return _repo.uploads(
            rootId: id, from: _ymd(_from), to: _ymd(_to), allDates: _allDates);
      default:
        return null;
    }
  }

  /// PROD-127 (the client, 18 Dec: «بس يحدّث لي المعلومات … ما يغيّر لي أي شي، يبقى هنا»): reads the open report's numbers
  /// again and leaves the rest alone: the account, the tab, the filters and the place on the page. The old numbers
  /// stay until the new ones are there.
  String? _refreshing;

  Future<void> _refresh(String key) async {
    final src = _sourceKey(key);
    if (_refreshing != null) return;
    final epoch = _epoch;
    setState(() => _refreshing = src);
    Object? failed;
    dynamic fresh;
    try {
      fresh = await _load(src, pages: (_accPage[src] ?? 0) + 1);
    } catch (e) {
      failed = e;
    }
    if (!mounted) return;
    setState(() {
      _refreshing = null;
      if (failed == null && epoch == _epoch) _cache[src] = SynchronousFuture<dynamic>(fresh);
    });
    if (failed != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(failed, context))));
    }
  }

  /// Filename-safe fragment. Arabic entity names would survive most filesystems but
  /// not every browser download path, so non-ASCII is dropped rather than mangled —
  /// the sheet's own provenance block carries the full name either way.
  String _slug(String v) {
    final ascii = v.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    return ascii.length > 24 ? ascii.substring(0, 24) : ascii;
  }

  String? _ymd(DateTime? d) => d == null ? null : '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 1),
      initialDateRange: (_from != null && _to != null) ? DateTimeRange(start: _from!, end: _to!) : null,
    );
    if (range != null) _setPeriod(range.start, range.end);
  }

  void _setPeriod(DateTime? from, DateTime? to) {
    _from = from;
    _to = to;
    _invalidate();
  }

  /// PROD-198: the periods one press away.
  List<(String, DateTime, DateTime)> _periods(_RS s) {
    final t = _today;
    DateTime back(int days) => DateTime(t.year, t.month, t.day - days);
    return [
      (s.today, t, t),
      (s.yesterday, back(1), back(1)),
      (s.lastDays(7), back(6), t),
      (s.lastDays(30), back(29), t),
    ];
  }

  List<Widget> _periodChips(_RS s) {
    final cs = Theme.of(context).colorScheme;
    return [
      for (final (label, from, to) in _periods(s))
        Padding(
          padding: const EdgeInsetsDirectional.only(end: IntesharSpacing.sm),
          child: Builder(builder: (context) {
            final on = _ymd(_from) == _ymd(from) && _ymd(_to) == _ymd(to);
            return ChoiceChip(
              label: Text(label),
              selected: on,
              showCheckmark: false,
              onSelected: (_) => _setPeriod(from, to),
              labelStyle: IntesharType.sans(12, color: on ? cs.onSurface : cs.onSurfaceVariant, w: FontWeight.w700),
            );
          }),
        ),
    ];
  }

  /// UX-81: the report key whose export is in flight, or null.
  ///
  /// `_export` sets no busy state at all, and for a paged feed it fires up to 200
  /// sequential requests. The button stayed enabled and its label never changed,
  /// so an operator with nothing to look at re-tapped and launched a SECOND full
  /// walk of the same feed alongside the first.
  String? _exporting;

  /// Rows pulled so far by the in-flight export — the button counts up, which is
  /// the only honest way to show progress over an unknown number of pages.
  int _exportedRows = 0;

  Future<void> _export(String key, _RS s) async {
    if (_exporting != null) return; // re-entrancy guard, not just a disabled button
    final loc = Localizations.localeOf(context).languageCode;
    final messenger = ScaffoldMessenger.of(context);
    final src = _sourceKey(key);
    final isPaged = src == 'posBalances' || src == 'agentBalances' || src == 'transfers';
    dynamic data;
    var capped = false;
    setState(() {
      _exporting = key;
      _exportedRows = 0;
    });
    try {
      // B-097: a paged report must export EVERY page. Exporting only what happens to
      // be on screen produces a sheet that looks complete and silently isn't — which
      // on an audit trail is worse than not exporting at all.
      data = isPaged
          ? await _fetchAllPages(src,
              onCapped: () => capped = true,
              onProgress: (n) {
                if (mounted) setState(() => _exportedRows = n);
              })
          : await _futureFor(key); // resolves instantly from the cache once loaded
    } catch (e) {
      if (mounted) {
        setState(() => _exporting = null);
        messenger.showSnackBar(SnackBar(content: Text(friendlyError(e, context))));
      }
      return;
    }
    final built = _exportRows(key, data, s, loc);
    if (!mounted) return;
    if (built == null || built.rows.isEmpty) {
      setState(() => _exporting = null);
      messenger.showSnackBar(SnackBar(content: Text(s.nothingToExport)));
      return;
    }
    // B-098: stamp WHAT this sheet is. Without it, January's sales and February's
    // download as the same `sold_cards.xlsx` with nothing inside telling them apart.
    final rangeLabel = _isDated(key)
        ? (_allDates ? s.allDates : _rangeText(_ymd(_from), _ymd(_to)))
        : '—';
    final about = _agentLabelFor(src);
    final scope = about.isEmpty ? s.self : about;
    await _save(
      built,
      s,
      scope: scope,
      range: _isDated(key) ? (_allDates ? 'all' : _rangeText(_ymd(_from), _ymd(_to)).replaceFirst(' → ', '_')) : '',
      capped: capped,
      about: [
        (s.title, _tabsFor(s).firstWhere((t) => t.key == key).label),
        (s.viewFor, scope),
        (s.pickRange, rangeLabel),
        if (_sourceKey(key) == 'sales' && _soldCompany != null) (s.company, _soldCompany!),
        if (_sourceKey(key) == 'sales' && _soldCard != null) (s.category, _soldCard!),
      ],
      // B-100: whoever opens the sheet sees the same headline figure the
      // screen showed, without re-summing a column to check.
      total: _exportTotal(key, data, s),
    );
  }

  /// PROD-205: one file with every card's price for each agent under [_agentsOf].
  static const _agentPrices = 'agentPrices';
  Future<void> _exportAgentPrices(_RS s) async {
    final of = _agentsOf;
    if (_exporting != null || of == null) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _exporting = _agentPrices;
      _exportedRows = 0;
    });
    try {
      final sheet = await _repo.agentPrices(of);
      if (!mounted) return;
      if (sheet.cards.isEmpty) {
        setState(() => _exporting = null);
        messenger.showSnackBar(SnackBar(content: Text(s.nothingToExport)));
        return;
      }
      final account = sheet.accounts.isEmpty ? '' : sheet.accounts.first.name;
      await _save(
        _Export(
          // HQ's own price is the one on the card, the report's «Base».
          [s.company, s.category, for (final a in sheet.accounts) _isHq && a.id == _me?.id ? s.base : a.name],
          sheet.lines(_order, noCompany: s.uncategorized, hidden: s.hiddenCard, noPrice: s.noPrice),
          'prices-all-agents',
        ),
        s,
        scope: account,
        about: [(s.title, s.exportAllAgents), (s.viewFor, account), (s.price, s.priceMeaning)],
        plainNumbers: true,
        widths: const [18, 28, 18],
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _exporting = null);
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e, context))));
    }
  }

  /// Saves [built] as a file whose name and first lines say what it is ([about], then when it was made), and tells the
  /// person how it went. Ends [_exporting].
  Future<void> _save(
    _Export built,
    _RS s, {
    required String scope,
    required List<(String, String)> about,
    String range = '',
    (String, String)? total,
    bool capped = false,
    bool plainNumbers = false,
    List<double> widths = const [],
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final now = DateTime.now();
    final time = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final stamp = '${_ymd(now)}_${time.replaceFirst(':', '')}';
    final fileName = [built.file, _slug(scope), range, stamp].where((p) => p.isNotEmpty).join('-');

    try {
      final path = await exportRowsToXlsx(
          fileName: fileName,
          sheetName: built.file,
          headers: built.headers,
          rows: built.rows,
          plainNumbers: plainNumbers,
          widths: widths,
          provenance: [
            ...about,
            (s.generatedAt, '${_ymd(now)} $time'),
            ?total,
            if (capped) (s.export, s.exportTruncated),
          ]);
      if (mounted) {
        // UX-81: a null path is the save dialog being CANCELLED (or nothing
        // written). Saying nothing at all left that indistinguishable from a
        // failed export — and from a hung one.
        messenger.showSnackBar(SnackBar(
            content: Text(path == null
                ? s.exportCancelled
                // Never let a capped export pass as a complete one.
                : (capped ? s.exportTruncated : s.exported))));
      }
    } catch (e) {
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(friendlyError(e, context))));
    } finally {
      if (mounted) setState(() => _exporting = null);
    }
  }

  /// The label of the tab [key] belongs to. UX-34: the balances roster and its
  /// XLSX are shared by two tabs, so the identity column has to be named after
  /// the tab in view rather than hardcoded to "POS balances".
  String _labelFor(String key, _RS s) {
    for (final t in _tabsFor(s)) {
      if (t.key == key) return t.label;
    }
    return '';
  }

  /// The headline total for [key], mirroring the on-screen _TotalStrip. Null for
  /// reports that have no single meaningful total (prices, stock rosters).
  (String, String)? _exportTotal(String key, dynamic data, _RS s) {
    switch (key) {
      case 'detailed':
        final c = data as PricingCatalog?;
        return c == null ? null : (s.grandTotal, Formatters.iqd(c.inventoryWorth.round()));
      case 'transfers':
        final rows = rowsOf<TransferRow>(data);
        return (s.totalMoved, Formatters.iqd(rows.fold<num>(0, (a, r) => a + r.amount).round()));
      case 'sold':
      case 'totalSold':
        final rows = _salesIn(data);
        return (s.totalSoldCards, Formatters.money(rows.fold<int>(0, (a, r) => a + r.count)));
      case 'uploaded':
        final rows = _uploadsIn(data);
        return (s.totalUploaded, Formatters.money(rows.fold<int>(0, (a, r) => a + r.count)));
      default:
        return null;
    }
  }

  /// The file says which company or card it holds (its Latin letters; the sheet's head carries the whole name).
  String _soldFile(String name) {
    final tag = _slug(_soldCard ?? _soldCompany ?? '');
    return tag.isEmpty ? name : '$name-$tag';
  }

  /// PROD-103: the catalogue rows in HQ's order — the same order the screen shows.
  List<CategoryPriceRow> _ordered(PricingCatalog c) => orderPriceRows(c.rows, _order);

  /// Flattens the active tab's loaded data into (headers, rows, filename) for XLSX.
  ///
  /// UX-42: money and counts go in as `num`, never as pre-grouped text — a text
  /// column is why nothing summed in Excel.
  /// UX-43: the sheet follows the screen's FILTERS — the stock sheet ignoring the
  /// on-screen governorate was the real defect. It does not follow the screen's
  /// columns: identity noise the operator cannot preview (`address`,
  /// `operatorPhone`) is dropped, but quantities stay, because an export is for
  /// arithmetic and a missing column breaks a formula silently.
  _Export? _exportRows(String key, dynamic data, _RS s, String loc) {
    String gov(String g) => g.isEmpty ? s.untagged : governorateLabel(g, loc);

    List<(String, num, num?, num)> priceGovs(CategoryPriceRow r) {
      final has = r.governorates.length > 1 ||
          (r.governorates.length == 1 && r.governorates.first.governorate.isNotEmpty);
      if (!has) return [('', r.officialPrice, r.agentPrice, r.effectivePrice)];
      return [for (final g in r.governorates) (g.governorate, g.officialPrice, g.agentPrice, g.effectivePrice)];
    }

    List<(String, int, num, num)> detailGovs(CategoryPriceRow r) {
      final has = r.governorates.length > 1 ||
          (r.governorates.length == 1 && r.governorates.first.governorate.isNotEmpty);
      if (!has) return [('', r.available, r.effectivePrice, r.lineValue)];
      return [for (final g in r.governorates) (g.governorate, g.available, g.effectivePrice, g.lineValue)];
    }

    switch (key) {
      case 'prices':
        final c = data as PricingCatalog?;
        if (c == null) return null;
        final agent = _agentLabelFor('prices');
        final rows = <List<XlsxCell>>[
          for (final r in _ordered(c))
            for (final g in priceGovs(r))
              // An unset agent price stays BLANK rather than 0 — a zero would
              // both look like a real price and drag any average down.
              [agent, r.companyName, r.name, gov(g.$1), g.$2, g.$3 ?? '', g.$4],
        ];
        return _Export([s.agentLabel, s.company, s.category, s.governorate, s.base, s.agent, s.effective], rows, 'prices');
      case 'stock':
        final list = rowsOf<SkuSummary>(data);
        // UX-43: the SAME projection the grid renders, governorate filter included.
        final rows = <List<XlsxCell>>[
          for (final l in stockExportLines(list, _stockGov, order: _order))
            [l.name, gov(l.governorate), l.available, l.total, l.used],
        ];
        return _Export([s.category, s.governorate, s.available, s.total, s.used], rows, 'stock');
      case 'detailed':
        final c = data as PricingCatalog?;
        if (c == null) return null;
        final rows = <List<XlsxCell>>[
          for (final r in _ordered(c))
            for (final g in detailGovs(r)) [r.name, gov(g.$1), g.$2, g.$3, g.$4],
        ];
        rows.add([s.grandTotal, '', '', '', c.inventoryWorth]);
        return _Export([s.category, s.governorate, s.available, s.effective, s.value], rows, 'detailed');
      case 'posBalances':
      case 'agentBalances':
        final list = rowsOf<BalanceRosterRow>(data);
        // UX-34: name the identity column after the TAB, and carry the tier —
        // without it an AGENT1 and an AGENT2 row are identical in the sheet too.
        final rows = <List<XlsxCell>>[
          for (final r in list)
            [s.accountName(r), _tierLabel(r.tier, s), r.ownerName, r.userPhone, gov(r.governorate),
              r.mainAgentName, r.subAgentName, r.available, r.ordersSpent, r.storeCount,
              r.grantsOut, r.received ?? ''],
        ];
        // Spent and POS points stay in the SHEET even though the table has no
        // room for them. A screen is for attention and an export is for
        // arithmetic: an extra column costs a reader nothing, while removing one
        // silently breaks whatever formula downstream already points at it — and
        // "spent" beside "balance" is the pair reconciliation is actually done on.
        // UX-35: `givenOut` is APPENDED, not slotted in beside the other money —
        // an existing column's position is load-bearing for whatever formula
        // downstream already points at this sheet. PROD-198: so is `received`.
        return _Export(
            [_labelFor(key, s), s.tier, s.owner, s.phone, s.governorate, s.mainAgent,
              s.subAgent, s.balance, s.spent, s.posPoints, s.givenOut, s.received],
            rows, key);
      case 'transfers':
        final list = rowsOf<TransferRow>(data);
        final rows = <List<XlsxCell>>[
          for (final r in list)
            [r.date, r.time, r.sourceName, r.destName, r.amount, r.balanceAfter,
              r.destOwnerName, r.destPhone, gov(r.destGovernorate), r.mainAgentName, r.subAgentName],
        ];
        return _Export(
            [s.date, s.time, s.source, s.destination, s.transferAmount, s.balanceAfter, s.owner, s.phone, s.governorate, s.mainAgent, s.subAgent],
            rows, 'transfers');
      case 'sold':
        final list = _salesIn(data);
        final rows = <List<XlsxCell>>[
          for (final r in list)
            [r.storeName, r.ownerName, r.userPhone, gov(r.governorate), r.companyName, r.category,
              r.mainAgentName, r.subAgentName, r.count],
        ];
        return _Export(
            [s.store, s.owner, s.phone, s.governorate, s.company, s.category, s.mainAgent, s.subAgent, s.cards],
            rows, _soldFile('sold_cards'));
      case 'totalSold':
        final list = _salesIn(data);
        final totals = <String, int>{};
        final meta = <String, SalesRow>{};
        for (final r in list) {
          final k = '${r.mainAgentName}|${r.subAgentName}|${r.governorate}|${r.companyName}|${r.category}';
          totals[k] = (totals[k] ?? 0) + r.count;
          meta.putIfAbsent(k, () => r);
        }
        final rows = <List<XlsxCell>>[
          for (final k in totals.keys)
            [meta[k]!.mainAgentName, meta[k]!.subAgentName, gov(meta[k]!.governorate),
              meta[k]!.companyName, meta[k]!.category, totals[k] ?? 0],
        ];
        return _Export([s.mainAgent, s.subAgent, s.governorate, s.company, s.category, s.cards], rows, _soldFile('total_sold'));
      case 'uploaded':
        final sheet = uploadsSheet(
          _uploadsIn(data),
          date: s.uploadDate,
          time: s.uploadTime,
          mainAgent: s.mainAgent,
          governorate: s.governorate,
          company: s.company,
          category: s.category,
          cards: s.cards,
          gov: gov,
        );
        final tag = _slug(_upCompany ?? '');
        return _Export(sheet.headers, sheet.rows, tag.isEmpty ? 'uploaded' : 'uploaded-$tag');
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _RS.of(context);
    final tabs = _tabsFor(s);
    if (tabs.isEmpty) {
      return EmptyState(message: s.p('None of the reports is open to your account.', 'لا يوجد تقرير مفتوح لحسابك.'));
    }
    if (_tab >= tabs.length) _tab = 0;
    final key = tabs[_tab].key;
    // UX-121: `.wide` (1600), not the prose cap (1280). Every tab on this page
    // is a table meant to be scanned down a column, and the prose cap was
    // throwing away ~320dp of a 1080p console — the width the dense tier needs.
    return MaxWidthBox.wide(
      child: Column(
        children: [
          PageHeader(
            eyebrow: s.eyebrow,
            title: s.title,
            subtitle: s.subtitle,
            // UX-105: the cross-link back to the other half of Oversight. HQ
            // only — `/hq/home` is the sole System Activity route, so offering
            // it to an agent would be a dead end. Deliberately one icon rather
            // than a card: this page already carries a picker, a family bar, a
            // tab row and a filter row before the first data row (B-103).
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              if (_isHq && ref.shows('hq.home'))
                IconButton(
                  icon: const Icon(Icons.bolt_outlined, size: 20),
                  tooltip: '${s.goActivity} — ${s.goActivityHint}',
                  onPressed: () => context.go('/hq/home'),
                ),
              // PROD-127: up here it stays in view however far the list is scrolled, on every report.
              Flexible(child: _refreshButton(s, key)),
            ]),
          ),
          if (_pickables.length > 1) _targetPicker(s, _sourceKey(key)),
          _familyBar(tabs, s),
          _tabBar(tabs),
          _filterBar(s, key),
          Expanded(child: _booting ? const Center(child: CircularProgressIndicator()) : _body(s, key)),
        ],
      ),
    );
  }

  Widget _refreshButton(_RS s, String key) {
    final busy = _refreshing != null;
    final icon = busy
        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
        : const Icon(Icons.refresh, size: 20);
    final onPressed = _booting || busy ? null : () => _refresh(key);
    if (MediaQuery.sizeOf(context).width < 600) {
      return IconButton.filledTonal(
          key: const Key('reports-refresh'), tooltip: s.refresh, onPressed: onPressed, icon: icon);
    }
    return FilledButton.tonalIcon(
      key: const Key('reports-refresh'),
      onPressed: onPressed,
      icon: icon,
      label: Text(s.refresh, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }

  Widget _targetPicker(_RS s, String src) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Row(children: [
        Text('${s.viewFor}: ', style: IntesharType.sans(14, color: cs.onSurfaceVariant)),
        const SizedBox(width: IntesharSpacing.sm),
        Expanded(
          child: DropdownButtonFormField<String>(
            initialValue: _splitsMe && _targetId == null ? _allKey : _idFor(src),
            isExpanded: true,
            decoration: const InputDecoration(isDense: true),
            items: [
              for (final (id, label) in _pickables)
                DropdownMenuItem(value: id, child: Text(label, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) {
              if (v == null) return;
              setState(() => _targetId = v == _allKey ? null : v);
              _invalidate();
            },
          ),
        ),
        // UX-29: the whole subtree, not just the level below. Listing every
        // descendant in a dropdown is what this picker was avoiding, so the
        // depth is reached by search instead — the same server-scoped picker
        // used by pricing and the POS network.
        const SizedBox(width: IntesharSpacing.xs),
        IconButton(
          icon: const Icon(Icons.manage_search),
          tooltip: s.searchAccounts,
          onPressed: _pickTargetBySearch,
        ),
      ]),
    );
  }

  /// UX-29: pick ANY account inside the caller's own subtree. `GET
  /// /api/entity/search` is scoped server-side (HQ global, everyone else their
  /// own subtree) and the report routes accept any self-or-descendant root, so
  /// this needs no new server surface. A hit that isn't already in the quick
  /// list is appended, so the dropdown can still name what it is showing.
  Future<void> _pickTargetBySearch() async {
    final picked = await showEntitySearchPicker(
      context,
      repository: EntityRepository(ref.read(apiClientProvider)),
      title: _RS.of(context).viewFor,
      withArchived: true,
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (!_pickables.any((p) => p.$1 == picked.id)) {
        _pickables = [..._pickables, (picked.id, picked.label)];
      }
      _targetId = picked.id;
    });
    _invalidate();
  }

  /// B-103: the family picker. Three segments instead of nine chips, so the tab
  /// row below it never exceeds ONE line — the flat Wrap took four.
  Widget _familyBar(List<_Tab> tabs, _RS s) {
    final present = [
      for (final f in _Family.values)
        if (tabs.any((t) => t.family == f)) f,
    ];
    if (present.length < 2) return const SizedBox.shrink();
    final current = tabs[_tab].family;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
      // UX-119: this is the page's primary navigation — the only way to reach
      // six of the nine reports — and `visualDensity: compact` took each
      // segment below the 48dp floor. It buys ~8dp of height and costs nothing
      // in lines: the bar's one-line guarantee comes from there being at most
      // three segments, not from the density.
      child: SegmentedButton<_Family>(
        showSelectedIcon: false,
        segments: [
          for (final f in present)
            ButtonSegment(value: f, label: Text(_familyLabel(f, s), maxLines: 1)),
        ],
        selected: {current},
        onSelectionChanged: (sel) {
          // Land on the family's first report rather than remembering a per-family
          // position — with 3 reports each, hunting beats recall.
          final first = tabs.indexWhere((t) => t.family == sel.first);
          if (first >= 0) setState(() => _tab = first);
        },
      ),
    );
  }

  /// Reports within the selected family only — at most three, so always one row.
  Widget _tabBar(List<_Tab> tabs) {
    final cs = Theme.of(context).colorScheme;
    final family = tabs[_tab].family;
    final inFamily = [
      for (var i = 0; i < tabs.length; i++)
        if (tabs[i].family == family) i,
    ];
    if (inFamily.length < 2) return const SizedBox(height: IntesharSpacing.xs);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      child: Wrap(
        spacing: IntesharSpacing.sm,
        runSpacing: 6,
        children: [
          for (final i in inFamily)
            ChoiceChip(
              label: Text(tabs[i].label),
              selected: _tab == i,
              onSelected: (_) => setState(() => _tab = i),
              labelStyle: IntesharType.sans(12,
                  color: _tab == i ? cs.onSurface : cs.onSurfaceVariant, w: FontWeight.w700),
            ),
        ],
      ),
    );
  }

  /// B-103: ONE filter row. The date range and the stock report's governorate used
  /// to live in different places (toolbar vs inside the body); export was an
  /// unlabelled icon whose tooltip never appears on a touch device.
  Widget _filterBar(_RS s, String key) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
      child: Column(children: [
        Row(children: [
          if (_isDated(key))
            Expanded(child: _dateBar(s))
          else if (key == 'stock')
            Expanded(child: _stockGovBar(s))
          else if (key == 'prices' && _agentsOf != null)
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: _exportButton(s, s.exportAllAgents,
                    key: const Key('export-all-agents'),
                    busy: _exporting == _agentPrices,
                    onPressed: () => _exportAgentPrices(s)),
              ),
            )
          else
            const Spacer(),
          const SizedBox(width: IntesharSpacing.sm),
          _exportButton(s, s.export,
              busy: _exporting != null && _exporting != _agentPrices, onPressed: () => _export(key, s)),
        ]),
        if (_isDated(key))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(top: IntesharSpacing.xs),
              child: Row(children: _periodChips(s)),
            ),
          ),
        if (key == 'uploaded') _uploadsFilterBar(s),
        if (_sourceKey(key) == 'sales') _soldFilterBar(s),
        // UX-43: say what the sheet will contain, the way the pricing screen does.
        // "Export" beside a filtered screen otherwise reads as "export everything",
        // and the two silently disagreeing is exactly what went wrong on stock.
        // Only when something actually narrows it — this bar is already the third
        // row of chrome on a 360dp phone (B-103).
        if (_exportScopeLabel(s, key) case final scope?)
          Padding(
            padding: const EdgeInsetsDirectional.only(top: IntesharSpacing.xs, bottom: 2),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                s.exportFollows(scope),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: IntesharType.sans(12, color: cs.onSurfaceVariant, w: IntesharWeight.semibold),
              ),
            ),
          ),
      ]),
    );
  }

  /// UX-81: while an export is walking the feed the button spins, counts the rows it has pulled, and refuses further taps —
  /// a second tap used to start a whole parallel pull of the same 200 pages.
  Widget _exportButton(_RS s, String label, {Key? key, required bool busy, required VoidCallback onPressed}) =>
      OutlinedButton.icon(
        key: key,
        icon: busy
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.download_outlined, size: 16),
        label: Text(
          !busy ? label : (_exportedRows > 0 ? s.exportingRows(_exportedRows) : s.exporting),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        onPressed: _booting || _exporting != null ? null : onPressed,
      );

  /// What the export for [key] will cover, or null when nothing narrows it and
  /// the sheet is simply the whole report.
  String? _exportScopeLabel(_RS s, String key) {
    final loc = Localizations.localeOf(context).languageCode;
    final src = _sourceKey(key);
    final about = _targetId != null || (_opensOnHolder(src) && _stockHolder != null) ? _agentLabelFor(src) : '';
    final parts = <String>[
      if (about.isNotEmpty) about,
      if (key == 'stock' && _stockGov.isNotEmpty) governorateLabel(_stockGov, loc),
      if (key == 'uploaded' && _upCompany != null) _upCompany!,
      if (key == 'uploaded' && _upGov != null)
        _upGov!.isEmpty ? s.untagged : governorateLabel(_upGov!, loc),
      if (src == 'sales' && _soldCompany != null) _soldCompany!,
      if (src == 'sales' && _soldCard != null) _soldCard!,
    ];
    // The dates alone don't need this line: they stand on their own button just above.
    if (parts.isEmpty) return null;
    if (_isDated(key)) parts.insert(0, _allDates ? s.allDates : _rangeText(_ymd(_from), _ymd(_to)));
    return parts.join(' · ');
  }

  /// Empty state for a DATED report — says which window returned nothing and
  /// offers to widen it, so "no sales in January" never reads as "no sales ever".
  Widget _emptyDated(_RS s) {
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: IntesharSpacing.xl),
      children: [
        const SizedBox(height: 72),
        Center(child: Icon(Icons.event_busy_outlined, size: 48, color: cs.onSurfaceVariant)),
        const SizedBox(height: IntesharSpacing.md),
        Center(
          child: Text(
            _allDates ? s.empty : s.emptyInRange,
            textAlign: TextAlign.center,
            style: IntesharType.sans(14, color: cs.onSurfaceVariant),
          ),
        ),
        if (!_allDates) ...[
          const SizedBox(height: IntesharSpacing.xs),
          Center(
            child: Text(_rangeText(_ymd(_from), _ymd(_to)),
                style: IntesharType.mono(12, color: cs.onSurfaceVariant)),
          ),
          const SizedBox(height: IntesharSpacing.lg),
          Center(
            child: Wrap(
              spacing: IntesharSpacing.sm,
              runSpacing: IntesharSpacing.sm,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.date_range, size: 16),
                  label: Text(s.pickRange),
                  onPressed: _pickRange,
                ),
                // The single most likely fix, one tap away.
                FilledButton.tonal(
                  onPressed: () => _setPeriod(null, null),
                  child: Text(s.searchAllDates),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _dateBar(_RS s) {
    final cs = Theme.of(context).colorScheme;
    final label = (_from != null && _to != null) ? _rangeText(_ymd(_from), _ymd(_to)) : s.allDates;
    final big = MediaQuery.textScalerOf(context).scale(14) / 14;
    // Sits inside _filterBar's Row now, so it carries no padding of its own.
    return LayoutBuilder(builder: (context, box) => Row(children: [
        // PROD-178: on a phone the two dates, × and «تصدير» are wider than the screen. The dates then stand one over the
        // other inside their own button: whole, and without one more row above the report (B-103).
        Flexible(
          child: OutlinedButton.icon(
            onPressed: _pickRange,
            icon: const Icon(Icons.date_range, size: 16),
            label: box.maxWidth < 320 * big
                ? FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(label.replaceFirst('→ ', '→\n'), textAlign: TextAlign.center),
                  )
                : Text(label),
          ),
        ),
        if (_from != null) ...[
          const SizedBox(width: IntesharSpacing.sm),
          IconButton(
            icon: Icon(Icons.clear, size: 18, color: cs.onSurfaceVariant),
            // UX-150: a bare × beside a date range could plausibly close, reset
            // or delete. Name the outcome, in the same words the button it
            // clears would then show.
            tooltip: s.allDates,
            // B-097: clearing now genuinely means every date — _allDates flows to
            // the API as an explicit flag. Use _invalidate so the paged accumulators
            // reset too; a stale _acc would show the old window's rows under the
            // new "All dates" label.
            onPressed: () => _setPeriod(null, null),
          ),
        ],
      ],
    ));
  }

  /// PROD-036: company + governorate filters for the uploaded-cards report. The options
  /// come from the loaded rows, so they only offer what the window actually holds.
  Widget _uploadsFilterBar(_RS s) {
    final loc = Localizations.localeOf(context).languageCode;
    return FutureBuilder<dynamic>(
      // Its own key: it takes the place of the sold cards' lists, and would start with their rows.
      key: const ValueKey('uploads-filter'),
      future: _futureFor('uploaded'), // not the cache: this bar is drawn before the rows below have asked for it
      builder: (context, snap) {
        final list = rowsOf<UploadsRow>(snap.data);
        final companies = <String>{
          for (final r in list)
            if (r.companyName.isNotEmpty) r.companyName,
          ?_upCompany,
        }.toList()
          ..sort();
        final govs = <String>{for (final r in list) r.governorate, ?_upGov}.toList()..sort();
        if (companies.isEmpty && govs.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: IntesharSpacing.xs),
          child: Row(children: [
            _pick(s.company, _upCompany, s.allCompanies, [for (final c in companies) (c, c)],
                (v) => setState(() => _upCompany = v)),
            const SizedBox(width: IntesharSpacing.sm),
            _pick(s.governorate, _upGov, s.allGovernorates,
                [for (final g in govs) (g, g.isEmpty ? s.untagged : governorateLabel(g, loc))],
                (v) => setState(() => _upGov = v)),
          ]),
        );
      },
    );
  }

  /// One narrowing list of the filter bars: [all] first, then the choices with their labels.
  Widget _pick(String label, String? value, String all, List<(String, String)> choices,
          ValueChanged<String?> onChanged) =>
      Expanded(
        child: Row(children: [
          Text('$label: ',
              style: IntesharType.sans(12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          Expanded(
            child: DropdownButtonFormField<String?>(
              initialValue: value,
              isExpanded: true,
              decoration: const InputDecoration(isDense: true),
              items: [
                DropdownMenuItem<String?>(value: null, child: Text(all, overflow: TextOverflow.ellipsis)),
                for (final (v, name) in choices)
                  DropdownMenuItem<String?>(value: v, child: Text(name, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: onChanged,
            ),
          ),
        ]),
      );

  /// PROD-198: company, then card, over the two sold-cards reports. Both lists hold only what the period sold, in HQ's
  /// order; the cards are the chosen company's.
  Widget _soldFilterBar(_RS s) => FutureBuilder<dynamic>(
        key: const ValueKey('sold-filter'),
        future: _futureFor('sold'),
        builder: (context, snap) {
          final rows = _order.sort(rowsOf<SalesRow>(snap.data), sku: (r) => r.sku, name: (r) => r.category);
          final companies = <String>{
            for (final r in rows)
              if (r.companyName.isNotEmpty) r.companyName,
            ?_soldCompany,
          };
          final cards = <String>{
            for (final r in rows)
              if (r.category.isNotEmpty && (_soldCompany == null || r.companyName == _soldCompany)) r.category,
            ?_soldCard,
          };
          if (companies.isEmpty && cards.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: IntesharSpacing.xs),
            child: Row(children: [
              _pick(s.company, _soldCompany, s.allCompanies, [for (final c in companies) (c, c)],
                  (v) => setState(() {
                        _soldCompany = v;
                        _soldCard = null; // a card of the company before would leave nothing
                      })),
              const SizedBox(width: IntesharSpacing.sm),
              _pick(s.category, _soldCard, s.allCards, [for (final c in cards) (c, c)],
                  (v) => setState(() => _soldCard = v)),
            ]),
          );
        },
      );

  /// Governorate filter for the stock report — the options come from the loaded
  /// summary, so it only offers regions that actually hold cards.
  Widget _stockGovBar(_RS s) {
    final cs = Theme.of(context).colorScheme;
    final loc = Localizations.localeOf(context).languageCode;
    final data = _futureFor('stock');
    return FutureBuilder<dynamic>(
      future: data,
      builder: (context, snap) {
        final list = rowsOf<SkuSummary>(snap.data);
        final govs = <String>{
          for (final sku in list)
            for (final g in sku.governorates) g.governorate,
        }.toList()
          ..sort();
        if (govs.isEmpty) return const SizedBox.shrink();
        return Row(children: [
          Text('${s.governorate}: ', style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: _stockGov,
              isExpanded: true,
              decoration: const InputDecoration(isDense: true),
              items: [
                DropdownMenuItem(value: '', child: Text(s.allGovernorates)),
                for (final g in govs)
                  DropdownMenuItem(
                    value: g,
                    child: Text(g.isEmpty ? s.untagged : governorateLabel(g, loc),
                        overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => setState(() => _stockGov = v ?? ''),
            ),
          ),
        ]);
      },
    );
  }

  Widget _body(_RS s, String key) {
    return FutureBuilder<dynamic>(
      future: _futureFor(key),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return ErrorState(error: snap.error!, onRetry: () => setState(() => _cache.remove(_sourceKey(key))));
        }
        final data = snap.data;
        // B-101: a dated report that comes back empty is USUALLY empty because of
        // the window, not because the agent has no data — and the generic
        // "Nothing to report yet" made those two indistinguishable. Name the range
        // that was searched and offer the fix.
        if (_isDated(key) &&
            (data is List && data.isEmpty || _sourceKey(key) == 'sales' && _salesIn(data).isEmpty)) {
          return _emptyDated(s);
        }
        // UX-33: a paged feed with more pages behind it means every figure folded
        // over the loaded rows is PARTIAL. The reports that show a headline total
        // say so instead of presenting page 1 as the whole story.
        final more = _accMore[_sourceKey(key)] ?? false;
        // UX-40: the "vs the previous equal period" line under the headline
        // total. Built here because the page owns both the window and the feed.
        final delta = _deltaFor(key, data, s, partial: more);
        final body = RefreshIndicator(
          onRefresh: () => _refresh(key),
          child: switch (key) {
            'prices' => _PricesReport(
                catalog: data as PricingCatalog, order: _order, s: s, agentLabel: _agentLabelFor('prices')),
            'stock' => _StockReport(
                summary: rowsOf<SkuSummary>(data),
                artBySku: _artBySku,
                gov: _stockGov,
                order: _order,
                s: s),
            'detailed' => _DetailedReport(catalog: data as PricingCatalog, order: _order, s: s),
            'transfers' => _TransfersReport(
                rows: rowsOf<TransferRow>(data),
                s: s,
                partial: more,
                // Headquarters gives balance and never gets any.
                account: _idFor('transfers') == _me?.id && _isHq ? null : _idFor('transfers'),
                accountName: _accountName('transfers'),
                delta: delta),
            'sold' => _SalesReport(rows: _salesIn(data), s: s, delta: delta),
            'totalSold' => _TotalSoldReport(rows: _salesIn(data), s: s, delta: delta),
            'uploaded' => _UploadsReport(
                rows: _uploadsIn(data), s: s, delta: delta),
            _ => _RosterReport(
                rows: rowsOf<BalanceRosterRow>(data),
                s: s,
                identityLabel: _labelFor(key, s),
                partial: more),
          },
        );
        // B-097: the paged feeds show the first page with a Load-more tail rather
        // than pulling the whole subtree/ledger up front. Export still walks every
        // page — see _fetchAllPages.
        if (!more) return body;
        return Column(children: [
          Expanded(child: body),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: IntesharSpacing.sm2),
            child: _loadingMoreFor == _sourceKey(key)
                ? const SizedBox(
                    width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                : OutlinedButton(
                    onPressed: () => _loadMore(_sourceKey(key)), child: Text(s.loadMore)),
          ),
        ]);
      },
    );
  }
}

// ── Shared report surface ────────────────────────────────────────────────────

/// One column of a report.
///
/// [primary] is the row's identity (bold, leads the narrow layout). [numeric]
/// right-aligns and sets tabular figures so columns of money line up. [trailing]
/// is the row's headline figure — it stays on the first line when narrow.
class _RCol {
  final String label;
  final int flex;
  final bool numeric;
  final bool primary;
  final bool trailing;
  const _RCol(this.label, {this.flex = 2, this.numeric = false, this.primary = false, this.trailing = false});
}

class _RCell {
  final String text;
  final Color? color;

  /// UX-39: the underlying figure. Sorting on the rendered text would put
  /// "9,000" after "80,000", and a `+` or a currency word ahead of both.
  final num? value;
  const _RCell(this.text, {this.color, this.value});
}

/// The report surface, replacing card-per-record (B-104).
///
/// Reports are tabular data. Rendered as full-width cards the content pinned to
/// one edge and 50–70% of every card was empty white space, with 6–8 stacked
/// label/value rows per record reading like a debug dump. So:
///
/// - **wide**: one header row, then hairline-separated data rows with aligned
///   columns — the width does the work and figures line up for scanning;
/// - **narrow**: two lines per record (identity + headline figure, then the
///   remaining values joined by `·`), no per-row card chrome.
///
/// One component so all five list reports look identical and improve together.
/// Scrollable report: [leading] (totals / search) then the surface.
class _ReportTable extends StatelessWidget {
  final List<_RCol> columns;
  final List<List<_RCell>> rows;
  final Widget? leading;
  final Widget? emptyRows;
  final _RS s;

  /// UX-39: more pages exist behind these rows, so any sort is over a prefix.
  final bool partial;

  const _ReportTable({
    required this.columns,
    required this.rows,
    required this.s,
    this.leading,
    this.emptyRows,
    this.partial = false,
  });

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 24),
        children: [
          ?leading,
          _ReportSurface(
              columns: columns, rows: rows, emptyRows: emptyRows, s: s, partial: partial),
        ],
      );
}

/// The bordered table itself — no scroll view of its own, so it can also be
/// embedded in a list that already scrolls (Prices groups one per company).
class _ReportSurface extends StatefulWidget {
  final List<_RCol> columns;
  final List<List<_RCell>> rows;
  final Widget? emptyRows;
  final _RS s;

  /// UX-39: these rows are a prefix of the report (more pages behind them), so a
  /// sorted "lowest balance" is the lowest of what has been LOADED.
  final bool partial;

  const _ReportSurface({
    required this.columns,
    required this.rows,
    required this.s,
    this.emptyRows,
    this.partial = false,
  });

  @override
  State<_ReportSurface> createState() => _ReportSurfaceState();
}

/// UX-39: nothing in the app could be sorted, so "who has the lowest balance" and
/// "who sold most" could not be asked at all. Sorting is client-side over the rows
/// in hand — which is exactly why it is labelled as partial when more pages exist.
class _ReportSurfaceState extends State<_ReportSurface> {
  int? _sortIndex;
  bool _desc = true;

  List<int> get _sortable => [
        for (var i = 0; i < widget.columns.length; i++)
          if (widget.columns[i].numeric) i,
      ];

  /// Tap cycles: descending (the useful default for money) → ascending → off.
  void _tapColumn(int i) => setState(() {
        if (_sortIndex != i) {
          _sortIndex = i;
          _desc = true;
        } else if (_desc) {
          _desc = false;
        } else {
          _sortIndex = null;
        }
      });

  List<List<_RCell>> get _rows {
    final i = _sortIndex;
    // Columns change with the data (the roster's tier column appears only on a
    // mixed roster), so a stale index must not sort by whatever now sits there.
    if (i == null || i >= widget.columns.length || !widget.columns[i].numeric) {
      return widget.rows;
    }
    // A row without a figure («—») stands last whichever way the column is sorted.
    int cmp(List<_RCell> a, List<_RCell> b) {
      final av = i < a.length ? a[i].value : null;
      final bv = i < b.length ? b[i].value : null;
      if (av != null && bv != null) return _desc ? bv.compareTo(av) : av.compareTo(bv);
      if (av != null) return -1;
      if (bv != null) return 1;
      return (i < a.length ? a[i].text : '').compareTo(i < b.length ? b[i].text : '');
    }

    return [...widget.rows]..sort(cmp);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rows = _rows;
    return LayoutBuilder(
      builder: (context, c) {
        // UX-121: three tiers, not two. The old single 720 threshold gave a
        // 1440dp browser the same finger-sized rows as a 760dp tablet.
        final density = TableDensity.forWidth(c.maxWidth);
        final wide = density.tabular;
        return Container(
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(IntesharRadii.lg),
            border: Border.all(color: cs.outlineVariant),
            boxShadow: IntesharShadows.elev1,
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              // A phone has no column header to tap, and every POS user is on one.
              if (!wide && _sortable.isNotEmpty && widget.rows.isNotEmpty) _narrowSortBar(cs),
              if (wide) _header(cs, density),
              // Sorting a partial feed answers "the lowest of the ones loaded",
              // which is a different question from the one being asked.
              if (_sortIndex != null && widget.partial) _partialSortNote(rows.length),
              if (rows.isEmpty && widget.emptyRows != null)
                widget.emptyRows!
              else
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0) Divider(height: 1, thickness: 1, color: cs.outlineVariant),
                  wide ? _wideRow(cs, rows[i], density) : _narrowRow(cs, rows[i]),
                ],
            ],
          ),
        );
      },
    );
  }

  Widget _partialSortNote(int n) {
    final warn = context.status.warn;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
          horizontal: IntesharSpacing.md, vertical: IntesharSpacing.sm),
      color: warn.withValues(alpha: 0.08),
      child: Row(children: [
        Icon(Icons.info_outline, size: 14, color: warn),
        const SizedBox(width: 6),
        Expanded(
          child: Text(widget.s.sortedOf(n),
              style: IntesharType.sans(12, color: warn, w: IntesharWeight.semibold)),
        ),
      ]),
    );
  }

  Widget _narrowSortBar(ColorScheme cs) {
    final i = _sortIndex;
    final label = i == null
        ? widget.s.sortBy
        : '${widget.s.sortBy}: ${widget.columns[i].label} ${_desc ? '↓' : '↑'}';
    return Container(
      width: double.infinity,
      padding: const EdgeInsetsDirectional.fromSTEB(6, 2, 6, 2),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: PopupMenuButton<int>(
          tooltip: widget.s.sortBy,
          position: PopupMenuPosition.under,
          // -1 = back to the order the server returned.
          onSelected: (v) => setState(() {
            if (v < 0) {
              _sortIndex = null;
            } else if (_sortIndex == v) {
              _desc = !_desc;
            } else {
              _sortIndex = v;
              _desc = true;
            }
          }),
          itemBuilder: (_) => [
            for (final c in _sortable)
              PopupMenuItem(
                value: c,
                child: Row(children: [
                  Icon(
                    _sortIndex == c
                        ? (_desc ? Icons.arrow_downward : Icons.arrow_upward)
                        : Icons.swap_vert,
                    size: 16,
                    color: cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: IntesharSpacing.sm),
                  Flexible(child: Text(widget.columns[c].label, overflow: TextOverflow.ellipsis)),
                ]),
              ),
            if (_sortIndex != null)
              PopupMenuItem(value: -1, child: Text(widget.s.sortNone)),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: IntesharSpacing.sm, vertical: IntesharSpacing.sm),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.swap_vert, size: 15, color: cs.onSurfaceVariant),
              const SizedBox(width: 6),
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IntesharType.sans(12,
                        color: cs.onSurfaceVariant, w: FontWeight.w700)),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  /// Horizontal inset of a header cell.
  ///
  /// It was 14 against the rows' [IntesharSpacing.md] — so every column label
  /// sat 2px off the cells it heads, which is exactly the misalignment a table
  /// exists to avoid. One value now.
  static const double _cellPadX = IntesharSpacing.md;

  Widget _header(ColorScheme cs, TableDensity density) => Container(
        padding: const EdgeInsets.symmetric(horizontal: _cellPadX),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
          border: Border(bottom: BorderSide(color: cs.outlineVariant)),
        ),
        child: Row(
          children: [
            for (var i = 0; i < widget.columns.length; i++)
              Expanded(
                flex: widget.columns[i].flex,
                child: _headerCell(cs, i, density),
              ),
          ],
        ),
      );

  /// A figure column is tappable to sort; everything else is a plain label.
  ///
  /// UX-119: the vertical padding used to live in [_header], outside the
  /// per-cell InkWell — so the sort control's actual hit area was the 15dp glyph
  /// line while the header looked 35dp tall. It lives here, on a floor the
  /// density tier sets: 44dp where a finger might land, 36 on a desktop table
  /// where the pointer is a mouse (UX-121).
  Widget _headerCell(ColorScheme cs, int i, TableDensity density) {
    final col = widget.columns[i];
    final text = Text(
      col.label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: col.numeric ? TextAlign.end : TextAlign.start,
      style: IntesharType.overline(
          color: _sortIndex == i ? context.tones.brandInk : cs.onSurfaceVariant),
    );
    if (!col.numeric) {
      return Container(
        constraints: BoxConstraints(minHeight: density.headerMinHeight),
        alignment: AlignmentDirectional.centerStart,
        child: text,
      );
    }
    // UX-150: an `unfold_more` arrow beside a column name is not self-describing
    // — nothing on this header says the column is tappable, or what tapping does.
    return Tooltip(
      message: '${widget.s.sortBy}: ${col.label}',
      child: InkWell(
        onTap: () => _tapColumn(i),
        child: Container(
          constraints: BoxConstraints(minHeight: density.headerMinHeight),
          alignment: AlignmentDirectional.centerEnd,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Flexible(child: text),
              const SizedBox(width: 2),
              Icon(
                _sortIndex == i
                    ? (_desc ? Icons.arrow_downward : Icons.arrow_upward)
                    : Icons.unfold_more,
                size: 13,
                color: _sortIndex == i ? context.tones.brandInk : cs.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _wideRow(ColorScheme cs, List<_RCell> cells, TableDensity density) => _HoverRow(
        // UX-121: a dense eight-column row 1500dp wide is a long way to track a
        // value back to the name that owns it. The tint is a READING aid, so it
        // deliberately leaves the cursor alone — these rows are not tappable and
        // a `click` cursor would promise an action that does not exist.
        padding: EdgeInsets.symmetric(
            horizontal: _cellPadX, vertical: density.rowPadY),
        child: Row(
          children: [
            for (var i = 0; i < widget.columns.length; i++)
              Expanded(
                flex: widget.columns[i].flex,
                child: _cellText(
                    cs, widget.columns[i], i < cells.length ? cells[i] : const _RCell('')),
              ),
          ],
        ),
      );

  Widget _cellText(ColorScheme cs, _RCol col, _RCell cell) {
    final style = col.numeric
        ? IntesharType.mono(12,
            color: cell.color ?? (col.primary || col.trailing ? cs.onSurface : cs.onSurfaceVariant),
            w: col.trailing ? FontWeight.w800 : FontWeight.w600)
        : IntesharType.sans(14,
            color: cell.color ?? (col.primary ? cs.onSurface : cs.onSurfaceVariant),
            w: col.primary ? FontWeight.w700 : IntesharWeight.regular);
    // Figures shrink rather than clip — a truncated amount is a lie (B-095/B-099).
    final text = Text(cell.text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: col.numeric ? TextAlign.end : TextAlign.start,
        style: style);
    return col.numeric
        ? FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerEnd, child: text)
        : text;
  }

  /// Identity + headline figure on line 1; everything else muted on line 2.
  ///
  /// UX-41: the meta line used to join every remaining cell with `·` and NO
  /// labels, so an unlabelled `balanceAfter` sat between a governorate and an
  /// owner name while a second, equally unlabelled money figure led the row —
  /// two amounts on one row and no way to tell which was which. Figures now carry
  /// their column name (names and places still speak for themselves), and the
  /// headline figure is captioned with its own.
  Widget _narrowRow(ColorScheme cs, List<_RCell> cells) {
    final columns = widget.columns;
    String? at(bool Function(_RCol) test) {
      for (var i = 0; i < columns.length && i < cells.length; i++) {
        if (test(columns[i]) && cells[i].text.trim().isNotEmpty) return cells[i].text;
      }
      return null;
    }

    final title = at((c) => c.primary) ?? '';
    final trailing = at((c) => c.trailing);
    Color? trailingColor;
    String trailingLabel = '';
    for (var i = 0; i < columns.length && i < cells.length; i++) {
      if (columns[i].trailing) {
        trailingColor = cells[i].color;
        trailingLabel = columns[i].label;
      }
    }
    final meta = <String>[
      for (var i = 0; i < columns.length && i < cells.length; i++)
        if (!columns[i].primary && !columns[i].trailing && cells[i].text.trim().isNotEmpty)
          columns[i].numeric ? '${columns[i].label}: ${cells[i].text}' : cells[i].text,
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: IntesharSpacing.md, vertical: IntesharSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
              ),
              if (trailing != null) ...[
                const SizedBox(width: IntesharSpacing.sm2),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 150),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (trailingLabel.isNotEmpty)
                        Text(trailingLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: IntesharType.overline(color: cs.onSurfaceVariant)),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerEnd,
                        child: Text(trailing,
                            maxLines: 1,
                            style: IntesharType.mono(14,
                                color: trailingColor ?? cs.onSurface, w: FontWeight.w800)),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          if (meta.isNotEmpty) ...[
            const SizedBox(height: IntesharSpacing.xs),
            Text(meta.join('  ·  '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
          ],
        ],
      ),
    );
  }
}

/// A table row that tints under the pointer (UX-121).
///
/// [MouseRegion] only ever fires for a real pointer, so a POS handheld and a
/// phone are untouched by this — it costs them one extra widget and no paint.
class _HoverRow extends StatefulWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const _HoverRow({required this.child, required this.padding});

  @override
  State<_HoverRow> createState() => _HoverRowState();
}

class _HoverRowState extends State<_HoverRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Container(
        // The same recessed tone the header uses, at half its strength: enough
        // to follow a row across, not enough to read as a selection.
        color: _hovered
            ? cs.surfaceContainerHighest.withValues(alpha: 0.25)
            : Colors.transparent,
        padding: widget.padding,
        child: widget.child,
      ),
    );
  }
}

// ── #1/#2 Balances roster ────────────────────────────────────────────────────

/// UX-34: the roster serves BOTH balance tabs, and `tier` is the only thing that
/// tells a Main Agent from a Sub Agent. Rendered whenever the roster is mixed.
String _tierLabel(String tier, _RS s) => switch (tier) {
      'INTESHAR' => s.hq,
      'AGENT1' => s.mainAgent,
      'AGENT2' => s.subAgent,
      'STORE' => s.store,
      _ => '',
    };

bool _mixedTiers(List<BalanceRosterRow> rows) =>
    rows.map((r) => r.tier).where((t) => t.isNotEmpty).toSet().length > 1;

class _RosterReport extends StatefulWidget {
  final List<BalanceRosterRow> rows;
  final _RS s;

  /// UX-34: the identity column is headed with the TAB's own label. Hardcoding
  /// "POS balances" put that header over a list of Main and Sub Agents.
  final String identityLabel;

  /// UX-33: more pages exist, so `rows` is a prefix of the roster — the search
  /// denominator counts what is LOADED, not what exists.
  final bool partial;
  const _RosterReport(
      {required this.rows, required this.s, this.identityLabel = '', this.partial = false});

  @override
  State<_RosterReport> createState() => _RosterReportState();
}

/// B-102: filters the rows ALREADY LOADED (name / owner / phone / governorate);
/// the Load-more tail keeps working, so a search that comes up empty on page 1
/// is a prompt to load more rather than a dead end.
class _RosterReportState extends State<_RosterReport> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final cs = Theme.of(context).colorScheme;
    if (widget.rows.isEmpty) return _empty(context, s);
    final loc = Localizations.localeOf(context).languageCode;
    final rows = widget.rows
        .where((r) => rosterMatches(r, _q, govLabel: (g) => governorateLabel(g, loc)))
        .toList();
    // Only worth a column when the list actually mixes tiers (the agent-balances
    // tab); a roster of nothing but shops would just repeat "Store" 200 times.
    final showTier = _mixedTiers(widget.rows);
    // UX-35: the two figures that make the balance mean something. Shown only
    // where they can be non-zero — a POS roster's `grantsOut` and `storeCount`
    // are structurally 0 (a shop grants nothing and hosts nothing), and three
    // columns of zeros would bury the ones that matter.
    final showGiven = widget.rows.any((r) => r.grantsOut != 0);
    final showReceived = widget.rows.any((r) => r.received != null);
    final showStores = widget.rows.any((r) => r.storeCount > 0);

    return _ReportTable(
      s: s,
      partial: widget.partial,
      leading: Padding(
        padding: const EdgeInsets.only(bottom: IntesharSpacing.sm2),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
            onChanged: (v) => setState(() => _q = v.trim()),
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 18),
              hintText: s.searchRoster,
              // UX-33: "12/100+" — the trailing + says the denominator is the rows
              // loaded so far, not the size of the roster.
              suffixText: _q.isEmpty
                  ? null
                  : '${rows.length}/${widget.rows.length}${widget.partial ? '+' : ''}',
            ),
          ),
          const SizedBox(height: 6),
          // UX-35: name the arithmetic once, above the table, rather than leaving
          // three money columns with no stated relationship to each other.
          Text(s.rosterComposition,
              style: IntesharType.sans(12, color: cs.onSurfaceVariant, w: IntesharWeight.semibold)),
        ]),
      ),
      columns: [
        _RCol(widget.identityLabel.isEmpty ? s.tabPosBalances : widget.identityLabel,
            flex: 4, primary: true),
        if (showTier) _RCol(s.tier, flex: 2),
        _RCol(s.owner, flex: 3),
        _RCol(s.phone, flex: 3),
        _RCol(s.governorate, flex: 2),
        _RCol(s.mainAgent, flex: 3),
        if (showStores) _RCol(s.posPoints, flex: 2, numeric: true),
        if (showReceived) _RCol(s.received, flex: 3, numeric: true),
        if (showGiven) _RCol(s.givenOut, flex: 3, numeric: true),
        // UX-24: "المصروف" reached the XLSX and was dropped from the table — so
        // "which of my shops is stuck?" (funded but not selling) could be asked
        // in Excel and nowhere on screen.
        _RCol(s.spent, flex: 3, numeric: true),
        _RCol(s.balance, flex: 3, numeric: true, trailing: true),
      ],
      rows: [
        for (final r in rows)
          [
            _RCell(s.accountName(r)),
            if (showTier) _RCell(_tierLabel(r.tier, s)),
            _RCell(r.ownerName),
            _RCell(r.userPhone),
            _RCell(r.governorate.isEmpty ? '' : governorateLabel(r.governorate, loc)),
            _RCell([r.mainAgentName, r.subAgentName].where((x) => x.isNotEmpty).join(' / ')),
            if (showStores) _RCell(Formatters.money(r.storeCount), value: r.storeCount),
            if (showReceived)
              _RCell(r.received == null ? '—' : Formatters.iqd(r.received!.round()), value: r.received),
            if (showGiven) _RCell(Formatters.iqd(r.grantsOut.round()), value: r.grantsOut),
            _RCell(Formatters.iqd(r.ordersSpent.round()), value: r.ordersSpent),
            // UX-24: an account at zero cannot buy a card — flag it rather than
            // leaving it as one more number in a column of numbers.
            _RCell(Formatters.iqd(r.available.round()),
                value: r.available,
                color: r.available <= 0 ? context.status.danger : null),
          ],
      ],
      emptyRows: Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: IntesharSpacing.lg),
        child: Center(
          child: Text(s.noMatchLoaded,
              textAlign: TextAlign.center,
              style: IntesharType.sans(14, color: cs.onSurfaceVariant)),
        ),
      ),
    );
  }
}

// ── #3 Transfers ─────────────────────────────────────────────────────────────
class _TransfersReport extends StatelessWidget {
  final List<TransferRow> rows;
  final _RS s;

  /// UX-33: the ledger is paged, so "Total moved" folds over the pages loaded so
  /// far — while the export walks every page and stamps the complete figure. The
  /// two legitimately disagree, so the screen must say which one it is showing.
  final bool partial;

  /// UX-40: change against the previous equal window, or null when the range is
  /// "all dates" (nothing to compare against).
  final _DeltaSpec? delta;

  /// PROD-198: whose report this is. «إجمالي المنقول» adds what an agent received to what it gave on, so its own two
  /// sums stand underneath. Null for headquarters.
  final String? account;
  final String accountName;
  const _TransfersReport(
      {required this.rows, required this.s, this.partial = false, this.delta, this.account, this.accountName = ''});

  num _sum(String? Function(TransferRow) who) =>
      rows.fold<num>(0, (a, r) => who(r) == account ? a + r.amount : a);

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return _empty(context, s);
    final loc = Localizations.localeOf(context).languageCode;
    final arrow = Directionality.of(context) == TextDirection.rtl ? '←' : '→';
    final moved = rows.fold<num>(0, (a, r) => a + r.amount);
    return _ReportTable(
      s: s,
      partial: partial,
      leading: _TotalStrip(
        label: s.totalMoved,
        value: Formatters.iqd(moved.round()),
        subLabel: s.tabTransfers,
        subValue: Formatters.money(rows.length),
        note: partial ? s.partialOf(rows.length) : null,
        // Never off a part of the transfers: half of what an agent received reads as a mistake.
        detail: account == null || partial
            ? null
            : s.receivedAndGiven(accountName, Formatters.iqd(_sum((r) => r.destId).round()),
                Formatters.iqd(_sum((r) => r.sourceId).round())),
        delta: delta,
      ),
      columns: [
        _RCol(s.date, flex: 3),
        _RCol('${s.source} $arrow ${s.destination}', flex: 5, primary: true),
        _RCol(s.owner, flex: 3),
        _RCol(s.governorate, flex: 2),
        _RCol(s.balanceAfter, flex: 3, numeric: true),
        _RCol(s.transferAmount, flex: 3, numeric: true, trailing: true),
      ],
      rows: [
        for (final r in rows)
          [
            _RCell('${r.date} · ${r.time}'),
            _RCell('${r.sourceName} $arrow ${r.destName}'),
            _RCell(r.destOwnerName),
            _RCell(r.destGovernorate.isEmpty ? '' : governorateLabel(r.destGovernorate, loc)),
            _RCell(Formatters.iqd(r.balanceAfter.round()), value: r.balanceAfter),
            _RCell('+${Formatters.iqd(r.amount.round())}',
                color: context.status.success, value: r.amount),
          ],
      ],
    );
  }
}

// ── #4 Sold cards ────────────────────────────────────────────────────────────
class _SalesReport extends StatelessWidget {
  final List<SalesRow> rows;
  final _RS s;

  /// UX-40: change against the previous equal window.
  final _DeltaSpec? delta;
  const _SalesReport({required this.rows, required this.s, this.delta});

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return _empty(context, s);
    final loc = Localizations.localeOf(context).languageCode;
    final sold = rows.fold<int>(0, (a, r) => a + r.count);
    return _ReportTable(
      s: s,
      leading: _TotalStrip(
        label: s.totalSoldCards,
        value: Formatters.money(sold),
        subLabel: s.shopsThatSold,
        subValue: Formatters.money(rows.map((r) => r.shopKey).toSet().length),
        delta: delta,
      ),
      columns: [
        _RCol(s.store, flex: 4, primary: true),
        _RCol(s.company, flex: 3),
        _RCol(s.category, flex: 3),
        _RCol(s.governorate, flex: 2),
        _RCol(s.mainAgent, flex: 3),
        _RCol(s.cards, flex: 2, numeric: true, trailing: true),
      ],
      rows: [
        for (final r in rows)
          [
            _RCell(r.storeName),
            _RCell(r.companyName),
            _RCell(r.category),
            _RCell(r.governorate.isEmpty ? '' : governorateLabel(r.governorate, loc)),
            _RCell([r.mainAgentName, r.subAgentName].where((x) => x.isNotEmpty).join(' / ')),
            _RCell(Formatters.money(r.count), value: r.count),
          ],
      ],
    );
  }
}

// ── #5 Total sold (rollup of #4 by agent × gov × company × category) ──────────
class _TotalSoldReport extends StatelessWidget {
  final List<SalesRow> rows;
  final _RS s;

  /// UX-40: change against the previous equal window.
  final _DeltaSpec? delta;
  const _TotalSoldReport({required this.rows, required this.s, this.delta});

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return _empty(context, s);
    final loc = Localizations.localeOf(context).languageCode;
    final totals = <String, int>{};
    final meta = <String, SalesRow>{};
    for (final r in rows) {
      final key = '${r.mainAgentName}|${r.subAgentName}|${r.governorate}|${r.companyName}|${r.category}';
      totals[key] = (totals[key] ?? 0) + r.count;
      meta.putIfAbsent(key, () => r);
    }
    return _ReportTable(
      s: s,
      leading: _TotalStrip(
        label: s.totalSoldCards,
        value: Formatters.money(totals.values.fold<int>(0, (a, v) => a + v)),
        subLabel: s.category,
        subValue: Formatters.money(totals.length),
        delta: delta,
      ),
      columns: [
        _RCol('${s.company} · ${s.category}', flex: 4, primary: true),
        _RCol(s.mainAgent, flex: 3),
        _RCol(s.subAgent, flex: 3),
        _RCol(s.governorate, flex: 2),
        _RCol(s.cards, flex: 2, numeric: true, trailing: true),
      ],
      rows: [
        for (final key in totals.keys)
          [
            _RCell([meta[key]!.companyName, meta[key]!.category].where((x) => x.isNotEmpty).join(' · ')),
            _RCell(meta[key]!.mainAgentName),
            _RCell(meta[key]!.subAgentName),
            _RCell(meta[key]!.governorate.isEmpty ? '' : governorateLabel(meta[key]!.governorate, loc)),
            _RCell(Formatters.money(totals[key] ?? 0), value: totals[key] ?? 0),
          ],
      ],
    );
  }
}

// ── #6 Uploaded cards ────────────────────────────────────────────────────────
class _UploadsReport extends StatelessWidget {
  final List<UploadsRow> rows;
  final _RS s;

  /// UX-40: change against the previous equal window.
  final _DeltaSpec? delta;
  const _UploadsReport({required this.rows, required this.s, this.delta});

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return _empty(context, s);
    final loc = Localizations.localeOf(context).languageCode;
    // PROD-045: one row per upload, with its date and time (a server from before sends sums, no time).
    final perUpload = rows.any((r) => r.at != null);
    return _ReportTable(
      s: s,
      leading: _TotalStrip(
        label: s.totalUploaded,
        value: Formatters.money(rows.fold<int>(0, (a, r) => a + r.count)),
        subLabel: perUpload ? s.uploadsCount : s.category,
        subValue: Formatters.money(rows.length),
        delta: delta,
      ),
      columns: [
        if (perUpload) ...[_RCol(s.uploadDate, flex: 2), _RCol(s.uploadTime, flex: 2)],
        _RCol('${s.company} · ${s.category}', flex: 4, primary: true),
        _RCol(s.mainAgent, flex: 3),
        _RCol(s.governorate, flex: 2),
        _RCol(s.cards, flex: 2, numeric: true, trailing: true),
      ],
      rows: [
        for (final r in rows)
          [
            if (perUpload) ...[_RCell(uploadDate(r.at)), _RCell(uploadTime(r.at))],
            _RCell([r.companyName, r.category].where((x) => x.isNotEmpty).join(' · ')),
            _RCell(r.agentName),
            _RCell(r.governorate.isEmpty ? '' : governorateLabel(r.governorate, loc)),
            _RCell(Formatters.money(r.count),
                color: context.status.success, value: r.count),
          ],
      ],
    );
  }
}

// ── #7 Prices ────────────────────────────────────────────────────────────────
/// B-104: was a card per SKU, each repeating the base/agent/effective column
/// header. One table per company instead — the header is stated once.
class _PricesReport extends StatelessWidget {
  final PricingCatalog catalog;
  final CatalogOrder order;
  final _RS s;
  final String agentLabel;
  const _PricesReport({required this.catalog, required this.order, required this.s, this.agentLabel = ''});

  @override
  Widget build(BuildContext context) {
    if (catalog.rows.isEmpty) return _empty(context, s);
    final loc = Localizations.localeOf(context).languageCode;
    // PROD-103: companies, and the cards inside each, in HQ's order — the groups keep the rows' order.
    final groups = <String, List<CategoryPriceRow>>{};
    for (final r in orderPriceRows(catalog.rows, order)) {
      groups.putIfAbsent(r.companyName.isNotEmpty ? r.companyName : s.uncategorized, () => []).add(r);
    }

    List<(String, num, num?, num)> govRows(CategoryPriceRow row) {
      final hasBreakdown = row.governorates.length > 1 ||
          (row.governorates.length == 1 && row.governorates.first.governorate.isNotEmpty);
      if (!hasBreakdown) return [('', row.officialPrice, row.agentPrice, row.effectivePrice)];
      return [for (final g in row.governorates) (g.governorate, g.officialPrice, g.agentPrice, g.effectivePrice)];
    }

    return ListView(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 24),
      children: [
        if (agentLabel.isNotEmpty)
          _TotalStrip(label: s.agentLabel, value: agentLabel),
        for (final e in groups.entries) ...[
          SectionLabel(e.key),
          _ReportSurface(
            s: s,
            columns: [
              _RCol(s.category, flex: 4, primary: true),
              _RCol(s.governorate, flex: 3),
              _RCol(s.base, flex: 2, numeric: true),
              _RCol(s.agent, flex: 2, numeric: true),
              _RCol(s.effective, flex: 2, numeric: true, trailing: true),
            ],
            rows: [
              for (final row in e.value)
                for (final g in govRows(row))
                  [
                    _RCell(row.name),
                    _RCell(g.$1.isEmpty ? s.untagged : governorateLabel(g.$1, loc)),
                    _RCell(Formatters.money(g.$2), value: g.$2),
                    _RCell(g.$3 == null ? '—' : Formatters.money(g.$3!), value: g.$3),
                    _RCell(Formatters.money(g.$4), value: g.$4),
                  ],
            ],
          ),
          const SizedBox(height: IntesharSpacing.sm2),
        ],
      ],
    );
  }
}

// ── #8 Stock ─────────────────────────────────────────────────────────────────
/// #5 مخزن الكروت — the spec asks for the CARD ARTWORK with the available count
/// beneath each image ("تظهر جميع صور البطاقات المتوفرة بالنظام واسفل كل صورة عدد
/// الكروت المتوفر"), filtered by governorate — not a table (B-091).
class _StockReport extends StatelessWidget {
  final List<SkuSummary> summary;
  final Map<String, String> artBySku; // sku -> ProductDefinition.imageUrl
  /// B-103: the governorate filter now lives in the page's filter row with the
  /// date range, instead of inside this body — two filters, one place.
  final String gov;
  final CatalogOrder order; // PROD-103
  final _RS s;
  const _StockReport({
    required this.summary,
    required this.artBySku,
    required this.gov,
    required this.order,
    required this.s,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (summary.isEmpty) return _empty(context, s);

    int availOf(SkuSummary k) => govCount(k, gov, (g) => g.available, k.available);
    int totalOf(SkuSummary k) => govCount(k, gov, (g) => g.total, k.total);
    int usedOf(SkuSummary k) => govCount(k, gov, (g) => g.printed, k.printed);

    // UX-43: shared with the export, so the sheet can never hold stock the
    // filtered grid excluded (or miss stock the grid shows).
    final shown = visibleStock(summary, gov, order: order);
    if (shown.isEmpty) return _empty(context, s);

    return GridView.builder(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 24),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 190,
        mainAxisSpacing: IntesharSpacing.md,
        crossAxisSpacing: IntesharSpacing.md,
        mainAxisExtent: 214, // +18 for the total/used line
      ),
      itemCount: shown.length,
      itemBuilder: (_, i) {
        final sku = shown[i];
        final art = artBySku[sku.sku] ?? '';
        return InkCard(
          padding: const EdgeInsets.all(IntesharSpacing.sm2),
          child: Column(children: [
            // The card picture — the point of this report.
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(IntesharRadii.md),
                child: art.trim().isEmpty
                    ? Container(
                        width: double.infinity,
                        color: cs.surfaceContainerHighest,
                        child: Icon(Icons.style_outlined, size: 34, color: cs.onSurfaceVariant),
                      )
                    // UX-150: the artwork IS the row's identity in this grid, so
                    // to a screen reader an unlabelled image leaves the card
                    // anonymous until the name below it. The SKU name is the
                    // description.
                    : NetPicture(art,
                        semanticLabel: sku.name,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        // The grid's maxCrossAxisExtent bounds the tile width.
                        cacheWidth: decodePx(context, 190),
                        errorBuilder: (_, _, _) => Container(
                              color: cs.surfaceContainerHighest,
                              child: Icon(Icons.style_outlined,
                                  size: 34, color: cs.onSurfaceVariant),
                            )),
              ),
            ),
            const SizedBox(height: IntesharSpacing.sm),
            OwnDirectionText(sku.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
            const SizedBox(height: 2),
            // The available count, directly beneath the image (the spec's
            // "اسفل كل صورة عدد الكروت المتوفر") — still the hero number.
            Text(Formatters.money(availOf(sku)),
                style: IntesharType.mono(16, color: context.tones.brandInk, w: kMonoHeaviest)),
            const SizedBox(height: 1),
            // …with the two columns the export also carries (B-091), kept quiet
            // so they inform without competing with the available count.
            Text(
              '${s.total} ${Formatters.money(totalOf(sku))} · ${s.used} ${Formatters.money(usedOf(sku))}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: IntesharType.sans(11, color: cs.onSurfaceVariant),
            ),
          ]),
        );
      },
    );
  }
}

// ── #9 Detailed ──────────────────────────────────────────────────────────────
class _DetailedReport extends StatelessWidget {
  final PricingCatalog catalog;
  final CatalogOrder order; // PROD-103
  final _RS s;
  const _DetailedReport({required this.catalog, required this.order, required this.s});

  @override
  Widget build(BuildContext context) {
    if (catalog.rows.isEmpty) return _empty(context, s);
    final loc = Localizations.localeOf(context).languageCode;

    List<(String, int, num, num)> detailRows(CategoryPriceRow row) {
      final hasBreakdown = row.governorates.length > 1 ||
          (row.governorates.length == 1 && row.governorates.first.governorate.isNotEmpty);
      if (!hasBreakdown) return [('', row.available, row.effectivePrice, row.lineValue)];
      return [for (final g in row.governorates) (g.governorate, g.available, g.effectivePrice, g.lineValue)];
    }

    return _ReportTable(
      s: s,
      leading: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _TotalStrip(
          label: s.grandTotal,
          value: Formatters.iqd(catalog.inventoryWorth.round()),
          subLabel: s.category,
          subValue: Formatters.money(catalog.rows.length),
        ),
        // UX-36: state the basis. Two screens showed money under names that
        // sounded identical on different bases, and a third gave this one a name
        // that pointed at the balance instead of at the stock.
        Padding(
          padding: const EdgeInsets.only(bottom: IntesharSpacing.sm2),
          child: Text(s.grandTotalBasis,
              style: IntesharType.sans(12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  w: IntesharWeight.semibold)),
        ),
      ]),
      columns: [
        _RCol(s.category, flex: 4, primary: true),
        _RCol(s.governorate, flex: 3),
        _RCol(s.available, flex: 2, numeric: true),
        _RCol(s.effective, flex: 2, numeric: true),
        _RCol(s.value, flex: 3, numeric: true, trailing: true),
      ],
      rows: [
        for (final row in orderPriceRows(catalog.rows, order))
          for (final g in detailRows(row))
            [
              _RCell(row.name),
              _RCell(g.$1.isEmpty ? s.untagged : governorateLabel(g.$1, loc)),
              _RCell(Formatters.money(g.$2), value: g.$2),
              _RCell(Formatters.money(g.$3), value: g.$3),
              _RCell(Formatters.iqd(g.$4.round()), value: g.$4),
            ],
      ],
    );
  }
}

/// UX-40: one decimal below 10%, whole numbers above, and never a trailing `.0`
/// — so a 12% rise reads "12%", not "12.0%". Same rule the pricing screen's
/// margin uses, so the two never disagree on how a percentage looks.
String _pctText(num v) {
  if (v >= 10) return v.round().toString();
  final one = v.toStringAsFixed(1);
  return one.endsWith('.0') ? one.substring(0, one.length - 2) : one;
}

class _TotalStrip extends StatelessWidget {
  final String label;
  final String value;

  /// Optional second figure (e.g. row count beside a summed amount).
  final String? subLabel;
  final String? subValue;

  /// UX-33: a caveat printed WITH the figure — used when the number is folded
  /// over loaded pages only. A headline total that is silently partial is the
  /// one thing a finance user cannot recover from by reading more carefully.
  final String? note;

  /// A plain line that takes the figure apart.
  final String? detail;

  /// UX-40: the same figure over the previous equal window. Null on the reports
  /// that have no window (prices, stock, detailed) and whenever the range has
  /// been cleared to "all dates".
  final _DeltaSpec? delta;

  const _TotalStrip({
    required this.label,
    required this.value,
    this.subLabel,
    this.subValue,
    this.note,
    this.detail,
    this.delta,
  });

  /// UX-40: the change line. Every branch that cannot produce an honest number
  /// says WHY rather than rendering nothing — a comparison that appears on three
  /// tabs and silently not on the fourth reads as a bug.
  Widget _deltaLine(BuildContext context, _DeltaSpec d) {
    final cs = Theme.of(context).colorScheme;
    Widget caption(String text, {Color? color, IconData icon = Icons.info_outline}) =>
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 14, color: color ?? cs.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text,
                style: IntesharType.sans(12,
                    color: color ?? cs.onSurfaceVariant, w: IntesharWeight.semibold)),
          ),
        ]);

    // A delta off a partial total would be a lie (UX-33 flags the total itself).
    if (d.currentPartial) {
      return caption(d.s.deltaNeedsFullTotal, color: context.status.warn);
    }
    return FutureBuilder<_PrevTotal>(
      future: d.previous,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return caption(d.s.comparing, icon: Icons.schedule);
        }
        final prev = snap.data;
        if (snap.hasError || prev == null || prev.value == null) {
          return caption(d.s.deltaUnavailable);
        }
        // The previous window is itself paged past page 1 — same lie, other end.
        if (prev.partial) return caption(d.s.deltaPrevPartial, color: context.status.warn);

        final was = prev.value!;
        if (d.runningDay) return caption(d.s.yesterdayWhole(d.fmt(was)), icon: Icons.schedule);
        final diff = d.current - was;
        // Direction is stated in words and with an arrow, never by colour alone.
        // "More activity than last period" is good news; less of it is the thing
        // worth looking at, which is `warn` — not `danger`: nothing has failed.
        final flat = diff == 0;
        final up = diff > 0;
        final tone = flat
            ? context.status.neutral
            : (up ? context.status.success : context.status.warn);
        final icon = flat
            ? Icons.trending_flat
            : (up ? Icons.trending_up : Icons.trending_down);
        // A percentage off a zero baseline is not a percentage. Say what happened
        // instead of printing "∞%".
        final String headline;
        if (flat) {
          headline = d.s.unchanged;
        } else if (was == 0) {
          headline = d.s.fromNothing;
        } else if (d.current == 0) {
          headline = d.s.toNothing;
        } else {
          final pct = ((diff / was) * 100).abs();
          headline = '${_pctText(pct)}% ${up ? d.s.more : d.s.less}';
        }
        final absolute = flat ? '' : ' · ${up ? '+' : '−'}${d.fmt(diff.abs())}';
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 16, color: tone),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('$headline$absolute',
                    style: IntesharType.sans(12, color: tone, w: FontWeight.w800)),
                const SizedBox(height: 1),
                // Name the window that was compared and what it held, so the
                // percentage is checkable rather than taken on trust.
                Text(
                  '${d.s.vsPrevious(d.s.windowOfDays(d.days))} · '
                  '${d.s.previousWas(d.previousRange, d.fmt(was))}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: IntesharType.sans(11, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ]);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final phone = MediaQuery.sizeOf(context).width < 600;
    return Container(
      margin: const EdgeInsets.only(bottom: IntesharSpacing.sm2),
      padding: const EdgeInsets.all(IntesharSpacing.lg),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(IntesharRadii.lg),
        border: Border.all(color: cs.outlineVariant),
        boxShadow: IntesharShadows.elev1,
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          BrandRule(width: 3, height: 38),
          const SizedBox(width: IntesharSpacing.md),
          // UX-130: both figures are exactly what `FigureBlock` is — a label
          // over a hero numeral, with its own FittedBox so a ten-digit dinar total
          // shrinks rather than clips. They were hand-built with a raw
          // `TextStyle(fontFamily: 'CodecPro', fontSize: 24, w900)` that bypassed
          // the type helpers entirely. The dot is off because the brand mark on
          // this card is the 3×38 rule to the left; two brand marks on one row
          // is noise.
          //
          // The note and the delta line stay OUTSIDE the block: they span the
          // full card width, carry their own icon and semantic tone, and folding
          // them into FigureBlock's plain `note` would lose all three.
          //
          // Grouped at the start rather than flung to opposite edges — on a wide
          // screen an Expanded main column left the sub-figure stranded ~900px away.
          Flexible(
            flex: phone ? 5 : 1,
            child: FigureBlock(
              label: label,
              value: value,
              showDot: false,
            ),
          ),
          if (subValue != null) ...[
            SizedBox(width: phone ? IntesharSpacing.md : IntesharSpacing.xl),
            Container(width: 1, height: 30, color: cs.outlineVariant),
            SizedBox(width: phone ? IntesharSpacing.md : IntesharSpacing.xl),
            // PROD-045: Flexible, like the main figure. Bare, it got an unbounded width and FigureBlock's own
            // Row (a Flexible label) failed layout — every tab with a second figure (e.g. «عمليات الرفع»).
            Flexible(
              flex: phone ? 4 : 1,
              child: FigureBlock(
                label: subLabel ?? '',
                value: subValue!,
                size: FigureSize.small,
                monoValue: true,
                showDot: false,
              ),
            ),
          ],
          // PROD-178: on a phone this empty third cut the words over the second figure («متاجر باعت», “Stores that sold”).
          if (!phone) const Spacer(),
        ],
      ),
      if (note != null) ...[
        const SizedBox(height: IntesharSpacing.sm),
        Row(children: [
          Icon(Icons.info_outline, size: 14, color: context.status.warn),
          const SizedBox(width: 6),
          Expanded(
            child: Text(note!,
                style: IntesharType.sans(12,
                    color: context.status.warn, w: IntesharWeight.semibold)),
          ),
        ]),
      ],
      if (detail != null) ...[
        const SizedBox(height: IntesharSpacing.sm),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(detail!,
              style: IntesharType.sans(12, color: cs.onSurface, w: IntesharWeight.semibold)),
        ),
      ],
      // UX-40: "…and that is 12% more than the previous 30 days".
      if (delta case final d?) ...[
        const SizedBox(height: IntesharSpacing.sm2),
        Divider(height: 1, thickness: 1, color: cs.outlineVariant),
        const SizedBox(height: IntesharSpacing.sm),
        _deltaLine(context, d),
      ],
      ]),
    );
  }
}

Widget _empty(BuildContext context, _RS s) {
  final cs = Theme.of(context).colorScheme;
  return ListView(
    children: [
      const SizedBox(height: 80),
      Center(child: Icon(Icons.assessment_outlined, size: 48, color: cs.onSurfaceVariant)),
      const SizedBox(height: IntesharSpacing.md),
      Center(child: Text(s.empty, style: IntesharType.sans(14, color: cs.onSurfaceVariant))),
    ],
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Design harness. NOT routed in the app — reaching the real /hq/reports needs a
// login, which makes reviewing these visuals awkward and made the B-104 redesign
// fly blind for two rounds. Renders every report body against fixed sample data:
//
//   flutter build web -t lib/main_reports_preview.dart   (then serve build/web)
//
// It is also the fixture for report_table_responsive_test.dart, which pins both
// sides of the wide/narrow branch — so keep it in step with the report widgets.
// ─────────────────────────────────────────────────────────────────────────────

class ReportsPreviewPage extends StatelessWidget {
  const ReportsPreviewPage({super.key});

  static final _roster = [
    const BalanceRosterRow(
        entityId: 'st1', name: 'مكتب سعد للاتصالات', ownerName: 'أحمد علي حسن',
        userPhone: '07701234567', governorate: 'BAGHDAD', address: 'الكرادة، شارع 62',
        tier: 'STORE', available: 25876000, ordersSpent: 4250000,
        mainAgentName: 'وكيل بغداد', subAgentName: 'الرصافة'),
    const BalanceRosterRow(
        entityId: 'st2', name: 'Noor Mobile Center', ownerName: 'Noor Kadhim',
        userPhone: '07709876543', governorate: 'BASRA', address: 'Al Ashar, main st.',
        tier: 'STORE', available: 1250000, ordersSpent: 0,
        mainAgentName: 'Basra Main', subAgentName: 'Ashar Sub'),
    const BalanceRosterRow(
        entityId: 'st3', name: 'مكتب الفرات', ownerName: 'حسين عبد',
        userPhone: '07705554433', governorate: 'NAJAF', address: 'حي السلام',
        tier: 'STORE', available: 150000, ordersSpent: 980000,
        mainAgentName: 'وكيل النجف', subAgentName: ''),
  ];

  /// UX-34: the agent-balances tab feeds the SAME widget a mixed roster. Kept
  /// distinct from `_roster` so the tier column and the tab-specific header are
  /// visible in the preview instead of being taken on trust.
  static final _agentRoster = [
    const BalanceRosterRow(
        entityId: 'a1', name: 'وكيل بغداد', ownerName: 'كريم جاسم',
        userPhone: '07701110000', governorate: 'BAGHDAD', tier: 'AGENT1',
        available: 480000000, storeCount: 62, mainAgentName: 'وكيل بغداد'),
    const BalanceRosterRow(
        entityId: 'a2', name: 'الرصافة', ownerName: 'مثنى قيس',
        userPhone: '07702220000', governorate: 'BAGHDAD', tier: 'AGENT2',
        available: 96000000, storeCount: 18,
        mainAgentName: 'وكيل بغداد', subAgentName: 'الرصافة'),
  ];

  static final _transfers = [
    const TransferRow(
        id: 'g1', date: '2026-07-26', time: '14:05', sourceName: 'Inteshar HQ',
        destName: 'مكتب سعد للاتصالات', amount: 5000000, balanceAfter: 25876000,
        destAvailable: 25876000, destGovernorate: 'BAGHDAD', destOwnerName: 'أحمد علي حسن',
        destPhone: '07701234567', mainAgentName: 'وكيل بغداد', subAgentName: 'الرصافة'),
    const TransferRow(
        id: 'g2', date: '2026-07-25', time: '09:41', sourceName: 'وكيل بغداد',
        destName: 'Noor Mobile Center', amount: 1250000, balanceAfter: 1250000,
        destAvailable: 1250000, destGovernorate: 'BASRA', destOwnerName: 'Noor Kadhim',
        destPhone: '07709876543', mainAgentName: 'Basra Main', subAgentName: 'Ashar Sub'),
  ];

  static final _sales = [
    const SalesRow(
        storeName: 'مكتب سعد للاتصالات', ownerName: 'أحمد علي حسن', userPhone: '07701234567',
        operatorPhone: '07701234567', governorate: 'BAGHDAD', companyName: 'Asiacell',
        category: 'Asia 5,000', mainAgentName: 'وكيل بغداد', subAgentName: 'الرصافة', count: 128),
    const SalesRow(
        storeName: 'Noor Mobile Center', ownerName: 'Noor Kadhim', userPhone: '07709876543',
        operatorPhone: '07709876543', governorate: 'BASRA', companyName: 'Zain',
        category: 'Zain 10,000', mainAgentName: 'Basra Main', subAgentName: 'Ashar Sub', count: 46),
  ];

  // PROD-045: one row per upload, with its date and time.
  static final _uploads = [
    UploadsRow(batchId: 'b2', at: DateTime.utc(2026, 11, 30, 7, 15), // 10:15 Baghdad agentName: 'وكيل بغداد',
        governorate: 'BAGHDAD', companyName: 'Asiacell', category: 'Asia 5,000', count: 5000),
    UploadsRow(batchId: 'b1', at: DateTime.utc(2026, 11, 29, 15, 40), // 18:40 Baghdad agentName: 'Basra Main',
        governorate: 'BASRA', companyName: 'Zain', category: 'Zain 10,000', count: 1200),
  ];

  static const _catalog = PricingCatalog(inventoryWorth: 128760000, rows: [
    CategoryPriceRow(
        sku: 'AS5', name: 'Asia 5,000', companyName: 'Asiacell', officialPrice: 5000,
        agentPrice: 4800, effectivePrice: 4800, available: 12400, lineValue: 59520000,
        priced: true),
    CategoryPriceRow(
        sku: 'ZN10', name: 'Zain 10,000', companyName: 'Zain', officialPrice: 10000,
        effectivePrice: 10000, available: 6924, lineValue: 69240000, priced: true),
  ]);

  /// UX-40: a resolved comparison, so the change line under a headline total can
  /// be reviewed here instead of only against a live 30-day window.
  static _DeltaSpec _delta(_RS s, {required bool partial}) => _DeltaSpec(
        current: 174,
        previous: Future.value(const _PrevTotal(139)),
        previousRange: '2026-06-25 → 2026-07-24',
        days: 30,
        currentPartial: partial,
        fmt: Formatters.money,
        s: s,
      );

  @override
  Widget build(BuildContext context) {
    final s = _RS.of(context);
    final sections = <(String, Widget)>[
      ('POS balances (roster)',
          _RosterReport(rows: _roster, s: s, identityLabel: s.tabPosBalances)),
      ('Agent balances',
          _RosterReport(rows: _agentRoster, s: s, identityLabel: s.tabAgentBalances)),
      // Partial: the strip must refuse to compare, and say why.
      ('Transfers',
          _TransfersReport(
              rows: _transfers, s: s, partial: true, delta: _delta(s, partial: true))),
      ('Sold cards', _SalesReport(rows: _sales, s: s, delta: _delta(s, partial: false))),
      ('Total sold', _TotalSoldReport(rows: _sales, s: s)),
      ('Uploaded', _UploadsReport(rows: _uploads, s: s)),
      ('Prices', _PricesReport(catalog: _catalog, order: CatalogOrder.byName, s: s, agentLabel: 'وكيل بغداد')),
      ('Detailed', _DetailedReport(catalog: _catalog, order: CatalogOrder.byName, s: s)),
    ];
    return DefaultTabController(
      length: sections.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Reports — design preview'),
          bottom: TabBar(isScrollable: true, tabs: [for (final (t, _) in sections) Tab(text: t)]),
        ),
        body: TabBarView(children: [for (final (_, w) in sections) w]),
      ),
    );
  }
}
