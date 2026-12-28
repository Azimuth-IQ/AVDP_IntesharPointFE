import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/core/geo/governorates.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/suppliers/data/nojoom_repository.dart';
import 'package:inteshar/features/suppliers/data/supplier_repository.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/domain/supplier_models.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_moves_sheet.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_widgets.dart';
import 'package:inteshar/shared/widgets/app_snackbar.dart';
import 'package:inteshar/shared/widgets/confirm_dialog.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';
import 'package:inteshar/shared/widgets/responsive.dart';

/// The words of the sales that need HQ, and of the test supplier. The rest are in [NojoomStrings].
class _S {
  final bool ar;
  const _S(this.ar);
  factory _S.of(BuildContext c) => _S(Localizations.localeOf(c).languageCode == 'ar');
  String p(String en, String arT) => ar ? arT : en;

  String get simWallet => p('Test wallet', 'محفظة تجريبية');
  String get simWalletNone => p('No wallet', 'بلا محفظة');
  String get simWalletSet => p('Set wallet', 'ضبط المحفظة');
  String get balance => p('Balance', 'الرصيد');
  // Sales Al-Rabiaa never gave us an answer for.
  String get unconfirmed => p('Unconfirmed sales', 'مبيعات غير مؤكدة');
  String get unconfirmedHelp => p(
      'If Al-Rabiaa\'s answer to a sale does not reach us, the sale waits here. The system asks again every minute, until the shop gets its code or its money back.',
      'إذا لم يصلنا رد الرابعة على عملية بيع، تنتظر العملية هنا. يعيد النظام السؤال كل دقيقة حتى يصل الكود إلى المتجر أو يعود إليه المبلغ.');
  String get unconfirmedNone => p('None. Every sale is confirmed.', 'لا توجد. كل المبيعات مؤكدة.');
  String get askNow => p('Ask Al-Rabiaa now', 'اسأل الرابعة الآن');
  String get askNowHelp => p('Asks right away instead of waiting for the next minute. It never buys a second card.',
      'يسأل فوراً دون انتظار الدقيقة التالية. لا يشتري بطاقة ثانية أبداً.');
  String get stillWaiting => p('Al-Rabiaa has not answered yet. The system asks again every minute.',
      'لم تُجب الرابعة بعد. يعيد النظام السؤال كل دقيقة.');
  String asked(SupplierCheck r) => [
        if (r.completed > 0) p('Completed, the shop has its code: ${r.completed}', 'اكتملت ووصل الكود إلى المتجر: ${r.completed}'),
        if (r.refunded > 0) p('Money back to the shop: ${r.refunded}', 'أُعيد المبلغ إلى المتجر: ${r.refunded}'),
        if (r.needsHq > 0) p('Needs you: ${r.needsHq}', 'تحتاج قرارك: ${r.needsHq}'),
      ].join(' · ');
  String get waitingHelp => p('Waiting for Al-Rabiaa\'s answer. Settle it yourself only if Al-Rabiaa told you what happened.',
      'بانتظار رد الرابعة. لا تحسمها بنفسك إلا إذا أخبرتك الرابعة بما حدث.');
  String get needsYouHelp => p(
      'Al-Rabiaa charged us, but the code never arrived. Ask them for the code and enter it here, or refund the shop once they have refunded us.',
      'احتسبت الرابعة البطاقة علينا ولم يصلنا الكود. اطلب الكود منها وأدخله هنا، أو أعد المبلغ إلى المتجر بعد أن تعيده إلينا.');
  String get deliver => p('Enter code', 'إدخال الكود');
  String get refund => p('Refund', 'إرجاع المبلغ');
  String get codeLabel => p('Code from Al-Rabiaa', 'الكود من الرابعة');
  String get refundTitle => p('Refund this sale?', 'إرجاع مبلغ هذه العملية؟');
  String get refundBody => p('The shop gets its money back and the sale is removed. Only do this once Al-Rabiaa has refunded us.',
      'يُعاد المبلغ إلى المتجر وتُحذف العملية. افعل ذلك فقط بعد أن تعيد الرابعة المبلغ إلينا.');
  String get recent => p('Recent sales', 'آخر المبيعات');
  String get sim => p('Simulator faults', 'أعطال المحاكي');
  String get simHelp => p('Make the next supplier calls fail on purpose, to see how the POS and the review list behave.',
      'اجعل الطلبات القادمة للمورّد تفشل عمداً لتجربة سلوك نقطة البيع وقائمة المراجعة.');
  String get holdFault => p('On reserve', 'عند الحجز');
  String get purchaseFault => p('On purchase', 'عند الشراء');
  String get beinFault => p('BeIN subscription', 'اشتراك BeIN');
  String get simRefund => p('Refund a card (as Al-Rabiaa)', 'إرجاع بطاقة (كأنها الرابعة)');
  String get cardIdLabel => p('Al-Rabiaa\'s card number', 'رقم البطاقة لدى الرابعة');
  String get bein => p('BeIN follow-up', 'متابعة BeIN');
  String get beinHelp => p(
      'BeIN Premium cards whose subscription failed or is still pending. The card was sold; take a failed one up with Al-Rabiaa.',
      'بطاقات BeIN Premium لم يتفعّل اشتراكها أو ما زال قيد التفعيل. البطاقة مُباعة؛ تابع الفاشلة مع الرابعة.');
  String beinStatus(String v) => switch (v) {
        'success' => p('BeIN active', 'BeIN مفعّل'),
        'pending' => p('BeIN pending', 'BeIN قيد التفعيل'),
        'failed' => p('BeIN failed', 'BeIN لم يتفعّل'),
        _ => v,
      };
  String get simDown => p('Answer nothing at all', 'لا تُجب إطلاقاً');
  String get times => p('For the next', 'للطلبات القادمة');
  String get arm => p('Arm', 'تفعيل');
  String get reset => p('Reset simulator', 'إعادة ضبط المحاكي');
  String simState(int sold, int holds) => p('Sold $sold · open reservations $holds', 'مُباع $sold · حجوزات مفتوحة $holds');
  String status(String s) => switch (s) {
        'SUCCEEDED' => p('Sold', 'تم البيع'),
        'FAILED' => p('Failed · refunded', 'فشل · أُعيد المبلغ'),
        'UNKNOWN' => p('Waiting for Al-Rabiaa', 'بانتظار الرابعة'),
        'NEEDS_REVIEW' => p('Needs you', 'تحتاج قرارك'),
        'REFUNDED' => p('Sold · refunded by Al-Rabiaa', 'مُباعة · أرجعتها الرابعة'),
        'SENT' || 'HELD' || 'CREATED' => p('In progress', 'قيد التنفيذ'),
        _ => s,
      };
}

