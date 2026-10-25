import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/suppliers/data/credit_repository.dart';
import 'package:inteshar/features/suppliers/domain/supplier_models.dart';
import 'package:inteshar/shared/widgets/app_snackbar.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/responsive.dart';

class _S {
  final bool ar;
  const _S(this.ar);
  factory _S.of(BuildContext c) => _S(Localizations.localeOf(c).languageCode == 'ar');
  String p(String en, String arT) => ar ? arT : en;

  String get eyebrow => p('Balance', 'الرصيد');
  String get title => p('Nojoom credit', 'دين نجوم الرابعة');
  String get subtitle => p('Nojoom cards are paid monthly: each sale adds to a debt up to the limit set by the level above',
      'بطاقات نجوم تُدفع شهرياً: كل بيع يُضاف إلى الدين حتى الحد الذي يضعه المستوى الأعلى');
  String get mine => p('Your account', 'حسابك');
  String owes(String owed, String limit) => p('You owe $owed of a $limit limit', 'عليك $owed من حدّ $limit');
  String left(String v) => p('$v left to sell', 'متبقٍ للبيع $v');
  String get noLimit => p('No limit set yet — Nojoom cards cannot be sold until your agent sets one.',
      'لم يُحدَّد حدّ بعد — لا يمكن بيع بطاقات نجوم حتى يضع وكيلك حداً.');
  String get children => p('Your accounts', 'حساباتك');
  String get childrenHelp => p('Set how much each account may owe, and record what it paid you.',
      'حدّد كم يمكن لكل حساب أن يدين، وسجّل ما دفعه لك.');
  String get none => p('No sub-accounts.', 'لا توجد حسابات تابعة.');
  String get setLimit => p('Set limit', 'تحديد الحد');
  String get payment => p('Record payment', 'تسجيل دفعة');
  String get statement => p('Statement', 'كشف الحساب');
  String get limitLabel => p('Credit limit', 'حدّ الدين');
  String get amountLabel => p('Amount paid', 'المبلغ المدفوع');
  String get noteLabel => p('Note (optional)', 'ملاحظة (اختياري)');
  String get save => p('Save', 'حفظ');
  String get cancel => p('Cancel', 'إلغاء');
  String get thisMonth => p('This month', 'هذا الشهر');
  String get sales => p('Sales', 'مبيعات');
  String get refunds => p('Refunds', 'مرتجعات');
  String get payments => p('Payments', 'مدفوعات');
  String get earned => p('Owed to you', 'مستحق لك');
  String get margin => p('You keep', 'ربحك');
  String get earnedHelp => p(
      'Owed to you: what your accounts owe you for this month\'s Nojoom sales. You keep: that minus what you owe for the same cards.',
      'مستحق لك: ما تدين به حساباتك لك عن مبيعات نجوم هذا الشهر. ربحك: هذا المبلغ مطروحاً منه ما تدين به أنت عن البطاقات نفسها.');
  String type(String t) => switch (t) {
        'SALE' => p('Sale', 'بيع'),
        'REFUND' => p('Refund', 'إرجاع'),
        'PAYMENT' => p('Payment', 'دفعة'),
        'LIMIT' => p('Limit set', 'تحديد حد'),
        _ => t,
      };
}

/// Post-paid Nojoom credit (`/hq/credit`, `/agent1/credit`, `/agent2/credit`,
/// `/store/credit`). A shop sees its own debt; every level above also manages the
/// limits and payments of its direct sub-accounts. HQ has no limit of its own: it
/// owes Nojoom, which bills Inteshar on the 1st of each month.
class CreditPage extends ConsumerStatefulWidget {
  const CreditPage({super.key});

  @override
  ConsumerState<CreditPage> createState() => _CreditPageState();
}

class _CreditPageState extends ConsumerState<CreditPage> {
  CreditAccount? _mine;
  List<CreditAccount> _children = const [];
  Object? _error;
  bool _loading = true;
  final Set<String> _saving = {};

  CreditRepository get _repo => CreditRepository(ref.read(apiClientProvider));

