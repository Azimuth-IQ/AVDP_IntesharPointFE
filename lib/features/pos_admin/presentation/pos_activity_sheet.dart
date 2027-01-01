import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/error_mapper.dart';
import 'package:inteshar/core/files/report_export.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/pos_admin/data/pos_admin_repository.dart';
import 'package:inteshar/features/pos_admin/domain/pos_activity.dart';

/// PROD-059 (client, 3 Dec; approved spec «وكيل رئيسي» A6): «سجل الحركة» of one shop — sign-ins and sign-outs,
/// balance received or taken back, every card drawn and the running balance — newest first, with a type filter,
/// a date range and an Excel export.
Future<void> showPosActivitySheet(BuildContext context, {required String storeId, required String storeName}) {
  final narrow = MediaQuery.sizeOf(context).width < 700;
  return showDialog<void>(
    context: context,
    builder: (dialog) => narrow
        ? Dialog.fullscreen(child: PosActivityView(storeId: storeId, storeName: storeName))
        : Dialog(
            insetPadding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760, maxHeight: 820),
              child: PosActivityView(storeId: storeId, storeName: storeName),
            ),
          ),
  );
}

class _A {
  final bool ar;
  const _A(this.ar);
  String p(String en, String a) => ar ? a : en;
  String get title => p('Activity log', 'سجل الحركة');
  String get balanceNow => p('Balance now', 'الرصيد الحالي');
  String get all => p('All', 'الكل');
  String get auth => p('Sign-in & out', 'الدخول والخروج');
  String get money => p('Balance', 'الرصيد');
  String get sales => p('Cards drawn', 'سحب الكروت');
  String get allDates => p('All dates', 'كل التواريخ');
  String get more => p('Load more', 'عرض المزيد');
  String get export => p('Export', 'تصدير');
  String get empty => p('Nothing in this period', 'لا توجد حركة في هذه المدة');
  String get balanceAfter => p('Balance after', 'الرصيد بعد');
  String get fromLog => p('from the request log', 'من سجل الطلبات');
  String since(String d) => p(
      'Password sign-ins are kept from $d; before that, the last 30 days of app unlocks and sign-outs.',
      'تسجيل الدخول بكلمة المرور محفوظ من $d، وقبلها فتح التطبيق والخروج لآخر 30 يوماً.');
  String kind(String k) => switch (k) {
        'LOGIN' => p('Signed in', 'تسجيل دخول'),
        'PIN_UNLOCK' => p('Opened the app (PIN)', 'فتح التطبيق بالرمز'),
        'LOGOUT' => p('Signed out', 'تسجيل خروج'),
        'PASSWORD_CHANGED' => p('Password changed', 'تغيير كلمة المرور'),
        'PIN_CHANGED' => p('PIN changed', 'تغيير الرمز'),
        'PASSWORD_RESET' => p('Password reset by a manager', 'إعادة تعيين كلمة المرور من المدير'),
        'PIN_RESET' => p('PIN reset by a manager', 'إعادة تعيين الرمز من المدير'),
        'LOCK_OFF' => p('PIN switched off by the shop', 'أوقف المتجر طلب الرمز'), // PROD-193
        'LOCK_ON' => p('PIN switched on by the shop', 'فعّل المتجر طلب الرمز'),
        'STOPPED' => p('Stopped', 'إيقاف'),
        'STARTED' => p('Started', 'تفعيل'),
        'BALANCE_IN' => p('Balance received', 'تحويل رصيد'),
        'BALANCE_OUT' => p('Balance taken back', 'استرجاع رصيد'),
        'SALE' => p('Card drawn', 'سحب كارت'),
        'REFUND' => p('Card refunded', 'إعادة مبلغ كارت'), // PROD-133
        'MOVED' => p('Moved to another agent by headquarters', 'نُقلت إلى وكيل آخر من الإدارة'), // PROD-109
        _ => k,
      };
  List<String> get headers => [
        p('Date', 'التاريخ'),
        p('Time (Baghdad)', 'الوقت (بغداد)'),
        p('Activity', 'الحركة'),
        p('Details', 'التفاصيل'),
        p('Amount', 'المبلغ'),
        balanceAfter,
      ];
}

class PosActivityView extends ConsumerStatefulWidget {
  final String storeId;
  final String storeName;
  const PosActivityView({super.key, required this.storeId, required this.storeName});

  @override
  ConsumerState<PosActivityView> createState() => _PosActivityViewState();
}

class _PosActivityViewState extends ConsumerState<PosActivityView> {
  static const _pageSize = 50;
  String _group = 'all';
  DateTime? _from;
  DateTime? _to;
  final _rows = <PosActivityRow>[];
  int _page = 0;
  bool _hasMore = false;
  bool _loading = true;
  bool _exporting = false;
  Object? _error;
  num? _balance;
  DateTime? _since;

