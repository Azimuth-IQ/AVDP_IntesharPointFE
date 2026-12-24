import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/geo/governorates.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/inventory/data/definition_repository.dart';
import 'package:inteshar/features/suppliers/data/nojoom_repository.dart';
import 'package:inteshar/features/suppliers/data/supplier_repository.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/domain/supplier_models.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_catalogue_card.dart';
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
  // Sales Nojoom never gave us an answer for.
  String get unconfirmed => p('Unconfirmed sales', 'مبيعات غير مؤكدة');
  String get unconfirmedHelp => p(
      'If Nojoom\'s answer to a sale does not reach us, the sale waits here. The system asks Nojoom again every minute, until the shop gets its code or its money back.',
      'إذا لم يصلنا رد نجوم على عملية بيع، تنتظر العملية هنا. يسأل النظام نجوم كل دقيقة حتى يصل الكود إلى المتجر أو يعود إليه المبلغ.');
  String get unconfirmedNone => p('None. Every sale is confirmed.', 'لا توجد. كل المبيعات مؤكدة.');
  String get askNow => p('Ask Nojoom now', 'اسأل نجوم الآن');
  String get askNowHelp => p('Asks right away instead of waiting for the next minute. It never buys a second card.',
      'يسأل فوراً دون انتظار الدقيقة التالية. لا يشتري بطاقة ثانية أبداً.');
  String get stillWaiting => p('Nojoom has not answered yet. The system asks again every minute.',
      'لم تُجب نجوم بعد. يعيد النظام السؤال كل دقيقة.');
  String asked(SupplierCheck r) => [
        if (r.completed > 0) p('Completed, the shop has its code: ${r.completed}', 'اكتملت ووصل الكود إلى المتجر: ${r.completed}'),
        if (r.refunded > 0) p('Money back to the shop: ${r.refunded}', 'أُعيد المبلغ إلى المتجر: ${r.refunded}'),
        if (r.needsHq > 0) p('Needs you: ${r.needsHq}', 'تحتاج قرارك: ${r.needsHq}'),
      ].join(' · ');
  String get waitingHelp => p('Waiting for Nojoom\'s answer. Settle it yourself only if Nojoom told you what happened.',
      'بانتظار رد نجوم. لا تحسمها بنفسك إلا إذا أخبرتك نجوم بما حدث.');
  String get needsYouHelp => p(
      'Nojoom charged us, but the code never arrived. Ask Nojoom for the code and enter it here, or refund the shop once Nojoom has refunded us.',
      'احتسبت نجوم البطاقة علينا ولم يصلنا الكود. اطلب الكود من نجوم وأدخله هنا، أو أعد المبلغ إلى المتجر بعد أن تعيده نجوم إلينا.');
  String get deliver => p('Enter code', 'إدخال الكود');
  String get refund => p('Refund', 'إرجاع المبلغ');
  String get codeLabel => p('Code from Nojoom', 'الكود من نجوم');
  String get refundTitle => p('Refund this sale?', 'إرجاع مبلغ هذه العملية؟');
  String get refundBody => p('The shop gets its money back and the sale is removed. Only do this once Nojoom has refunded us.',
      'يُعاد المبلغ إلى المتجر وتُحذف العملية. افعل ذلك فقط بعد أن تعيد نجوم المبلغ إلينا.');
  String get recent => p('Recent Nojoom sales', 'آخر مبيعات نجوم');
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
        'UNKNOWN' => p('Waiting for Nojoom', 'بانتظار نجوم'),
        'NEEDS_REVIEW' => p('Needs you', 'تحتاج قرارك'),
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
  NojoomCards? _catalogue; // null while Nojoom is switched off
  Map<String, String> _names = const {}; // sku → the card's name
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
      final catalogue = status.enabled ? await NojoomRepository(api).cards() : null;
      final names = catalogue != null
          ? {for (final c in catalogue.cards) c.sku: c.title}
          : {for (final d in await DefinitionRepository(api).readAll()) if (d.isLive) d.sku: d.name};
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
        _review = [...review.where((o) => !o.waiting), ...review.where((o) => o.waiting)];
        _recent = recent.take(30).toList();
        _bein = bein;
        _catalogue = catalogue;
        _names = names;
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

  /// Asks Nojoom again about the unconfirmed sales and says what came of it.
  Future<void> _askNow(_S s) async {
    setState(() => _busy = true);
    try {
      final r = await _repo.reconcile();
      await _load();
      if (!mounted) return;
      final came = s.asked(r);
      showOk(context, came.isNotEmpty ? came : _review.any((o) => o.waiting) ? s.stillWaiting : s.unconfirmedNone);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// «1 month · Basra»; the card alone when it is sold without a governorate.
  String _what(SupplierOrder o) => [
        _names[o.sku] ?? o.sku,
        if (o.governorate != null) governorateLabel(o.governorate!, Localizations.localeOf(context).languageCode),
      ].join(' · ');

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
                          _unconfirmedCard(s),
                          if (_bein.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            _beinCard(s),
                          ],
                          const SizedBox(height: 16),
                          SupplierStatementCard(onChanged: _load),
                          const SizedBox(height: 16),
                          if (_catalogue != null) ...[
                            NojoomCatalogueCard(catalogue: _catalogue!, onChanged: _load),
                            const SizedBox(height: 16),
                          ],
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
          if (st.needsHq > 0) StampPill(label: '${s.status('NEEDS_REVIEW')}: ${st.needsHq}', color: context.status.danger),
          if (st.waiting > 0) StampPill(label: '${s.status('UNKNOWN')}: ${st.waiting}', color: context.status.inFlight),
        ]),
        if (!st.enabled) ...[
          const SizedBox(height: 8),
          Text(s.off, style: IntesharType.sans(13, color: cs.onSurfaceVariant)),
        ],
        if (st.enabled) ...[
          const SizedBox(height: 10),
          _walletLine(s, st),
        ],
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

  Widget _unconfirmedCard(_S s) {
    final cs = Theme.of(context).colorScheme;
    final help = IntesharType.sans(12, color: cs.onSurfaceVariant);
    final waiting = _review.any((o) => o.waiting);
    return InkCard(
      ruleColor: _review.any((o) => !o.waiting)
          ? context.status.danger
          : waiting
              ? context.status.inFlight
              : cs.outlineVariant,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(s.unconfirmed, padding: const EdgeInsets.only(bottom: 4)),
        Text(s.unconfirmedHelp, style: help),
        const SizedBox(height: 8),
        if (_review.isEmpty)
          Text(s.unconfirmedNone, style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
        for (final o in _review) _orderTile(s, o, settle: true),
        // The button is here only while a sale is waiting: with none, there is nothing to ask about.
        if (waiting) ...[
          const SizedBox(height: 8),
          FilledButton.tonal(
            key: const ValueKey('supplier-ask-now'),
            onPressed: _busy ? null : () => _askNow(s),
            child: Text(s.askNow),
          ),
          const SizedBox(height: 4),
          Text(s.askNowHelp, style: help),
        ],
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

  Widget _orderTile(_S s, SupplierOrder o, {bool settle = false}) {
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
            child: Text(_what(o),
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
        if (settle)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(o.waiting ? s.waitingHelp : s.needsYouHelp, style: IntesharType.sans(13, color: cs.onSurface)),
          )
        else if (o.resolution != null || o.responseMessage != null)
          Text(o.resolution ?? o.responseMessage!, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        if (settle && o.needsHq)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            // A waiting sale settles itself, so its two buttons stay quiet.
            child: Wrap(spacing: 8, children: [
              for (final (label, act) in [(s.deliver, _deliver), (s.refund, _refund)])
                if (o.waiting)
                  TextButton(onPressed: _acting.contains(o.id) ? null : () => act(s, o), child: Text(label))
                else
                  OutlinedButton(onPressed: _acting.contains(o.id) ? null : () => act(s, o), child: Text(label)),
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

  Widget _recentCard(_S s) {
    final cs = Theme.of(context).colorScheme;
    return InkCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(s.recent),
        const SizedBox(height: 6),
        if (_recent.isEmpty)
          Text(s.p('No Nojoom sales yet.', 'لا توجد مبيعات نجوم بعد.'), style: IntesharType.sans(14, color: cs.onSurface))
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
