import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/geo/governorates.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/inventory/data/definition_repository.dart';
import 'package:inteshar/features/inventory/domain/product_definition.dart';
import 'package:inteshar/features/suppliers/data/supplier_repository.dart';
import 'package:inteshar/features/suppliers/domain/supplier_models.dart';
import 'package:inteshar/features/suppliers/presentation/supplier_statement_card.dart';
import 'package:inteshar/shared/widgets/app_snackbar.dart';
import 'package:inteshar/shared/widgets/confirm_dialog.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/responsive.dart';

class _S {
  final bool ar;
  const _S(this.ar);
  factory _S.of(BuildContext c) => _S(Localizations.localeOf(c).languageCode == 'ar');
  String p(String en, String arT) => ar ? arT : en;

  String get eyebrow => p('Catalog', 'الكتالوج');
  String get title => p('Suppliers', 'الموردون');
  String get subtitle => p('Cards bought from Nojoom Al Rabiaa at the moment of sale',
      'بطاقات تُشترى من نجوم الرابعة لحظة البيع');
  String get off => p('Switched off on the server — the POS shows no supplier cards.',
      'متوقفة على الخادم — لا تظهر بطاقات المورّد في نقاط البيع.');
  String get on => p('Switched on', 'مفعّلة');
  String get simulator => p('Simulator (test supplier)', 'محاكي (مورّد تجريبي)');
  String get live => p('Connected to Nojoom', 'متصل بنجوم الرابعة');
  String get wallet => p('Wallet at Nojoom', 'المحفظة عند نجوم');
  String get walletLimited => p('Limited — sales stop at zero', 'محدودة — البيع يتوقف عند الصفر');
  String get walletOpen => p('Open — may go below zero', 'مفتوحة — تنزل تحت الصفر');
  String get walletLow => p('Low — top it up', 'منخفضة — عبّئها');
  String get walletNone => p('This account has no wallet at Nojoom: sales are not limited by a balance.',
      'لا توجد محفظة لهذا الحساب عند نجوم: البيع غير مقيّد برصيد.');
  String get walletUnread => p('Nojoom did not answer the balance question just now.', 'لم تُجب نجوم عن الرصيد الآن.');
  String walletHeld(int cards, String amount) =>
      p('Reserved right now: $cards card(s), $amount', 'محجوز الآن: $cards بطاقة، $amount');
  String walletRefused(String when) => p(
      'A sale was refused at $when because the wallet could not cover it. Supplier cards do not sell until it is topped up.',
      'رُفض بيع في $when لأن المحفظة لا تغطيه. بطاقات المورّد لا تُباع حتى تُعبّأ.');
  String get simWallet => p('Test wallet', 'محفظة تجريبية');
  String get simWalletNone => p('No wallet', 'بلا محفظة');
  String get simWalletSet => p('Set wallet', 'ضبط المحفظة');
  String get balance => p('Balance', 'الرصيد');
  String get sync => p('Refresh catalog', 'تحديث الكتالوج');
  String get reconcile => p('Check doubtful sales now', 'افحص العمليات المعلّقة الآن');
  String get review => p('Needs your review', 'تحتاج مراجعتك');
  String get reviewNone => p('Nothing waiting.', 'لا شيء بانتظارك.');
  String get reviewHelp => p(
      'UNKNOWN: the supplier did not answer for certain; the system checks their records every minute. '
          'NEEDS REVIEW: the supplier charged us but the code never arrived — ask them for it and enter it, '
          'or refund once they refund Inteshar.',
      'غير مؤكد: لم يرد المورّد بشكل قاطع، والنظام يراجع سجلاته كل دقيقة. '
          'بحاجة مراجعة: المورّد سجّل البيع على حسابنا ولم يصلنا الكود — اطلبه منهم وأدخله، '
          'أو أرجع المبلغ بعد أن يرجعوه لانتشار.');
  String get deliver => p('Enter code', 'إدخال الكود');
  String get refund => p('Refund', 'إرجاع المبلغ');
  String get codeLabel => p('Code from the supplier', 'الكود من المورّد');
  String get refundTitle => p('Refund this sale?', 'إرجاع مبلغ هذه العملية؟');
  String get refundBody => p('Every level is credited back and the sale is removed. Only do this once the supplier has refunded Inteshar.',
      'يُعاد المبلغ لكل المستويات وتُحذف العملية. افعل ذلك فقط بعد أن يرجع المورّد المبلغ لانتشار.');
  String get offers => p('Supplier offers', 'عروض المورّد');
  String get offersHelp => p(
      'Nojoom prices each card per province. Link an offer to a category set to "bought from Nojoom" and a governorate to sell it.',
      'نجوم تسعّر كل بطاقة حسب المحافظة. اربط العرض بفئة مضبوطة على "تُشترى من نجوم" وبمحافظة لتبدأ بيعه.');
  String get notSold => p('Not sold', 'غير مُباع');
  String get link => p('Link', 'ربط');
  String get unlink => p('Unlink', 'إلغاء الربط');
  String get category => p('Category', 'الفئة');
  String get governorate => p('Governorate', 'المحافظة');
  String get anyGov => p('Any governorate (region-free)', 'كل المحافظات');
  String get noLiveCategory => p('No category is set to "bought from Nojoom" yet. Edit one in the catalog first.',
      'لا توجد فئة مضبوطة على "تُشترى من نجوم" بعد. عدّل فئة من الكتالوج أولاً.');
  String get outOfStock => p('Out of stock', 'نفدت');
  String get cost => p('Inteshar pays', 'تدفع انتشار');
  String get recent => p('Recent supplier sales', 'آخر عمليات المورّد');
  String get sim => p('Simulator faults', 'أعطال المحاكي');
  String get simHelp => p('Make the next supplier calls fail on purpose, to see how the POS and the review list behave.',
      'اجعل الطلبات القادمة للمورّد تفشل عمداً لتجربة سلوك نقطة البيع وقائمة المراجعة.');
  String get holdFault => p('On reserve', 'عند الحجز');
  String get purchaseFault => p('On purchase', 'عند الشراء');
  String get beinFault => p('BeIN subscription', 'اشتراك BeIN');
  String get simRefund => p('Refund a card (as Nojoom)', 'إرجاع بطاقة (كأنها نجوم)');
  String get cardIdLabel => p('Nojoom card number', 'رقم البطاقة لدى نجوم');
  String get bein => p('BeIN follow-up', 'متابعة BeIN');
  String get beinHelp => p(
      'BeIN Premium cards whose subscription failed or is still pending. The card was sold; take a failed one up with Nojoom.',
      'بطاقات BeIN Premium لم يتفعّل اشتراكها أو ما زال قيد التفعيل. البطاقة مُباعة؛ تابع الفاشلة مع نجوم.');
  String beinStatus(String v) => switch (v) {
        'success' => p('BeIN active', 'BeIN مفعّل'),
        'pending' => p('BeIN pending', 'BeIN قيد التفعيل'),
        'failed' => p('BeIN failed', 'BeIN لم يتفعّل'),
        _ => v,
      };
  String get times => p('For the next', 'للطلبات القادمة');
  String get arm => p('Arm', 'تفعيل');
  String get reset => p('Reset simulator', 'إعادة ضبط المحاكي');
  String simState(int sold, int holds) => p('Sold $sold · open reservations $holds', 'مُباع $sold · حجوزات مفتوحة $holds');
  String status(String s) => switch (s) {
        'SUCCEEDED' => p('Sold', 'تم البيع'),
        'FAILED' => p('Failed · refunded', 'فشل · أُعيد المبلغ'),
        'UNKNOWN' => p('Unconfirmed', 'غير مؤكد'),
        'NEEDS_REVIEW' => p('Needs review', 'بحاجة مراجعة'),
        'REFUNDED' => p('Sold · refunded by supplier', 'مُباعة · أرجعها المورّد'),
        'SENT' || 'HELD' || 'CREATED' => p('In progress', 'قيد التنفيذ'),
        _ => s,
      };
}