  EntityType? get _type {
    final auth = ref.read(authStateProvider).valueOrNull;
    return auth is AuthAuthenticated ? auth.entity.type : null;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final isHq = _type == EntityType.INTESHAR;
      final mine = isHq ? null : await _repo.account();
      final children = _type == EntityType.STORE ? const <CreditAccount>[] : await _repo.children();
      if (!mounted) return;
      setState(() {
        _mine = mine;
        _children = children;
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

  @override
  Widget build(BuildContext context) {
    final s = _S.of(context);
    return MaxWidthBox(
      child: Column(children: [
        PageHeader(eyebrow: s.eyebrow, title: s.title, subtitle: s.subtitle),
        Expanded(
          child: _loading && _mine == null && _children.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? ErrorState(error: _error!, onRetry: _load)
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 32),
                        children: [
                          if (_mine != null) ...[_mineCard(s, _mine!), const SizedBox(height: 16)],
                          if (_type != EntityType.STORE) _childrenCard(s),
                        ],
                      ),
                    ),
        ),
      ]),
    );
  }

  Widget _meter(CreditAccount a) {
    final cs = Theme.of(context).colorScheme;
    final ratio = a.limit <= 0 ? (a.owed > 0 ? 1.0 : 0.0) : (a.owed / a.limit).clamp(0.0, 1.0);
    final color = ratio >= 0.9 ? context.status.danger : (ratio >= 0.7 ? context.status.warn : context.tones.brand);
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(value: ratio, minHeight: 6, color: color, backgroundColor: cs.surfaceContainerHighest),
    );
  }

  Widget _mineCard(_S s, CreditAccount a) {
    final cs = Theme.of(context).colorScheme;
    return InkCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(s.mine),
        const SizedBox(height: 8),
        Text(s.owes(Formatters.iqdOf(context, a.owed), Formatters.iqdOf(context, a.limit)),
            style: IntesharType.sans(16, color: cs.onSurface, w: FontWeight.w800)),
        const SizedBox(height: 8),
        _meter(a),
        const SizedBox(height: 6),
        Text(a.limit <= 0 ? s.noLimit : s.left(Formatters.iqdOf(context, a.available)),
            style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(onPressed: () => _showStatement(s, a), child: Text(s.statement)),
        ),
      ]),
    );
  }

  Widget _childrenCard(_S s) {
    final cs = Theme.of(context).colorScheme;
    return InkCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionLabel(s.children),
        const SizedBox(height: 4),
        Text(s.childrenHelp, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        const SizedBox(height: 8),
        if (_children.isEmpty) Text(s.none, style: IntesharType.sans(14, color: cs.onSurface)),
        for (final c in _children)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.entityName.isEmpty ? c.entityId : c.entityName,
                  style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700)),
              const SizedBox(height: 2),
              Text('${Formatters.iqdOf(context, c.owed)} / ${Formatters.iqdOf(context, c.limit)}',
                  style: IntesharType.mono(12, color: cs.onSurfaceVariant, w: FontWeight.w700)),
              const SizedBox(height: 6),
              _meter(c),
              Wrap(spacing: 4, children: [
                TextButton(onPressed: _saving.contains(c.entityId) ? null : () => _setLimit(s, c), child: Text(s.setLimit)),
                TextButton(
                    onPressed: _saving.contains(c.entityId) || c.owed <= 0 ? null : () => _payment(s, c),
                    child: Text(s.payment)),
                TextButton(onPressed: () => _showStatement(s, c), child: Text(s.statement)),
              ]),
            ]),
          ),
      ]),
    );
  }

  Future<({double amount, String note})?> _askAmount(_S s, {required String title, required String label, double? initial, bool withNote = false}) {
    final ctrl = TextEditingController(text: initial == null ? '' : Formatters.money(initial));
    final note = TextEditingController();
    return showDialog<({double amount, String note})>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: const [ThousandsInputFormatter()],
            decoration: InputDecoration(labelText: label, suffixText: Formatters.currencyUnit(Localizations.localeOf(ctx).languageCode)),
          ),
          if (withNote) TextField(controller: note, decoration: InputDecoration(labelText: s.noteLabel)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.cancel)),
          FilledButton(
            onPressed: () {
              final v = parseAmount(ctrl.text);
              if (v == null || v < 0) return;
              Navigator.pop(ctx, (amount: v.toDouble(), note: note.text.trim()));
            },
            child: Text(s.save),
          ),
        ],
      ),
    );
  }

  Future<void> _setLimit(_S s, CreditAccount c) async {
    final v = await _askAmount(s, title: '${s.setLimit} · ${c.entityName}', label: s.limitLabel, initial: c.limit);
    if (v == null || !mounted) return;
    await _act(c.entityId, () => _repo.setLimit(c.entityId, v.amount), s.p('Limit saved', 'تم حفظ الحد'));
  }

  Future<void> _payment(_S s, CreditAccount c) async {
    final v = await _askAmount(s, title: '${s.payment} · ${c.entityName}', label: s.amountLabel, withNote: true);
    if (v == null || v.amount <= 0 || !mounted) return;
    await _act(c.entityId, () => _repo.recordPayment(c.entityId, v.amount, note: v.note), s.p('Payment recorded', 'تم تسجيل الدفعة'));
  }

  Future<void> _act(String id, Future<void> Function() action, String ok) async {
    setState(() => _saving.add(id));
    try {
      await action();
      if (mounted) showOk(context, ok);
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving.remove(id));
    }
  }

  Future<void> _showStatement(_S s, CreditAccount a) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _StatementSheet(
        s: s,
        name: a.entityName,
        load: () => _repo.statement(entityId: a.entityId),
      ),
    );
  }
}