/// The first tab of HQ's Al-Rabiaa page (PROD-133): HQ's inventory — its wallet — the connection and whether it
/// answers, the sales that need HQ, and, on a test server, the test supplier.
class NojoomOverviewView extends ConsumerStatefulWidget {
  /// Opens another tab of the page.
  final void Function(String tab) onOpenTab;
  const NojoomOverviewView({super.key, required this.onOpenTab});

  @override
  ConsumerState<NojoomOverviewView> createState() => _NojoomOverviewViewState();
}

class _NojoomOverviewViewState extends ConsumerState<NojoomOverviewView> {
  SupplierStatus? _status;
  List<SupplierOrder> _review = const [];
  List<SupplierOrder> _recent = const [];
  List<SupplierOrder> _bein = const [];
  Map<String, String> _names = const {}; // sku → the card's name
  SimulatorState? _sim;
  Object? _error;
  bool _loading = true;
  bool _busy = false;
  final Set<String> _acting = {};

  SupplierRepository get _repo => SupplierRepository(ref.read(apiClientProvider));

  /// Every HQ admin reads this page; each button is for those who hold its section.
  bool _can(Capability section) => ref.read(authStateProvider).signedIn?.can({section}) ?? false;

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
      final status = await _repo.status();
      final review = await _repo.orders(status: 'REVIEW');
      final recent = await _repo.orders();
      final bein = await _repo.orders(status: 'BEIN');
      final cards = (await NojoomRepository(ref.read(apiClientProvider)).cards()).cards;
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
        _names = {for (final c in cards) c.sku: c.title};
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