  PosAdminRepository get _repo => PosAdminRepository(ref.read(apiClientProvider));

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _to = now;
    _from = now.subtract(const Duration(days: 29));
    _load(reset: true);
  }

  Set<String> get _kinds => _group == 'all' ? const {} : {_group};
  String? _day(DateTime? d) => d == null ? null : Formatters.date(d);

  Future<PosActivityPage> _fetch(int page, {int size = _pageSize}) => _repo.activity(
        storeId: widget.storeId,
        from: _day(_from),
        to: _day(_to),
        allDates: _from == null,
        kinds: _kinds,
        page: page,
        size: size,
      );

  Future<void> _load({required bool reset}) async {
    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        _rows.clear();
        _page = 0;
      }
    });
    try {
      final res = await _fetch(reset ? 0 : _page + 1);
      if (!mounted) return;
      setState(() {
        if (!reset) _page++;
        _rows.addAll(res.items);
        _hasMore = res.hasMore;
        _balance = res.currentBalance;
        _since = res.accountLogSince;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _pickDates() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2025),
      lastDate: now,
      initialDateRange: _from == null ? null : DateTimeRange(start: _from!, end: _to ?? now),
    );
    if (picked == null) return;
    _from = picked.start;
    _to = picked.end;
    _load(reset: true);
  }

  Future<void> _export(_A s) async {
    setState(() => _exporting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final all = <PosActivityRow>[];
      for (var p = 0; p < 50; p++) {
        final res = await _fetch(p, size: 200);
        all.addAll(res.items);
        if (!res.hasMore) break;
      }
      final rows = [
        for (final r in all)
          <Object>[
            r.at == null ? '' : Formatters.date(Formatters.baghdad(r.at!)),
            r.at == null ? '' : Formatters.time(Formatters.baghdad(r.at!)),
            s.kind(r.kind),
            [r.detail, r.serial, r.by].whereType<String>().where((v) => v.isNotEmpty).join(' · '),
            r.amount ?? '',
            r.balanceAfter ?? '',
          ],
      ];
      await exportRowsToXlsx(
        fileName: 'activity-${widget.storeId}',
        sheetName: s.title,
        headers: s.headers,
        rows: rows,
        provenance: [(s.title, widget.storeName)],
      );
    } catch (e) {
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(friendlyError(e, context))));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  IconData _icon(String kind) => switch (kind) {
        'LOGIN' || 'PIN_UNLOCK' => Icons.login,
        'LOGOUT' => Icons.logout,
        'PASSWORD_CHANGED' || 'PASSWORD_RESET' || 'PIN_CHANGED' || 'PIN_RESET' => Icons.key_outlined,
        'LOCK_OFF' => Icons.lock_open_outlined,
        'LOCK_ON' => Icons.lock_outline,
        'STOPPED' => Icons.block,
        'STARTED' => Icons.check_circle_outline,
        'BALANCE_IN' => Icons.south_west,
        'BALANCE_OUT' => Icons.north_east,
        'SALE' => Icons.receipt_long_outlined,
        'REFUND' => Icons.undo,
        'MOVED' => Icons.swap_horiz,
        _ => Icons.circle_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final s = _A(Localizations.localeOf(context).languageCode == 'ar');
    final cs = Theme.of(context).colorScheme;
    return Material(
      key: const Key('pos-activity-sheet'),
      child: Column(children: [
        ListTile(
          title: Text('${s.title} · ${widget.storeName}', style: IntesharType.sans(16, w: FontWeight.w700)),
          subtitle: _balance == null ? null : Text('${s.balanceNow}: ${Formatters.iqd(_balance!.round())}'),
          trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final (k, label) in [('all', s.all), ('auth', s.auth), ('money', s.money), ('sales', s.sales)])
              ChoiceChip(
                key: Key('activity-kind-$k'),
                label: Text(label),
                selected: _group == k,
                onSelected: (_) {
                  if (_group == k) return;
                  setState(() => _group = k);
                  _load(reset: true);
                },
              ),
            OutlinedButton.icon(
              key: const Key('activity-dates'),
              icon: const Icon(Icons.date_range, size: 18),
              label: Text(_from == null ? s.allDates : '${_day(_from)} → ${_day(_to)}'),
              onPressed: _pickDates,
            ),
            if (_from != null)
              TextButton(
                key: const Key('activity-all-dates'),
                onPressed: () {
                  _from = null;
                  _to = null;
                  _load(reset: true);
                },
                child: Text(s.allDates),
              ),
            FilledButton.tonalIcon(
              key: const Key('activity-export'),
              icon: _exporting
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.download, size: 18),
              label: Text(s.export),
              onPressed: _exporting || _rows.isEmpty ? null : () => _export(s),
            ),
          ]),
        ),
        if (_since != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(s.since(Formatters.date(Formatters.baghdad(_since!))),
                style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
          ),
        const Divider(height: 16),
        Expanded(child: _body(s, cs)),
      ]),
    );
  }

  Widget _body(_A s, ColorScheme cs) {
    if (_error != null && _rows.isEmpty) {
      return Center(child: Text(friendlyError(_error!, context), textAlign: TextAlign.center));
    }
    if (_loading && _rows.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_rows.isEmpty) return Center(child: Text(s.empty));
    return ListView.separated(
      itemCount: _rows.length + (_hasMore ? 1 : 0),
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (_, i) {
        if (i == _rows.length) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Center(
              child: OutlinedButton(
                key: const Key('activity-more'),
                onPressed: _loading ? null : () => _load(reset: false),
                child: Text(s.more),
              ),
            ),
          );
        }
        final r = _rows[i];
        final at = r.at == null ? '' : Formatters.dateTime(Formatters.baghdad(r.at!));
        final details = [r.detail, r.serial, r.by].whereType<String>().where((v) => v.isNotEmpty).join(' · ');
        final amount = r.amount;
        return ListTile(
          key: const Key('activity-row'),
          dense: true,
          leading: Icon(_icon(r.kind), size: 20),
          title: Text(s.kind(r.kind)),
          subtitle: Text([at, if (details.isNotEmpty) details, if (r.fromRequestLog) s.fromLog].join(' · ')),
          trailing: amount == null
              ? null
              : Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('${amount > 0 ? '+' : ''}${Formatters.iqd(amount.round())}',
                      style: IntesharType.mono(13,
                          w: FontWeight.w700, color: amount < 0 ? cs.error : context.status.success)),
                  if (r.balanceAfter != null)
                    Text('${s.balanceAfter} ${Formatters.iqd(r.balanceAfter!.round())}',
                        style: IntesharType.sans(11, color: cs.onSurfaceVariant)),
                ]),
        );
      },
    );
  }
}