/// HQ's supplier desk (`/hq/suppliers`). Everything here acts on Inteshar's own
/// supplier account, so it is HQ-only on the server too.
class SupplierDeskPage extends ConsumerStatefulWidget {
  const SupplierDeskPage({super.key});

  @override
  ConsumerState<SupplierDeskPage> createState() => _SupplierDeskPageState();
}

class _SupplierDeskPageState extends ConsumerState<SupplierDeskPage> {
  SupplierStatus? _status;
  List<SupplierOrder> _review = const [];
  List<SupplierOrder> _recent = const [];
  List<SupplierOrder> _bein = const [];
  List<SupplierOffer> _offers = const [];
  List<ProductDefinition> _liveDefs = const [];
  SimulatorState? _sim;
  Object? _error;
  bool _loading = true;
  bool _busy = false;
  final Set<String> _acting = {};

  SupplierRepository get _repo => SupplierRepository(ref.read(apiClientProvider));

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _simWalletBalance.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final status = await _repo.status();
      final review = await _repo.orders(status: 'REVIEW');
      final recent = await _repo.orders();
      final bein = await _repo.orders(status: 'BEIN');
      final offers = await _repo.offers();
      final defs = await DefinitionRepository(api).readAll();
      SimulatorState? sim;
      if (status.simulated) {
        try {
          sim = await _repo.simulator();
        } catch (_) {
          sim = null;
        }
      }
      if (!mounted) return;
      setState(() {
        _status = status;
        _review = review;
        _recent = recent.take(30).toList();
        _bein = bein;
        _offers = offers;
        _liveDefs = defs.where((d) => d.isLive).toList();
        _sim = sim;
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

  Future<void> _run(Future<void> Function() action, {String? ok}) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted && ok != null) showOk(context, ok);
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _defName(String? sku) =>
      _liveDefs.where((d) => d.sku == sku).map((d) => d.name).firstOrNull ?? (sku ?? '');

  String _govName(String? code) =>
      code == null ? _S.of(context).anyGov : governorateLabel(code, Localizations.localeOf(context).languageCode);

  @override
  Widget build(BuildContext context) {
    final s = _S.of(context);
    return MaxWidthBox(
      child: Column(children: [
        PageHeader(eyebrow: s.eyebrow, title: s.title, subtitle: s.subtitle),
        Expanded(
          child: _loading && _status == null
              ? const Center(child: CircularProgressIndicator())
              : _error != null && _status == null
                  ? ErrorState(error: _error!, onRetry: _load)
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 32),
                        children: [
                          _statusCard(s),
                          const SizedBox(height: 16),
                          _reviewCard(s),
                          if (_bein.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            _beinCard(s),
                          ],
                          const SizedBox(height: 16),
                          SupplierStatementCard(onChanged: _load),
                          const SizedBox(height: 16),
                          _offersCard(s),
                          const SizedBox(height: 16),
                          _recentCard(s),
                          if (_sim != null) ...[
                            const SizedBox(height: 16),
                            _simulatorCard(s),
                          ],
                        ],
                      ),
                    ),
        ),
      ]),
    );
  }

  Widget _statusCard(_S s) {
    final cs = Theme.of(context).colorScheme;
    final st = _status!;
    return InkCard(
      ruleColor: st.enabled ? context.status.success : cs.outlineVariant,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          StampPill(
            label: st.enabled ? s.on : s.p('Off', 'متوقفة'),
            color: st.enabled ? context.status.success : context.status.neutral,
          ),
          StampPill(
            label: st.simulated ? s.simulator : s.live,
            color: st.simulated ? context.status.warn : context.tones.brand,
          ),
          if (st.needsAttention > 0)
            StampPill(label: '${s.review}: ${st.needsAttention}', color: context.status.danger),
        ]),
        if (!st.enabled) ...[
          const SizedBox(height: 8),
          Text(s.off, style: IntesharType.sans(13, color: cs.onSurfaceVariant)),
        ],
        if (st.enabled) ...[
          const SizedBox(height: 10),
          _walletLine(s, st),
        ],
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _run(() async => _repo.sync(), ok: s.p('Catalog refreshed', 'تم تحديث الكتالوج')),
            icon: const Icon(Icons.sync, size: 18),
            label: Text(s.sync),
          ),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _run(_repo.reconcile, ok: s.p('Checked', 'تم الفحص')),
            icon: const Icon(Icons.fact_check_outlined, size: 18),
            label: Text(s.reconcile),
          ),
        ]),
      ]),
    );
  }

  /// PROD-133: Inteshar's prepaid wallet at Nojoom — what the next supplier cards are bought from. The price of a
  /// card leaves it when the card is reserved; a limited wallet that cannot cover a card refuses the sale.
  Widget _walletLine(_S s, SupplierStatus st) {
    final cs = Theme.of(context).colorScheme;
    if (!st.hasWallet) {
      return Text(st.walletUnreadable ? s.walletUnread : s.walletNone,
          key: const Key('supplier-wallet'), style: IntesharType.sans(13, color: cs.onSurfaceVariant));
    }
    final alarm = st.walletLow || st.walletStopsSales;
    final refusedAt = st.walletEmptyAt;
    final refusedLately = refusedAt != null && DateTime.now().difference(refusedAt) < const Duration(hours: 24);
    return Column(key: const Key('supplier-wallet'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text('${s.wallet}: ${Formatters.iqdOf(context, st.walletBalance ?? 0)}',
            style: IntesharType.sans(15, color: alarm ? context.status.danger : cs.onSurface, w: FontWeight.w800)),
        StampPill(label: st.walletType == 'open' ? s.walletOpen : s.walletLimited, color: context.status.neutral),
        if (alarm) StampPill(label: s.walletLow, color: context.status.danger),
      ]),
      if ((st.walletHeldCards ?? 0) > 0)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(s.walletHeld(st.walletHeldCards!, Formatters.iqdOf(context, st.walletHeld ?? 0)),
              style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        ),
      if (refusedLately)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(s.walletRefused(Formatters.dateTime(refusedAt)),
              style: IntesharType.sans(12, color: context.status.danger, w: FontWeight.w700)),
        ),
      if (st.walletUnreadable)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(s.walletUnread, style: IntesharType.sans(12, color: context.status.warn)),
        ),
    ]);
  }

  Widget _reviewCard(_S s) {
    final cs = Theme.of(context).colorScheme;
    return InkCard(
      ruleColor: _review.isEmpty ? cs.outlineVariant : context.status.danger,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(s.review),
        const SizedBox(height: 4),
        Text(s.reviewHelp, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        const SizedBox(height: 8),
        if (_review.isEmpty)
          Text(s.reviewNone, style: IntesharType.sans(14, color: cs.onSurface))
        else
          for (final o in _review) _orderTile(s, o, actions: true),
      ]),
    );
  }

  Widget _beinCard(_S s) {
    final cs = Theme.of(context).colorScheme;
    return InkCard(
      ruleColor: _bein.any((o) => o.beinStatus == 'failed') ? context.status.danger : context.status.warn,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(s.bein),
        const SizedBox(height: 4),
        Text(s.beinHelp, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        const SizedBox(height: 8),
        for (final o in _bein) _orderTile(s, o),
      ]),
    );
  }

  Widget _orderTile(_S s, SupplierOrder o, {bool actions = false}) {
    final cs = Theme.of(context).colorScheme;
    final color = switch (o.status) {
      'SUCCEEDED' => context.status.success,
      'FAILED' || 'REFUNDED' => context.status.neutral,
      'NEEDS_REVIEW' => context.status.danger,
      _ => context.status.inFlight,
    };
    final when = o.createdAt == null ? '' : Formatters.dateTime(o.createdAt!);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('${_defName(o.sku)} · ${_govName(o.governorate)}',
                style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
          ),
          StampPill(label: s.status(o.status), color: color),
        ]),
        Text(
          [
            when,
            if (o.operatorPhone != null) o.operatorPhone!,
            if (o.sellerCharge > 0) Formatters.iqdOf(context, o.sellerCharge),
            if (o.cardId != null) '#${o.cardId}',
            if (o.subscriberPhone != null) o.subscriberPhone!,
          ].join(' · '),
          style: IntesharType.sans(12, color: cs.onSurfaceVariant),
        ),
        if (o.beinStatus != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: StampPill(
              label: s.beinStatus(o.beinStatus!),
              color: switch (o.beinStatus) {
                'success' => context.status.success,
                'pending' => context.status.warn,
                _ => context.status.danger,
              },
            ),
          ),
        if (o.resolution != null || o.responseMessage != null)
          Text(o.resolution ?? o.responseMessage!, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        if (actions && o.needsHq)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(spacing: 8, children: [
              FilledButton.tonal(
                onPressed: _acting.contains(o.id) ? null : () => _deliver(s, o),
                child: Text(s.deliver),
              ),
              OutlinedButton(
                onPressed: _acting.contains(o.id) ? null : () => _refund(s, o),
                child: Text(s.refund),
              ),
            ]),
          ),
      ]),
    );
  }

  Future<void> _deliver(_S s, SupplierOrder o) async {
    final ctrl = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.deliver),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(labelText: s.codeLabel),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.p('Cancel', 'إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: Text(s.deliver)),
        ],
      ),
    );
    if (code == null || code.isEmpty || !mounted) return;
    setState(() => _acting.add(o.id));
    await _run(() => _repo.resolve(o.id, action: 'DELIVER', code: code),
        ok: s.p('Code saved — the shop can reprint the sale', 'تم حفظ الكود — يمكن للمحل إعادة طباعة العملية'));
    if (mounted) setState(() => _acting.remove(o.id));
  }

  Future<void> _refund(_S s, SupplierOrder o) async {
    final yes = await showConfirm(context, title: s.refundTitle, body: s.refundBody, confirmLabel: s.refund, destructive: true);
    if (!yes || !mounted) return;
    setState(() => _acting.add(o.id));
    await _run(() => _repo.resolve(o.id, action: 'REFUND'), ok: s.p('Refunded', 'تم إرجاع المبلغ'));
    if (mounted) setState(() => _acting.remove(o.id));
  }

  Widget _offersCard(_S s) {
    final cs = Theme.of(context).colorScheme;
    return InkCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(s.offers),
        const SizedBox(height: 4),
        Text(s.offersHelp, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        if (_liveDefs.isEmpty) ...[
          const SizedBox(height: 6),
          Text(s.noLiveCategory, style: IntesharType.sans(12, color: context.status.warn, w: FontWeight.w700)),
        ],
        const SizedBox(height: 8),
        if (_offers.isEmpty)
          Text(s.p('Refresh the catalog to load the offers.', 'حدّث الكتالوج لتحميل العروض.'),
              style: IntesharType.sans(14, color: cs.onSurface)),
        for (final o in _offers)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(o.label, style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
            subtitle: Text(
              [
                '${s.cost} ${Formatters.iqdOf(context, o.vendorPrice)}',
                if (!o.inStock) s.outOfStock,
                o.mapped ? '→ ${_defName(o.sku)} · ${_govName(o.governorate)}' : s.notSold,
              ].join(' · '),
              style: IntesharType.sans(12, color: o.mapped ? context.tones.brandInk : cs.onSurfaceVariant),
            ),
            trailing: o.mapped
                ? TextButton(
                    onPressed: _busy ? null : () => _run(() => _repo.unmap(o.id)),
                    child: Text(s.unlink),
                  )
                : TextButton(
                    onPressed: _busy || _liveDefs.isEmpty ? null : () => _map(s, o),
                    child: Text(s.link),
                  ),
          ),
      ]),
    );
  }

  Future<void> _map(_S s, SupplierOffer o) async {
    String sku = _liveDefs.first.sku;
    String? gov = kGovernorates.any((g) => g.ar == o.provinceName) ? kGovernorates.firstWhere((g) => g.ar == o.provinceName).code : null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('${o.title} · ${o.provinceName}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              initialValue: sku,
              isExpanded: true,
              decoration: InputDecoration(labelText: s.category),
              items: [for (final d in _liveDefs) DropdownMenuItem(value: d.sku, child: Text(d.name))],
              onChanged: (v) => setLocal(() => sku = v ?? sku),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              initialValue: gov,
              isExpanded: true,
              decoration: InputDecoration(labelText: s.governorate),
              items: [
                DropdownMenuItem<String?>(value: null, child: Text(s.anyGov)),
                for (final g in kGovernorates)
                  DropdownMenuItem<String?>(value: g.code, child: Text(g.label(Localizations.localeOf(context).languageCode))),
              ],
              onChanged: (v) => setLocal(() => gov = v),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.p('Cancel', 'إلغاء'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.link)),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() => _repo.map(o.id, sku, gov), ok: s.p('Linked', 'تم الربط'));
  }

  Widget _recentCard(_S s) {
    final cs = Theme.of(context).colorScheme;
    return InkCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(s.recent),
        const SizedBox(height: 6),
        if (_recent.isEmpty)
          Text(s.p('No supplier sales yet.', 'لا توجد عمليات بعد.'), style: IntesharType.sans(14, color: cs.onSurface))
        else
          for (final o in _recent) _orderTile(s, o),
      ]),
    );
  }

  static const _holdFaults = ['NONE', 'OUT_OF_STOCK', 'BLOCKED', 'SERVER_ERROR', 'TIMEOUT', 'WALLET_EMPTY', 'HOLD_LIMIT'];
  // PROD-133: the test account's wallet — none, limited (refuses a card it cannot cover) or open.
  static const _walletTypes = ['none', 'limited', 'open'];
  String _simWalletType = 'none';
  final _simWalletBalance = TextEditingController(text: '100000');
  static const _purchaseFaults = [
    'NONE',
    'TIMEOUT_AFTER_CHARGE',
    'TIMEOUT_BEFORE_CHARGE',
    'SERVER_ERROR_AFTER_CHARGE',
    'HOLD_EXPIRED',
    'PRICE_UP',
  ];
  static const _beinFaults = ['NONE', 'FAILED', 'PENDING'];
  String _holdFault = 'NONE';
  String _purchaseFault = 'NONE';
  String _beinFault = 'NONE';
  int _times = 1;

  Future<void> _simRefund(_S s) async {
    final ctrl = TextEditingController();
    final card = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.simRefund),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: s.cardIdLabel),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.p('Cancel', 'إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: Text(s.refund)),
        ],
      ),
    );
    if (card == null || card.isEmpty || !mounted) return;
    await _run(() async => _repo.simulateRefund(card),
        ok: s.p('Refunded on Nojoom\'s side — read their list again on the statement', 'أُرجعت لدى نجوم — اقرأ كشفهم من جديد في الكشف الشهري'));
  }

  Widget _simulatorCard(_S s) {
    final cs = Theme.of(context).colorScheme;
    final sim = _sim!;
    return InkCard(
      ruleColor: context.status.warn,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(s.sim),
        const SizedBox(height: 4),
        Text(s.simHelp, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        const SizedBox(height: 4),
        Text(
            [
              s.simState(sim.sold, sim.openHolds),
              sim.walletType == null
                  ? s.simWalletNone
                  : '${s.simWallet}: ${Formatters.iqdOf(context, sim.walletBalance)} (${sim.walletType})',
            ].join(' · '),
            key: const Key('simulator-state'),
            style: IntesharType.sans(12, color: cs.onSurface, w: FontWeight.w700)),
        if (sim.holdFault != 'NONE' || sim.purchaseFault != 'NONE' || sim.beinFault != 'NONE')
          Text('${sim.holdFault} / ${sim.purchaseFault} / ${sim.beinFault} × ${sim.remaining < 0 ? '∞' : sim.remaining}',
              style: IntesharType.mono(12, color: context.status.warn, w: FontWeight.w700)),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: _holdFault,
          isExpanded: true,
          decoration: InputDecoration(labelText: s.holdFault),
          items: [for (final f in _holdFaults) DropdownMenuItem(value: f, child: Text(f))],
          onChanged: (v) => setState(() => _holdFault = v ?? 'NONE'),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: _purchaseFault,
          isExpanded: true,
          decoration: InputDecoration(labelText: s.purchaseFault),
          items: [for (final f in _purchaseFaults) DropdownMenuItem(value: f, child: Text(f))],
          onChanged: (v) => setState(() => _purchaseFault = v ?? 'NONE'),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: _beinFault,
          isExpanded: true,
          decoration: InputDecoration(labelText: s.beinFault),
          items: [for (final f in _beinFaults) DropdownMenuItem(value: f, child: Text(f))],
          onChanged: (v) => setState(() => _beinFault = v ?? 'NONE'),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<int>(
          initialValue: _times,
          decoration: InputDecoration(labelText: s.times),
          items: [for (final n in const [1, 3, 10]) DropdownMenuItem(value: n, child: Text('$n'))],
          onChanged: (v) => setState(() => _times = v ?? 1),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton(
            onPressed: _busy
                ? null
                : () => _run(() async {
                      await _repo.setFaults(hold: _holdFault, purchase: _purchaseFault, bein: _beinFault, remaining: _times);
                    }, ok: s.p('Armed', 'تم التفعيل')),
            child: Text(s.arm),
          ),
          OutlinedButton(
            onPressed: _busy ? null : () => _simRefund(s),
            child: Text(s.simRefund),
          ),
          OutlinedButton(
            onPressed: _busy ? null : () => _run(() async => _repo.resetSimulator(), ok: s.p('Reset', 'تمت إعادة الضبط')),
            child: Text(s.reset),
          ),
        ]),
        const SizedBox(height: 14),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: _simWalletType,
              isExpanded: true,
              decoration: InputDecoration(labelText: s.simWallet),
              items: [
                for (final t in _walletTypes) DropdownMenuItem(value: t, child: Text(t == 'none' ? s.simWalletNone : t)),
              ],
              onChanged: (v) => setState(() => _simWalletType = v ?? 'none'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _simWalletBalance,
              enabled: _simWalletType != 'none',
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: s.balance),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            key: const Key('simulator-wallet-set'),
            onPressed: _busy
                ? null
                : () => _run(() async {
                      await _repo.setSimulatorWallet(
                          type: _simWalletType, balance: double.tryParse(_simWalletBalance.text.trim()) ?? 0);
                    }, ok: s.p('Wallet set', 'تم ضبط المحفظة')),
            child: Text(s.simWalletSet),
          ),
        ]),
      ]),
    );
  }
}