  /// A change of the connection or the wallet's figures: the server answers with the status as it is now.
  Future<void> _set(Future<SupplierStatus> Function() change, String Function(SupplierStatus) said) async {
    setState(() => _busy = true);
    try {
      final now = await change();
      if (!mounted) return;
      setState(() => _status = now);
      showOk(context, said(now));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Asks Al-Rabiaa again about the unconfirmed sales and says what came of it.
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
    final n = NojoomStrings.of(context);
    final s = _S.of(context);
    final st = _status;
    if (_loading && st == null) return const Center(child: CircularProgressIndicator());
    if (st == null) return ErrorState(error: _error!, onRetry: _load);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 32),
        children: [
          AdaptiveColumns(
            minColumnWidth: 400,
            maxColumns: 2,
            spacing: 16,
            children: [_inventoryCard(n, st), _connectionCard(n, st)],
          ),
          const SizedBox(height: 16),
          _unconfirmedCard(s),
          if (_bein.isNotEmpty) ...[const SizedBox(height: 16), _beinCard(s)],
          const SizedBox(height: 16),
          _recentCard(s),
          if (_sim != null) ...[const SizedBox(height: 16), _simulatorCard(s)],
        ],
      ),
    );
  }

  // ── HQ's inventory ─────────────────────────────────────────────────────────

  /// HQ's wallet as its inventory (the owner, 25 and 26 Dec): what it is worth, what the main agents hold of it and what
  /// is left to give; under it the two wallets, of which HQ chooses the one that counts.
  Widget _inventoryCard(NojoomStrings s, SupplierStatus st) {
    final cs = Theme.of(context).colorScheme;
    final a = st.amount;
    final small = IntesharType.sans(13, color: cs.onSurfaceVariant);
    final trouble = a.walletUnreadable || a.canGive < 0 || st.walletStopsSales;
    final refusedAt = st.walletEmptyAt;
    final refusedLately = refusedAt != null && DateTime.now().difference(refusedAt) < const Duration(hours: 24);
    String money(double v) => Formatters.iqdOf(context, v);
    final mayGive = _can(Capability.CREATE_TRANSACTIONS);
    return InkCard(
      key: const ValueKey('nojoom-inventory'),
      ruleColor: trouble ? context.status.danger : (st.walletLow ? context.status.warn : null),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(
          s.inventory,
          padding: EdgeInsets.zero,
          trailing: st.walletLow ? StampPill(label: s.walletLow, color: context.status.danger) : null,
        ),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(nojoomWorth(context, a),
              key: const ValueKey('nojoom-worth'),
              style: IntesharType.mono(28, color: trouble ? context.status.danger : cs.onSurface, w: FontWeight.w800)),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 24, runSpacing: 8, children: [
          NojoomFigure(s.withAgents, money(a.withAgents)),
          NojoomFigure(s.canGive, money(a.canGive), color: a.canGive < 0 ? context.status.danger : null),
        ]),
        const SizedBox(height: 12),
        nojoomWalletNote(context, a) ?? Text(s.inventoryHelp(a.typed), style: small),
        if (refusedLately) ...[
          const SizedBox(height: 6),
          NojoomNote(s.walletRefused(Formatters.dateTime(refusedAt), atSupplier: st.emptyAtSupplier), color: context.status.danger),
        ],
        const SizedBox(height: 16),
        _wallets(s, st, mayGive),
        const SizedBox(height: 8),
        Text(st.lowBelow == null ? s.lowAlertNone(a.typed) : s.lowAlertAt(money(st.lowBelow!)), style: small),
        Wrap(spacing: 4, children: [
          if (mayGive)
            TextButton(
              key: const ValueKey('nojoom-set-low'),
              onPressed: _busy ? null : () => _askLow(s, st.lowBelow),
              child: Text(s.lowAlert),
            ),
          TextButton(onPressed: () => widget.onOpenTab('agents'), child: Text(s.tabAgents)),
          TextButton(
            key: const ValueKey('nojoom-wallet-moves'),
            onPressed: () => showNojoomMoves(context,
                title: s.inventory,
                named: true,
                load: (from, to) => NojoomRepository(ref.read(apiClientProvider)).moves(from: from, to: to)),
            child: Text(s.moves),
          ),
        ]),
      ]),
    );
  }

  /// The amount HQ types and our wallet at Al-Rabiaa side by side, the one that counts marked. Only HQ changes which
  /// (the owner, 26 Dec: «manual not automatic»), and Al-Rabiaa's only while it says how much can be sold.
  /// While it gives our account no amount there is nothing to choose: the number above is what HQ typed, and only its
  /// buttons are here (Ahmed, 28 Dec, asked why the second one can't be picked). The choice comes with its amount.
  Widget _wallets(NojoomStrings s, SupplierStatus st, bool mayGive) {
    final cs = Theme.of(context).colorScheme;
    final a = st.amount;
    final small = IntesharType.sans(13, color: cs.onSurfaceVariant);
    final (theirs, why) = a.isLimited
        ? (Formatters.iqdOf(context, a.walletBalance ?? 0), null)
        : a.walletType != null
            ? (Formatters.iqdOf(context, a.walletBalance ?? 0), s.theirsOpen)
            : (null, a.walletReadAt == null ? s.neverAsked : s.theirsNone);
    Widget line(bool typed, String? amount, List<String> under, {bool enabled = true}) => RadioListTile<bool>(
          key: ValueKey(typed ? 'nojoom-use-typed' : 'nojoom-use-theirs'),
          value: typed,
          enabled: enabled && mayGive && !_busy,
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(s.walletName(typed), style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
          subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (amount != null) Text(amount, style: IntesharType.mono(14, color: cs.onSurface, w: FontWeight.w700)),
            for (final u in under) Text(u, style: small),
          ]),
        );
    final change = Wrap(spacing: 8, runSpacing: 8, children: [
      FilledButton.tonal(
        key: const ValueKey('nojoom-wallet-add'),
        onPressed: _busy ? null : () => _askAdd(s),
        child: Text(s.add),
      ),
      OutlinedButton(
        key: const ValueKey('nojoom-wallet-off'),
        onPressed: _busy || _mayTakeOff(a) <= 0 ? null : () => _askTakeOff(s, _mayTakeOff(a)),
        child: Text(s.takeOff),
      ),
    ]);
    if (a.typed && theirs == null) return mayGive ? change : const SizedBox.shrink();
    return RadioGroup<bool>(
      groupValue: a.typed,
      onChanged: (typed) => typed == null || typed == a.typed ? null : _askUse(s, a, typed),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(s.whichWallet, style: small.copyWith(fontWeight: FontWeight.w700)),
        line(true, Formatters.iqdOf(context, a.typedLeft), const []),
        if (mayGive) Padding(padding: const EdgeInsetsDirectional.only(start: 40, bottom: 4), child: change),
        line(false, theirs, [
          ?why,
          if (theirs != null && a.walletReadAt != null) s.readAt(Formatters.dateTime(a.walletReadAt!)),
          if ((st.walletHeldCards ?? 0) > 0) s.walletHeld(st.walletHeldCards!, Formatters.iqdOf(context, st.walletHeld ?? 0)),
        ], enabled: why == null),
      ]),
    );
  }

  /// What can come off the amount HQ typed: all that is left, but not what the main agents hold of it while it counts.
  static double _mayTakeOff(NojoomHq a) => a.typed && a.canGive < a.typedLeft ? a.canGive : a.typedLeft;

  Future<void> _askAdd(NojoomStrings s) async {
    final amount = (await askNojoomAmount(context, title: s.addTitle, help: s.addHelp, confirm: s.add))?.amount;
    if (amount == null || !mounted) return;
    await _set(() => _repo.addToWallet(amount), (_) => s.added(Formatters.iqdOf(context, amount)));
  }

  Future<void> _askTakeOff(NojoomStrings s, double most) async {
    final amount = (await askNojoomAmount(context,
            title: s.takeOffTitle, help: s.takeOffHelp(Formatters.iqdOf(context, most)), confirm: s.takeOff))
        ?.amount;
    if (amount == null || !mounted) return;
    await _set(() => _repo.takeOffWallet(amount), (_) => s.tookOff(Formatters.iqdOf(context, amount)));
  }

  /// Before the other wallet counts: what HQ's inventory becomes, and what is missing when the main agents hold more.
  Future<void> _askUse(NojoomStrings s, NojoomHq a, bool typed) async {
    final worth = typed ? a.typedLeft : a.walletBalance ?? 0;
    String money(double v) => Formatters.iqdOf(context, v);
    final yes = await showConfirm(
      context,
      title: s.useTitle(typed),
      body: [
        s.useBody(money(worth)),
        if (a.withAgents > worth) s.useShort(money(a.withAgents), money(a.withAgents - worth)),
      ].join('\n\n'),
      confirmLabel: s.useIt,
    );
    if (!yes || !mounted) return;
    await _set(() => _repo.useWallet(typed: typed), (_) => s.saved);
  }

  Future<void> _askLow(NojoomStrings s, double? now) async {
    final v = await askNojoomAmount(context,
        title: s.lowAlert, help: s.emptyRemoves, initial: now, emptyIsNone: true);
    if (v == null || !mounted) return;
    await _set(() => _repo.setLowBelow(v.amount), (_) => s.saved);
  }

  // ── The connection ─────────────────────────────────────────────────────────

  /// HQ's switch, whether Al-Rabiaa answers, and how selling went in the last day.
  Widget _connectionCard(NojoomStrings s, SupplierStatus st) {
    final cs = Theme.of(context).colorScheme;
    final small = IntesharType.sans(13, color: cs.onSurfaceVariant);
    final tone = !st.connected
        ? context.status.neutral
        : st.down
            ? context.status.danger
            : context.status.success;
    String at(DateTime t) => Formatters.dateTime(t);
    return InkCard(
      key: const ValueKey('nojoom-connection'),
      ruleColor: st.connected && !st.down ? null : tone,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(s.connection, padding: EdgeInsets.zero),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          StampPill(label: st.connected ? s.connected : s.disconnected, color: st.connected ? context.status.success : context.status.neutral),
          if (st.simulated) StampPill(label: s.testSupplier, color: context.status.warn),
        ]),
        const SizedBox(height: 10),
        if (!st.connected)
          NojoomNote(
            st.connectionChangedAt == null
                ? s.disconnectedHelp
                : s.disconnectedBy(st.connectionChangedBy ?? s.typeLabel('INTESHAR'), at(st.connectionChangedAt!)),
            icon: Icons.link_off,
            color: cs.onSurface,
          )
        else if (st.down) ...[
          NojoomNote(s.notAnswering(at(st.downSince!)), key: const ValueKey('nojoom-down'), color: context.status.danger),
          const SizedBox(height: 4),
          Text(s.notAnsweringHelp, style: small.copyWith(color: cs.onSurface)),
        ] else
          NojoomNote(st.okAt == null ? s.neverAsked : s.answering,
              icon: Icons.check_circle_outline, color: st.okAt == null ? cs.onSurfaceVariant : context.status.success),
        if (st.checkedAt != null) ...[
          const SizedBox(height: 4),
          Text(s.asked(at(st.checkedAt!), st.connected && st.down ? null : st.latencyMs), style: small),
        ],
        if (st.connected && st.down && (st.lastError ?? '').isNotEmpty) Text(st.lastError!, style: small),
        if (!st.simulated && !st.keySet) ...[
          const SizedBox(height: 6),
          NojoomNote(s.noKey, color: context.status.danger),
        ],
        if (st.keyPrefix != null) Text(s.key(st.keyPrefix!), style: small),
        const SizedBox(height: 12),
        Wrap(spacing: 24, runSpacing: 8, children: [
          NojoomFigure(s.cardsOnSale, '${st.cardsOnSale}'),
          NojoomFigure(s.soldLastDay, '${st.soldLastDay}'),
          NojoomFigure(s.failedLastDay, '${st.failedLastDay}', color: st.failedLastDay > 0 ? context.status.warn : null),
        ]),
        if (st.lastFailedAt != null) ...[
          const SizedBox(height: 6),
          Text(s.lastFailure(at(st.lastFailedAt!), st.lastFailure), style: small),
        ],
        if (st.losses > 0) ...[
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: NojoomNote(s.losing(st.losses), color: context.status.danger)),
            TextButton(
              key: const ValueKey('nojoom-see-losses'),
              onPressed: () => widget.onOpenTab('prices'),
              child: Text(s.seePrices),
            ),
          ]),
        ],
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.tonal(
            key: const ValueKey('nojoom-test'),
            onPressed: _busy ? null : () => _testNow(s),
            child: Text(s.test),
          ),
          if (_can(Capability.MANAGE_CATALOG))
            OutlinedButton(
              key: const ValueKey('nojoom-connect'),
              onPressed: _busy ? null : () => _connect(s, !st.connected),
              child: Text(st.connected ? s.disconnect : s.connect),
            ),
        ]),
      ]),
    );
  }

  Future<void> _testNow(NojoomStrings s) async {
    setState(() => _busy = true);
    try {
      final now = await _repo.test();
      if (!mounted) return;
      setState(() => _status = now);
      now.down ? showError(context, s.testFailed) : showOk(context, s.testOk);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connect(NojoomStrings s, bool on) async {
    final yes = await showConfirm(
      context,
      title: on ? s.connectTitle : s.disconnectTitle,
      body: on ? s.connectBody : s.disconnectBody,
      confirmLabel: on ? s.connect : s.disconnect,
      destructive: !on,
    );
    if (!yes || !mounted) return;
    await _set(() => _repo.setConnected(on), (now) => now.connected ? s.connected : s.disconnected);
  }

  // ── Sales that need HQ ─────────────────────────────────────────────────────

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
    // What went wrong stays under a sale that ended without a card, not under one that worked in the end. The mark of a
    // sale Al-Rabiaa refunded says it all.
    final note = switch (o.status) {
      'REFUNDED' => null,
      'SUCCEEDED' => o.resolution,
      _ => o.resolution ?? o.responseMessage,
    };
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
        // On a line of its own: an Arabic name in an English line turns the date and the price after it around.
        if (o.sellerName != null || o.operatorPhone != null)
          OwnDirectionText([o.sellerName, o.operatorPhone].nonNulls.join(' · '), style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        Text(
          [
            if (o.createdAt != null) Formatters.dateTime(o.createdAt!),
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
        else if (note != null)
          Text(NojoomStrings.of(context).ended(note), style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        if (settle && o.needsHq && _can(Capability.MANAGE_CATALOG))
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
        ok: s.p('Code saved — the shop can reprint the sale', 'تم حفظ الكود — يمكن للمتجر إعادة طباعة العملية'));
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
          Text(s.p('No sales yet.', 'لا توجد مبيعات بعد.'), style: IntesharType.sans(14, color: cs.onSurface))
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
  bool _down = false;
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
        ok: s.p('Refunded on Al-Rabiaa\'s side. Read their list again under Accounts.', 'أُرجعت لدى الرابعة. اقرأ كشفها من جديد في «الحسابات».'));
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
        if (sim.down) Text(s.simDown, style: IntesharType.sans(12, color: context.status.danger, w: FontWeight.w700)),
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
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.simDown),
          value: _down,
          onChanged: (v) => setState(() => _down = v),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton(
            onPressed: _busy
                ? null
                : () => _run(() async {
                      await _repo.setFaults(
                          hold: _holdFault, purchase: _purchaseFault, bein: _beinFault, remaining: _times, down: _down);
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
