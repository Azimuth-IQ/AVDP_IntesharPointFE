import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/core/geo/governorates.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/suppliers/data/supplier_repository.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/suppliers/domain/supplier_models.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_widgets.dart';
import 'package:inteshar/shared/widgets/app_snackbar.dart';
import 'package:inteshar/shared/widgets/confirm_dialog.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';

class _S {
  final bool ar;
  const _S(this.ar);
  factory _S.of(BuildContext c) => _S(Localizations.localeOf(c).languageCode == 'ar');
  String p(String en, String arT) => ar ? arT : en;

  String get title => p('Monthly check with Al-Rabiaa', 'المطابقة الشهرية مع الرابعة');
  String get help => p(
      'Our sales of the month, checked card by card against Al-Rabiaa\'s own list. Use it to check their invoice on the 1st.',
      'مبيعات الشهر مطابَقة بطاقةً ببطاقة مع كشف الرابعة نفسها. استعمله لمراجعة فاتورتها في أول الشهر.');
  String get refresh => p('Read their list again', 'اقرأ كشفها من جديد');
  String get reading => p('Reading Al-Rabiaa\'s list…', 'جارٍ قراءة كشف الرابعة…');
  String coverage(int synced, int total) => p('Al-Rabiaa\'s list read for $synced of $total days', 'قُرئ كشف الرابعة لـ $synced من $total يوماً');
  String asOf(String t) => p('as of $t', 'حتى $t');
  String get cards => p('Cards sold', 'بطاقات مُباعة');
  String get cost => p('Al-Rabiaa charged', 'احتسبته الرابعة');
  String get income => p('Paid by the shops', 'دفعته المتاجر');
  String get margin => p('Difference', 'الفرق');
  String direct(int n, String cost) => p('Sold by HQ itself: $n · $cost', 'باعتها الإدارة مباشرة: $n · $cost');
  String refunded(int n) => p('Refunded: $n', 'مُرجَعة: $n');
  String inDoubt(int n, String cost) => p('Not settled yet: $n (up to $cost)', 'لم تُحسم بعد: $n (حتى $cost)');
  String get invoice => p('Invoice check', 'مطابقة الفاتورة');
  String ours(String v) => p('Our figure $v', 'حسابنا $v');
  String theirs(String v) => p('Al-Rabiaa\'s list $v', 'كشف الرابعة $v');
  String sinceList(int n, String cost) =>
      p('Sold since their list was read: $n ($cost)', 'بيعت بعد قراءة كشفها: $n ($cost)');
  String get match => p('Match', 'متطابق');
  String differs(String v) => p('Differs by $v', 'غير متطابق، بفارق $v');
  String get incomplete => p('Not every day is read yet', 'لم تُقرأ كل الأيام بعد');
  String get byCategory => p('By category', 'حسب الفئة');
  String get differences => p('Differences', 'الفروقات');
  String get noDifferences => p('No differences: every card matches.', 'لا فروقات: كل البطاقات متطابقة.');
  String more(int n) => p('and $n more', 'و$n أخرى');
  String get passDown => p('Give the shop its money back', 'إعادة المبلغ إلى المتجر');
  String get passDownTitle => p('Give the shop its money back?', 'إعادة المبلغ إلى المتجر؟');
  String get passDownBody => p(
      'Al-Rabiaa refunded this card. The price goes back to the shop\'s balance and to the main agent\'s amount. The sale stays in the records.',
      'أرجعت الرابعة مبلغ هذه البطاقة. يعود السعر إلى رصيد المتجر وإلى مبلغ الوكيل الرئيسي. تبقى العملية في السجلات.');
  String kind(String k) => switch (k) {
        'CHARGED_BUT_REFUNDED' => p('Charged by Al-Rabiaa, refunded by us', 'احتسبتها الرابعة وأعدنا مبلغها'),
        'NOT_OURS' => p('Not one of our sales', 'ليست من عملياتنا'),
        'MISSING_AT_SUPPLIER' => p('Missing from Al-Rabiaa\'s list', 'غير موجودة في كشف الرابعة'),
        'SUPPLIER_REFUND' => p('Refunded by Al-Rabiaa', 'أرجعتها الرابعة'),
        'REFUND_NOT_AT_SUPPLIER' => p('We refunded it; Al-Rabiaa did not', 'أعدنا مبلغها ولم ترجعه الرابعة'),
        'PRICE_DIFF' => p('Different price', 'سعر مختلف'),
        'BEIN_FAILED' => p('BeIN did not activate', 'لم يتفعّل اشتراك BeIN'),
        'IN_DOUBT' => p('Not settled yet', 'لم تُحسم بعد'),
        _ => k,
      };
  String explain(String k) => switch (k) {
        'CHARGED_BUT_REFUNDED' => p('Al-Rabiaa billed this card, but the shop got its money back. Ask them to refund it.',
            'احتسبت الرابعة هذه البطاقة علينا، لكن المبلغ أُعيد إلى المتجر. اطلب منها إرجاعه.'),
        'NOT_OURS' => p('Al-Rabiaa lists a card that no sale of ours bought. Check who else uses our key.',
            'في كشف الرابعة بطاقة لم تشترها أي عملية لدينا. تحقق ممن يستخدم مفتاحنا أيضاً.'),
        'MISSING_AT_SUPPLIER' => p('We recorded this purchase, but Al-Rabiaa\'s list does not show it.',
            'سجّلنا هذا الشراء، لكنه لا يظهر في كشف الرابعة.'),
        'SUPPLIER_REFUND' => p('Al-Rabiaa refunded this card. Give the shop that sold it its money back.',
            'أرجعت الرابعة مبلغ هذه البطاقة. أعد المبلغ إلى المتجر الذي باعها.'),
        'REFUND_NOT_AT_SUPPLIER' => p('We gave the shop its money back, but Al-Rabiaa shows no refund for this card.',
            'أعدنا المبلغ إلى المتجر، لكن كشف الرابعة لا يُظهر إرجاعاً لهذه البطاقة.'),
        'PRICE_DIFF' => p('Al-Rabiaa charged a different price from the one we recorded.', 'احتسبت الرابعة سعراً غير الذي سجّلناه.'),
        'BEIN_FAILED' => p('The card was sold but the BeIN subscription did not activate. Follow it up with Al-Rabiaa.',
            'بيعت البطاقة لكن اشتراك BeIN لم يتفعّل. تابعه مع الرابعة.'),
        'IN_DOUBT' => p('Waiting for Al-Rabiaa\'s answer or for the code (see «Unconfirmed sales» under Overview).',
            'بانتظار رد الرابعة أو الكود (انظر «مبيعات غير مؤكدة» في «نظرة عامة»).'),
        _ => '',
      };
}