class _StatementSheet extends StatefulWidget {
  final _S s;
  final String name;
  final Future<CreditStatement> Function() load;
  const _StatementSheet({required this.s, required this.name, required this.load});

  @override
  State<_StatementSheet> createState() => _StatementSheetState();
}

class _StatementSheetState extends State<_StatementSheet> {
  late final Future<CreditStatement> _future = widget.load();

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: FutureBuilder<CreditStatement>(
          future: _future,
          builder: (context, snap) {
            if (snap.hasError) return ErrorState(error: snap.error!, onRetry: () => setState(() {}));
            if (!snap.hasData) return const SizedBox(height: 200, child: Center(child: CircularProgressIndicator()));
            final st = snap.data!;
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${s.statement} · ${widget.name} · ${s.thisMonth}',
                  style: IntesharType.sans(16, color: cs.onSurface, w: FontWeight.w800)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                StampPill(label: '${s.sales} ${Formatters.iqdOf(context, st.sales)}', color: context.tones.brand),
                StampPill(label: '${s.payments} ${Formatters.iqdOf(context, st.payments)}', color: context.status.success),
                if (st.refunds > 0) StampPill(label: '${s.refunds} ${Formatters.iqdOf(context, st.refunds)}', color: context.status.neutral),
                if (st.earned != null && st.earned! > 0)
                  StampPill(label: '${s.earned} ${Formatters.iqdOf(context, st.earned!)}', color: context.tones.brand),
                if (st.margin != null && (st.earned ?? 0) > 0)
                  StampPill(
                    label: '${s.margin} ${Formatters.iqdOf(context, st.margin!)}',
                    color: st.margin! >= 0 ? context.status.success : context.status.danger,
                  ),
              ]),
              if (st.earned != null && st.earned! > 0) ...[
                const SizedBox(height: 6),
                Text(s.earnedHelp, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
              ],
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.5),
                child: ListView(shrinkWrap: true, children: [
                  for (final r in st.rows)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(s.type(r.type), style: IntesharType.sans(13, color: cs.onSurface, w: FontWeight.w700)),
                      subtitle: Text(
                        [if (r.at != null) Formatters.dateTime(r.at!), if (r.note != null && r.note!.isNotEmpty) r.note!].join(' · '),
                        style: IntesharType.sans(12, color: cs.onSurfaceVariant),
                      ),
                      trailing: Text(
                        r.type == 'LIMIT' ? Formatters.iqdOf(context, r.amount) : '${r.amount > 0 ? '+' : ''}${Formatters.money(r.amount)}',
                        style: IntesharType.mono(13, color: cs.onSurface, w: FontWeight.w700),
                      ),
                    ),
                ]),
              ),
            ]);
          },
        ),
      ),
    );
  }
}