/// HQ's month with Al-Rabiaa (`GET /api/supplier/statement`): totals, the invoice check, and every card on which our
/// records and theirs disagree. On the Accounts tab.
class SupplierStatementCard extends ConsumerStatefulWidget {
  /// Called after HQ changed a sale from here, so the page's other figures are read again.
  final VoidCallback? onChanged;

  const SupplierStatementCard({super.key, this.onChanged});

  @override
  ConsumerState<SupplierStatementCard> createState() => _SupplierStatementCardState();
}

class _SupplierStatementCardState extends ConsumerState<SupplierStatementCard> {
  static const _shown = 30;

  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  SupplierStatement? _st;
  Object? _error;
  bool _loading = true;
  final Set<String> _acting = {};
  Timer? _poll;

  SupplierRepository get _repo => SupplierRepository(ref.read(apiClientProvider), Supplier.rabiaa);

  String get _monthKey => '${_month.year.toString().padLeft(4, '0')}-${_month.month.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load({bool refresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final st = refresh ? await _repo.refreshStatement(month: _monthKey) : await _repo.statement(month: _monthKey);
      if (!mounted) return;
      setState(() {
        _st = st;
        _loading = false;
      });
      // While the server reads Al-Rabiaa's list in the background, look again every few seconds.
      _poll?.cancel();
      if (st.syncing || refresh) {
        _poll = Timer(const Duration(seconds: 5), () {
          if (mounted) _load();
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  void _shift(int months) {
    final next = DateTime(_month.year, _month.month + months);
    final now = DateTime.now();
    if (next.isAfter(DateTime(now.year, now.month))) return;
    setState(() => _month = next);
    _load();
  }

  Future<void> _passDown(_S s, StatementDifference d) async {
    final yes = await showConfirm(context, title: s.passDownTitle, body: s.passDownBody, confirmLabel: s.passDown);
    if (!yes || !mounted) return;
    setState(() => _acting.add(d.orderId!));
    try {
      await _repo.resolve(d.orderId!, action: 'REFUND_SOLD');
      if (mounted) showOk(context, s.p('The shop has its money back', 'أُعيد المبلغ إلى المتجر'));
      widget.onChanged?.call();
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _acting.remove(d.orderId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _S.of(context);
    final cs = Theme.of(context).colorScheme;
    final st = _st;
    final worst = st == null || st.differences.isEmpty ? null : st.differences.first.kind;
    return InkCard(
      ruleColor: worst == null
          ? cs.outlineVariant
          : (worst == 'IN_DOUBT' || worst == 'BEIN_FAILED' ? context.status.warn : context.status.danger),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: SectionLabel(s.title)),
          IconButton(
            tooltip: s.p('Previous month', 'الشهر السابق'),
            onPressed: _loading ? null : () => _shift(-1),
            icon: const Icon(Icons.chevron_left),
          ),
          Text(_monthKey, style: IntesharType.mono(13, color: cs.onSurface, w: FontWeight.w700)),
          IconButton(
            tooltip: s.p('Next month', 'الشهر التالي'),
            onPressed: _loading ? null : () => _shift(1),
            icon: const Icon(Icons.chevron_right),
          ),
        ]),
        Text(s.help, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        const SizedBox(height: 10),
        if (st == null && _loading)
          const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
        else if (st == null && _error != null)
          Row(children: [
            Expanded(child: Text(s.p('Could not load the statement.', 'تعذّر تحميل الكشف.'), style: IntesharType.sans(13, color: cs.error))),
            TextButton(onPressed: _load, child: Text(s.p('Retry', 'إعادة المحاولة'))),
          ])
        else if (st != null) ..._body(s, st),
      ]),
    );
  }

  List<Widget> _body(_S s, SupplierStatement st) {
    final cs = Theme.of(context).colorScheme;
    String money(double v) => Formatters.iqdOf(context, v.round());
    final synced = st.supplierSyncedAt == null ? '' : ' · ${s.asOf(Formatters.dateTime(st.supplierSyncedAt!))}';
    return [
      // A phone has no room for both on one line: the button goes under the sentence there.
      SizedBox(
        width: double.infinity,
        child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text.rich(
            TextSpan(children: [
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: Icon(st.complete ? Icons.cloud_done_outlined : Icons.cloud_sync_outlined,
                      size: 16, color: st.complete ? context.status.success : context.status.warn),
                ),
              ),
              TextSpan(text: st.syncing ? s.reading : '${s.coverage(st.daysSynced, st.daysInPeriod)}$synced'),
            ]),
            style: IntesharType.sans(12, color: cs.onSurfaceVariant),
          ),
          TextButton.icon(
            onPressed: _loading || st.syncing ? null : () => _load(refresh: true),
            icon: const Icon(Icons.sync, size: 16),
            label: Text(s.refresh),
          ),
        ]),
      ),
      const SizedBox(height: 8),
      NojoomTotals([
        (label: s.cards, value: Formatters.money(st.cards), color: null),
        (label: s.cost, value: money(st.cost), color: null),
        (label: s.income, value: money(st.income), color: null),
        (label: s.margin, value: money(st.margin), color: st.margin >= 0 ? context.status.success : context.status.danger),
      ]),
      if (st.directCards > 0 || st.refundedCards > 0 || st.inDoubt > 0) ...[
        const SizedBox(height: 6),
        Text(
          [
            if (st.directCards > 0) s.direct(st.directCards, money(st.directCost)),
            if (st.refundedCards > 0) s.refunded(st.refundedCards),
            if (st.inDoubt > 0) s.inDoubt(st.inDoubt, money(st.inDoubtCost)),
          ].join(' · '),
          style: IntesharType.sans(12, color: cs.onSurfaceVariant),
        ),
      ],
      const SizedBox(height: 12),
      _invoiceCheck(s, st, money),
      if (st.lines.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text(s.byCategory, style: IntesharType.sans(13, color: cs.onSurface, w: FontWeight.w800)),
        for (final l in st.lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              OwnDirectionText(
                '${l.category} · ${l.governorate == null ? s.p('Any governorate', 'كل المحافظات') : governorateLabel(l.governorate!, Localizations.localeOf(context).languageCode)}',
                style: IntesharType.sans(13, color: cs.onSurface, w: FontWeight.w700),
              ),
              Text('${NojoomStrings.of(context, Supplier.rabiaa).cardsN(l.cards + l.direct)} · ${s.cost} ${money(l.cost + l.directCost)}',
                  style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
            ]),
          ),
      ],
      const SizedBox(height: 12),
      Text(s.differences, style: IntesharType.sans(13, color: cs.onSurface, w: FontWeight.w800)),
      const SizedBox(height: 4),
      if (st.differences.isEmpty)
        Text(s.noDifferences, style: IntesharType.sans(13, color: context.status.success, w: FontWeight.w700))
      else ...[
        for (final d in st.differences.take(_shown)) _difference(s, d, money),
        if (st.differenceCount > _shown)
          Text(s.more(st.differenceCount - _shown), style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
      ],
    ];
  }

  Widget _invoiceCheck(_S s, SupplierStatement st, String Function(double) money) {
    final cs = Theme.of(context).colorScheme;
    final agree = st.gap.abs() < 1;
    final tint = !st.complete ? context.status.warn : (agree ? context.status.success : context.status.danger);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(IntesharRadii.md),
        border: Border.all(color: tint.withValues(alpha: 0.4)),
      ),
      child: Row(children: [
        Icon(agree && st.complete ? Icons.verified_outlined : Icons.compare_arrows, size: 18, color: tint),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.invoice, style: IntesharType.sans(12, color: cs.onSurface, w: FontWeight.w800)),
            Text('${s.ours(money(st.owedToSupplier))} · ${s.theirs(money(st.supplierNet))}',
                style: IntesharType.sans(12, color: cs.onSurface)),
            if (st.soldSinceList > 0)
              Text(s.sinceList(st.soldSinceList, money(st.soldSinceListCost)),
                  style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
            Text(
              !st.complete ? s.incomplete : (agree ? s.match : s.differs(money(st.gap.abs()))),
              style: IntesharType.sans(12, color: tint, w: FontWeight.w700),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _difference(_S s, StatementDifference d, String Function(double) money) {
    final cs = Theme.of(context).colorScheme;
    final serious = d.kind != 'IN_DOUBT' && d.kind != 'BEIN_FAILED';
    final prices = [
      if (d.ourPrice != null) s.ours(money(d.ourPrice!)),
      if (d.theirPrice != null) s.theirs(money(d.theirPrice!)),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(
              [
                if (d.sku != null) d.sku!,
                if (d.governorate != null) governorateLabel(d.governorate!, Localizations.localeOf(context).languageCode),
                if (d.cardId != null) '#${d.cardId}',
              ].join(' · '),
              style: IntesharType.sans(13, color: cs.onSurface, w: FontWeight.w700),
            ),
          ),
          StampPill(label: s.kind(d.kind), color: serious ? context.status.danger : context.status.warn),
        ]),
        Text(s.explain(d.kind), style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        if (prices.isNotEmpty || d.at != null)
          Text(
            [if (d.at != null) Formatters.dateTime(d.at!), ...prices].join(' · '),
            style: IntesharType.sans(12, color: cs.onSurfaceVariant),
          ),
        if (d.canPassRefundDown && (ref.read(authStateProvider).signedIn?.can({Capability.MANAGE_CATALOG}) ?? false))
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: FilledButton.tonal(
              onPressed: _acting.contains(d.orderId) ? null : () => _passDown(s, d),
              child: Text(s.passDown),
            ),
          ),
      ]),
    );
  }
}
