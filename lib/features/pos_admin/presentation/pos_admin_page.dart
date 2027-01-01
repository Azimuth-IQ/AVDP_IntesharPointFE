import 'dart:async';

import 'package:inteshar/core/auth/hideable_options.dart';
import 'package:flutter/material.dart';
import 'package:inteshar/features/pos_admin/presentation/pos_activity_sheet.dart';
import 'package:inteshar/features/pos_admin/presentation/confirm_operator_reset.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/error_mapper.dart';
import 'package:inteshar/core/geo/governorates.dart';
import 'package:inteshar/core/geo/maps_link.dart';
import 'package:latlong2/latlong.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/chat/presentation/supply_request.dart';
import 'package:inteshar/features/entities/data/entity_repository.dart';
import 'package:inteshar/features/entities/presentation/confirm_code_dialog.dart';
import 'package:inteshar/features/pos_admin/domain/pos_roles.dart';
import 'package:inteshar/shared/widgets/entity_search_picker.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_summary_row.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/pos_admin/data/pos_admin_repository.dart';
import 'package:inteshar/features/pos_admin/presentation/pos_archive.dart';
import 'package:inteshar/features/pos_admin/domain/pos_slot_balance.dart';
import 'package:inteshar/features/pos_admin/presentation/pos_network_view.dart';
import 'package:inteshar/features/pos_admin/presentation/pos_shop_sheet.dart';
import 'package:inteshar/features/pos_admin/presentation/store_pos_view.dart';
import 'package:inteshar/features/pricing/data/pricing_repository.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/multi_select.dart';
import 'package:inteshar/shared/widgets/password_field.dart';
import 'package:inteshar/shared/widgets/new_password_field.dart';
import 'package:inteshar/shared/widgets/responsive.dart';

/// POS-user quota + lifecycle for the signed-in entity (POS-quota model, Docs/plans/POS-QUOTA-PLAN.md).
/// Shows total/used/available slots, onboards POS users (consuming a slot), grants slots to a
/// recipient agent (HQ → any main/sub agent; other tiers → a direct child), and manages each POS
/// user (reset PIN / reset TOTP / revoke).
/// PROD-060 (client, 3 Dec): «إيقاف» on a shop restarted the website instead of stopping it. The dialog closed
/// itself with the PAGE's context; under the app's ShellRoute that pops the page (on the web: the browser goes back
/// and the app reloads) and the stop request is never sent. The dialog now closes with its own context.
@visibleForTesting
Future<bool> confirmDeactivateShop(BuildContext context,
    {required String cancel, required String deactivate}) async {
  final ar = Localizations.localeOf(context).languageCode == 'ar';
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      content: Text(ar
          ? 'إيقاف هذا المتجر سيمنع مشغّله من تسجيل الدخول. متابعة؟'
          : 'Deactivating this shop stops its operator from signing in. Continue?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(cancel)),
        FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text(deactivate)),
      ],
    ),
  );
  return ok == true;
}

class PosAdminPage extends ConsumerStatefulWidget {
  /// When set (HQ drilling into an agent from the network view), the page manages THAT
  /// agent's POS points instead of the signed-in entity's. Null = the signed-in entity.
  final String? targetEntityId;
  final String? targetName;
  /// PROD-050: opened from a POS row in الهيكل التنظيمي — the list starts filtered to that POS.
  final String? initialQuery;
  const PosAdminPage({super.key, this.targetEntityId, this.targetName, this.initialQuery});

  @override
  ConsumerState<PosAdminPage> createState() => _PosAdminPageState();
}

class _S {
  final bool ar;
  const _S(this.ar);
  factory _S.of(BuildContext c) => _S(Localizations.localeOf(c).languageCode == 'ar');
  String p(String en, String a) => ar ? a : en;
  String get eyebrow => p('POS points', 'نقاط البيع');
  String get title => p('POS users', 'مستخدمو نقاط البيع');
  String get subtitle => p('Onboard and manage your points of sale', 'إضافة وإدارة نقاط البيع الخاصة بك');
  String get total => p('Total', 'الكلي');
  String get used => p('Used', 'المستخدم');
  String get available => p('Available', 'المتاح');
  String get onboard => p('Onboard POS', 'إضافة نقطة بيع');
  String get grant => p('Grant slots', 'منح نقاط');
  String get empty => p('No POS users yet.', 'لا توجد نقاط بيع بعد.');
  // B-068: only HQ distributes POS points (B-043) — a Main/Sub Agent's own parent
  // cannot grant them, so point the request at headquarters, not "your parent".
  String get noSlots => p('No available POS points — ask headquarters to grant more.', 'لا توجد نقاط بيع متاحة — اطلب من الإدارة (المقر) منحك المزيد.');
  // UX-28: the action that performs that sentence.
  String get requestSlots => p('Request points', 'طلب نقاط');
  String get resetPin => p('Reset PIN', 'إعادة تعيين الرمز');
  String get resetTotp => p('Reset 2FA', 'إعادة تعيين المصادقة');
  String get revoke => p('Archive', 'أرشفة');
  String get tabActive => p('Active', 'العاملة');
  String get tabArchived => p('Archived', 'الأرشيف');
  String get phone => p('Phone (login)', 'الهاتف (الدخول)');
  String get password => p('Password', 'كلمة المرور');
  String get posName => p('POS name', 'اسم نقطة البيع');
  String get ownerName => p('Owner full name', 'اسم المالك الثلاثي');
  String get governorate => p('Governorate', 'المحافظة');
  // PROD-203: under the field, when there is nothing to choose.
  String get governorateOfAgent => p("The agent's governorate", 'محافظة الوكيل');
  String get governorateHqOnly => p('Only headquarters can change it', 'تغيّرها الإدارة فقط');
  String get address => p('Address / nearest landmark', 'العنوان / أقرب نقطة دالة');
  String get cancel => p('Cancel', 'إلغاء');
  String get create => p('Onboard', 'إضافة');
  // PROD-031
  String get belongsTo => p('Belongs to', 'تابعة الى');
  String direct(String name) => p('$name (directly)', '$name (مباشرة)');
  // PROD-200: how many POS points an account has left, beside its name.
  String free(int n) => ar
      ? switch (n) {
          <= 0 => 'لا توجد نقاط متاحة',
          1 => 'نقطة واحدة متاحة',
          2 => 'نقطتان متاحتان',
          <= 10 => '$n نقاط متاحة',
          _ => '$n نقطة متاحة',
        }
      : (n <= 0 ? 'no free points' : n == 1 ? '1 free point' : '$n free points');
  String get chooseHost => p('Choose who it belongs to', 'اختر الحساب الذي تتبعه');
  String get onlySubHasSlots => p(
      'None of your own points are free. You can still add a POS for a sub-agent that has free points.',
      'لا توجد نقاط متاحة لحسابك. ما زال بإمكانك الإضافة لوكيل فرعي لديه نقاط متاحة.');
  String get representative => p('Representative (optional)', 'المندوب (اختياري)');
  String get copyDetails => p('Copy details', 'نسخ المعلومات');
  String addedUnder(String name) => p('Added under $name', 'انضافت على $name');
  String get subAgentNoSlots => p(
      'This sub-agent has no POS points left. Ask headquarters for points for it.',
      'هذا الوكيل الفرعي ما عنده نقاط بيع متاحة. اطلب له نقاط من الإدارة.');
  String get addLocked => p(
      'Your Main Agent adds POS for this account.',
      'إضافة نقاط البيع لهذا الحساب يسويها الوكيل الرئيسي.');
  String get count => p('Number of slots', 'عدد النقاط');
  String get search => p('Search by name…', 'بحث بالاسم…');
  // B-129: POS list search (server-side, name or operator phone).
  String get searchPos => p('Search shop name or phone…', 'ابحث باسم المتجر أو الهاتف…');
  String get noPosMatches =>
      p('No points of sale match that search.', 'لا توجد نقاط بيع مطابقة لهذا البحث.');
  String get noMatches => p('No matching agents', 'لا يوجد وكلاء مطابقون');
  String get mainAgents => p('Main agents', 'الوكلاء الرئيسيون');
  String get subAgents => p('Sub agents', 'الوكلاء الفرعيون');
  String get done => p('Done', 'تم');
  String get loadMore => p('Load more', 'تحميل المزيد');
  String get change => p('Change', 'تغيير');
  String get pickOnMap => p('Pick on map', 'تحديد على الخريطة');
  // B-131: a pasted map link replaces pinning on a map.
  String get locationLink => p('Location link (optional)', 'رابط الموقع (اختياري)');
  String get locationFound => p('Location', 'الموقع');
  String get linkUnreadable => p(
      'No location found in that link — paste a Google/Apple Maps link, or type "lat, lng".',
      'لم يتم العثور على موقع في هذا الرابط — الصق رابط خرائط جوجل/آبل، أو اكتب "خط العرض، خط الطول".');
  String get linkShortened => p(
      'Short links cannot be read — open it once, then paste the full link from the address bar.',
      'لا يمكن قراءة الروابط المختصرة — افتحه مرة ثم الصق الرابط الكامل من شريط العنوان.');
  String get locationHintNone =>
      p('Location (optional hint)', 'الموقع (اختياري — مبدئي)');
  String get revokeConfirm => p('Archive this POS point? It stops trading and the slot is returned.',
      'إلغاء هذه النقطة؟ سيتوقف دخولها وتعود النقطة للرصيد.');
  String get required => p('Required', 'مطلوب');
  // UX-73: an empty or zero slot count used to close the dialog and do nothing.
  String get atLeastOne => p('Enter at least 1', 'أدخل 1 على الأقل');
  String get invalidPhone => p('Invalid phone (e.g. 07XXXXXXXXX)', 'رقم غير صحيح (مثال 07XXXXXXXXX)');
  String get edit => p('Edit', 'تعديل');
  String get activity => p('Activity log', 'سجل الحركة'); // PROD-059
  String get editPos => p('Edit POS', 'تعديل نقطة البيع');
  String get save => p('Save', 'حفظ');
  String get pinResetTitle => p('New POS PIN', 'رمز نقطة البيع الجديد');
  String get pinResetBody => p('Give this PIN to the operator — it will not be shown again.',
      'سلّم هذا الرمز للمشغّل — لن يُعرض مرة أخرى.');
  String get resetPassword => p('Reset password', 'تغيير كلمة المرور');
  String get newPassword => p('New password', 'كلمة المرور الجديدة');
  String get passwordResetDone => p('Password changed', 'تم تغيير كلمة المرور');
  String get close => p('Close', 'إغلاق');
  String get activate => p('Activate', 'تفعيل');
  String get deactivate => p('Deactivate', 'إيقاف');
  String get disabled => p('Stopped', 'موقوف');
  String get onlyStopped => p('Only the stopped ones', 'الموقوفة فقط');
  String get noStopped => p('No stopped shops', 'لا توجد نقاط موقوفة');
  // B-132: a duplicate phone gets a modal, not a snackbar.
  String get alreadyExistsTitle =>
      p('This customer already exists', 'هذا الزبون موجود بالفعل');
  // UX-07: `locationConfirmedAt == null` blocks every sale (pos_home_page), was
  // already on the object this list fetches, and was shown nowhere.
  String get locationPending => p('Location not confirmed', 'الموقع غير مؤكَّد');
  // UX-24: money on the shop card — the roster is VIEW_REPORTS-gated, so this is
  // omitted rather than shown as a confident zero when the feed refuses.
  String get balance => p('Balance', 'الرصيد');
  String get outOfCredit => p('out of credit', 'بلا رصيد');
  // UX-11: bulk activate/deactivate over a roster of shops. An agent with forty
  // shops used to close for the night forty times.
  static const posUnit = BulkUnit(ar: 'نقطة بيع', en: 'points of sale');
  String activateN(int n) => p('Activate $n points of sale?', 'تفعيل $n نقطة بيع؟');
  String deactivateN(int n) => p('Deactivate $n points of sale?', 'إيقاف $n نقطة بيع؟');
  String get activateBody => p(
      'Their operators can sign in and sell again.',
      'سيتمكن مشغّلوها من تسجيل الدخول والبيع مجدداً.');
  String get deactivateBody => p(
      'Their operators stop being able to sign in. Nothing is deleted and it can be undone by activating them again.',
      'لن يتمكن مشغّلوها من تسجيل الدخول. لا يُحذف شيء ويمكن التراجع بتفعيلها مرة أخرى.');
  String get alreadyExistsBody => p(
      'A POS user is already registered with this phone number. Use a different number, or find the existing point in the list.',
      'يوجد مستخدم نقطة بيع مسجل بهذا الرقم. استخدم رقماً آخر، أو ابحث عن النقطة الموجودة في القائمة.');
}

class _PosAdminPageState extends ConsumerState<PosAdminPage> {
  /// Mirrors the server's pos.archive.retention-days default. Only used for the
  /// wording of the archive prompt — every countdown and the purge rule itself
  /// come from the server, so a drift here cannot let a delete happen early.
  static const int _archiveRetentionDays = 30;

  /// Whether the archive is showing instead of the trading shops.
  bool _showArchive = false;
  List<Entity> _stores = const [];
  int _page = 0;
  bool _hasMore = false;
  bool _loadingMore = false;
  PosSlotBalance? _quota;

  /// UX-24: shopId → available balance, for the money line on each POS card.
  ///
  /// Null means the roster feed refused (it is `VIEW_REPORTS`-gated and plenty of
  /// managers hold `MANAGE_POS` without it) — the line is then HIDDEN. Rendering
  /// a zero for a shop we simply could not read is the failure mode that sends
  /// somebody to top up an account that was already funded.
  Map<String, num>? _balances;
  // B-043: Main/Sub agents may only USE POS points, never grant them on. Only HQ distributes
  // points (to any account), via the network view — so this page carries no recipient picker.
  // The one grant here is HQ drilling into a specific agent (see _grantToTargetDialog).
  bool _loading = true;

  /// UX-83: which controls are working, keyed `'<storeId>:<action>'` for a row
  /// button and `'page:<action>'` for the page-level ones. A single page-wide
  /// bool greyed EVERY row on every card while putting the spinner nowhere — the
  /// only feedback was "everything went grey". Scoped the way
  /// `printer_picker_page` (`_busyId`) and `delete_agent_sheet` (`Set<String>`)
  /// already do it.
  final Set<String> _busy = {};
  Object? _error;

  bool _isBusy(String key) => _busy.contains(key);

  /// Another control on the SAME shop is mid-action — that row waits, the rest
  /// of the list does not.
  bool _rowBusy(String storeId) => _busy.any((k) => k.startsWith('$storeId:'));

  /// Onboarding or granting reloads the whole list, so those do hold the page.
  bool get _pageBusy => _busy.any((k) => k.startsWith('page:'));

  PosAdminRepository get _repo => PosAdminRepository(ref.read(apiClientProvider));
  String? get _myId => ref.read(authStateProvider).signedIn?.entity.id;
  EntityType? get _signedInType => ref.read(authStateProvider).signedIn?.entity.type;

  /// HQ drilling into an agent (from the network view) vs managing the signed-in entity.
  bool get _isDrill => widget.targetEntityId != null;
  String? get _effectiveId => widget.targetEntityId ?? _subAgentId ?? _myId;

  /// PROD-050: a main agent picks «مالتي» (null) or one of its sub-agents, and manages that one's POS — the same
  /// actions as its own (the server allows it unless HQ switched it off), never sending them balance.
  String? _subAgentId;
  List<EntitySummaryRow> _subAgents = const [];

  bool get _subPosLocked =>
      ref.read(authStateProvider).signedIn?.entity.meta.subPosManagementLocked ?? false;

  Future<void> _loadSubAgents() async {
    if (_isDrill || _signedInType != EntityType.AGENT1 || _subPosLocked) return;
    final me = _myId;
    if (me == null) return;
    try {
      final page = await EntityRepository(ref.read(apiClientProvider)).children(me, size: 200);
      final subs = page.items.where((e) => e.type == EntityType.AGENT2).toList()
        ..sort((a, b) => a.label.compareTo(b.label));
      if (mounted) setState(() => _subAgents = subs);
    } catch (_) {
      // The filter is a convenience: without it the page still manages the agent's own POS.
    }
  }

  /// PROD-200: free POS points by account id — this main agent's own and each of its sub-agents'. Null until read, and
  /// when the server doesn't say: then the lists show names only.
  Map<String, int>? _free;

  /// PROD-203: the governorates of the same accounts; for the agent HQ opened, this is the only place they stand.
  Map<String, List<String>> _governorates = const {};

  Future<void> _loadFree() async {
    if (!_isDrill && (_signedInType != EntityType.AGENT1 || _subPosLocked)) return;
    try {
      final hosts = await _repo.hosts(entityId: widget.targetEntityId);
      if (!mounted) return;
      setState(() {
        _free = {for (final e in hosts.entries) e.key: e.value.free};
        _governorates = {for (final e in hosts.entries) e.key: e.value.governorates};
      });
    } catch (_) {
      // Only a help for choosing: the server still counts the points when the shop is added.
    }
  }

  bool get _isHq => _signedInType == EntityType.INTESHAR;

  /// PROD-203 (the client: «يأخذ محافظة الوكيل مباشر - الادمن يغير فقط»): where a shop under [hostId] may be. Its
  /// account's own governorates, else those of the main agent above it. Empty = not known: then all 18 stand in the
  /// list and the server has the last word.
  List<String> _governoratesOf(String? hostId) {
    final me = ref.read(authStateProvider).signedIn?.entity;
    final own = _governorates[hostId] ?? const [];
    return own.isNotEmpty || _isHq ? own : me?.meta.governorates ?? const [];
  }

  /// The governorate of a shop: one possible answer stands there as a fact with [note] under it, several as a list.
  Widget _governorateField(_S s, String? value, List<String> choices, ValueChanged<String?> onChanged, {String? note}) {
    final loc = Localizations.localeOf(context).languageCode;
    if (choices.length == 1 && value == choices.single) {
      return InputDecorator(
        key: const ValueKey('shop-governorate'),
        decoration: InputDecoration(labelText: s.governorate, isDense: true, helperText: note, helperMaxLines: 2),
        child: Text(governorateLabel(value!, loc)),
      );
    }
    final offered = [for (final g in kGovernorates) if (choices.isEmpty || choices.contains(g.code)) g];
    return DropdownButtonFormField<String>(
      // The field keeps its own choice: another account's list starts it again.
      key: ValueKey('shop-governorate-${choices.join('-')}'),
      initialValue: offered.any((g) => g.code == value) ? value : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: s.governorate, isDense: true),
      items: [for (final g in offered) DropdownMenuItem(value: g.code, child: Text(g.label(loc)))],
      validator: (v) => (v == null || v.isEmpty) ? s.required : null,
      onChanged: onChanged,
    );
  }

  /// Whether a shop can be added here: a free point on the account shown, or (PROD-200) on any account the dialog offers.
  bool _canAdd(PosSlotBalance? q) =>
      q == null ||
      q.available > 0 ||
      (_free?[_myId] ?? 0) > 0 ||
      _subAgents.any((a) => a.active && (_free?[a.id] ?? 0) > 0);

  /// An account in a «تابعة الى» list: its name, and at the end of the line its free points.
  Widget _hostRow(_S s, String name, int? free) {
    final cs = Theme.of(context).colorScheme;
    return Row(children: [
      Expanded(child: Text(name, overflow: TextOverflow.ellipsis)),
      if (free != null) ...[
        const SizedBox(width: IntesharSpacing.sm),
        Text(s.free(free), style: IntesharType.sans(12, color: free > 0 ? cs.onSurfaceVariant : cs.error)),
      ],
    ]);
  }

  void _pickHost(String? subAgentId) {
    if (subAgentId == _subAgentId) return;
    setState(() {
      _subAgentId = subAgentId;
      _selection = SelectionState.off;
    });
    _load();
  }

  /// PROD-107: where a search starts — the agent being managed (HQ's drill target, or the signed-in agent), never
  /// just the sub-agent picked in «تابعة الى»: Ammar searches for a shop without knowing whose it is.
  String get _searchRootId => widget.targetEntityId ?? _myId ?? '';

  /// PROD-109: only HQ moves a shop to another agent.
  bool get _canMove => _signedInType == EntityType.INTESHAR && _shown('hq.pos.move');

  /// HQ on its own screen shows the network oversight, not a self-management body.
  bool get _showNetwork => !_isDrill && _signedInType == EntityType.INTESHAR;

  /// UX-28: whether "ask headquarters for points" is a thing THIS viewer can do.
  ///
  /// Not in drill mode — that viewer *is* headquarters and already has the Grant
  /// button next to this line — and not for a root quota, which is unbounded.
  bool _canAskForSlots(PosSlotBalance q) =>
      !_isDrill && _subAgentId == null && !q.root && _signedInType != EntityType.INTESHAR;

  /// A STORE *is* a POS point: it can never host one (the server only onboards
  /// under an agent), so this body — quota, onboard, list of hosted shops —
  /// would be an empty list under a permanent 0/0/0 quota. It gets the shop's
  /// own POS view instead. Drill mode is unaffected: HQ only drills into agents.
  bool get _showStoreSelf => !_isDrill && _signedInType == EntityType.STORE;

  /// Guards the one-shot initial fetch. It cannot live in `initState`: which
  /// body this screen is depends on the signed-in tier, and on a cold mount the
  /// auth state can still be resolving on the first frame — so HQ and stores
  /// would fire the agent feeds (with an empty entityId) before swapping.
  bool _started = false;

  /// B-129: server-side POS search (name or operator phone), debounced so a
  /// manager typing a name does not fire a request per keystroke.
  String _query = '';
  Timer? _searchDebounce;
  bool _onlyStopped = false; // PROD-202
  // PROD-050: holds the starting search when the page is opened on one POS from الهيكل التنظيمي.
  late final TextEditingController _searchCtrl = TextEditingController(text: widget.initialQuery ?? '');

  /// UX-11: multi-select over the shop roster. Deactivating for a holiday, or
  /// reactivating after one, was N × (find row → tap → confirm → wait → reload)
  /// on a list that routinely runs to dozens of shops.
  SelectionState _selection = SelectionState.off;
  bool _bulkBusy = false;

  static const _pageSize = 50;

  /// Debounced so typing a name fires one request, not one per keystroke.
  void _onSearchChanged(String v) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      setState(() => _query = v);
      // Silent: a blanking reload would tear down the very TextField being
      // typed into, closing the keyboard on every debounce tick (UX-84).
      _load(silent: true, points: false);
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchDebounce?.cancel();
    super.dispose();
  }

  /// UX-84: [silent] keeps the rows on screen while they refresh.
  ///
  /// `_loading = true` makes `_body` return a full-screen spinner, so a
  /// pull-to-refresh DELETED the list and drew a spinner under the refresh arc —
  /// scroll position lost, and after archiving a shop the one signal that
  /// mattered ("the row is gone") happened behind that flash. Only the first
  /// load (and a search, which genuinely replaces the list) blanks now.
  Future<void> _load({bool silent = false, bool points = true}) async {
    setState(() {
      if (!silent) _loading = true;
      _error = null;
    });
    if (points) unawaited(_loadFree());
    try {
      final id = _effectiveId ?? '';
      final quota = await _repo.quota(entityId: id);
      // B-052: each POS is a STORE child entity of the host agent.
      // B-023 P2: paged — a Main Agent with hundreds of shops used to get them
      // all in one response and stall on a list it renders a card at a time.
      // PROD-107: a search covers the main agent and all its sub-agents, whichever «تابعة الى» shows.
      final searching = _query.trim().isNotEmpty;
      final listId = searching ? _searchRootId : id;
      final first =
          await _repo.listPaged(entityId: listId, q: _query, size: _pageSize, tree: searching, stopped: _onlyStopped);
      // UX-24: best-effort, and deliberately AFTER the list — a failure here must
      // cost the money column, never the shops.
      final balances = await _balancesOf(first.items);
      if (!mounted) return;
      setState(() {
        _stores = first.items;
        _hasMore = first.hasMore;
        _page = 0;
        _quota = quota;
        _balances = balances;
        _loading = false;
        // A shop that was archived (or paged away by a new search) must stop
        // being counted — otherwise the bar says "5 selected" over four rows and
        // the next run posts an id the roster no longer holds.
        _selection = _selection.retain(first.items.map((e) => e.id));
      });
    } catch (e) {
      if (mounted) setState(() { _error = e; _loading = false; });
    }
  }

  /// What each of [shops] has to spend, or null when the server will not say (UX-24: the money line is then left
  /// out — never an invented zero).
  ///
  /// PROD-137: for the rows on screen only, in one request. This used to pull the balance of EVERY shop under the
  /// agent — 200 rows a request, one request after the other (it stopped after 22, so a large agent's later shops
  /// showed nothing) — before the list appeared, again for every pause while typing a search, and again after every
  /// shop added: 10 to 38 seconds each time for the main agent.
  Future<Map<String, num>?> _balancesOf(List<Entity> shops) async {
    if (shops.isEmpty) return const {};
    try {
      return await PricingRepository(ref.read(apiClientProvider)).balancesOf(shops.map((e) => e.id));
    } catch (_) {
      return null; // hide the figures; never invent a zero
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final searching = _query.trim().isNotEmpty;
      final next = await _repo.listPaged(
          entityId: searching ? _searchRootId : (_effectiveId ?? ''),
          q: _query,
          page: _page + 1,
          size: _pageSize,
          tree: searching,
          stopped: _onlyStopped);
      // PROD-137: the balances of the rows just added; the ones already on screen keep theirs.
      final more = await _balancesOf(next.items);
      if (!mounted) return;
      setState(() {
        _stores = [..._stores, ...next.items];
        if (more != null) _balances = {...?_balances, ...more};
        _hasMore = next.hasMore;
        _page += 1;
        _loadingMore = false;
      });
    } catch (e) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }


  /// [key] scopes the progress to the control that was tapped (UX-83).
  Future<void> _run(Future<void> Function() action, String okMsg,
      {required String key}) async {
    setState(() => _busy.add(key));
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(okMsg)));
      // UX-84: silent, so archiving/deactivating a shop shows the row CHANGE
      // rather than hiding it behind a full-screen spinner flash.
      await _load(silent: true);
    } catch (e) {
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(friendlyError(e, context))));
    } finally {
      if (mounted) setState(() => _busy.remove(key));
    }
  }

  @override
  Widget build(BuildContext context) {
    // Watch (not read) the session: the tier picks the body, so a still-resolving
    // auth state must rebuild here rather than fall through to the agent body.
    if (ref.watch(authStateProvider).isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_showNetwork) return const PosNetworkView();
    if (_showStoreSelf) return const StorePosView();
    if (!_started) {
      _started = true;
      _query = widget.initialQuery ?? '';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _load();
          _loadSubAgents();
        }
      });
    }
    final s = _S.of(context);
    // Drill mode is a pushed route — give it its own Scaffold + back button.
    if (_isDrill) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.targetName ?? s.title)),
        body: MaxWidthBox(
          maxWidth: 760,
          child: Column(children: [Expanded(child: _body(s))]),
        ),
      );
    }
    return MaxWidthBox(
      maxWidth: 760,
      child: Column(
        children: [
          PageHeader(eyebrow: s.eyebrow, title: s.title, subtitle: s.subtitle),
          Expanded(child: _body(s)),
        ],
      ),
    );
  }

  Widget _body(_S s) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorState(error: _error!, onRetry: _load);
    final cs = Theme.of(context).colorScheme;
    final q = _quota;
    final loc = Localizations.localeOf(context).languageCode;
    return RefreshIndicator(
      onRefresh: () => _load(silent: true),
      child: ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 28),
        children: [
          if (q != null) _quotaCard(s, q),
          const SizedBox(height: IntesharSpacing.md),
          // C-12: the archive is a view of the SAME screen, not a separate
          // destination — an operator who just archived a shop looks for it here.
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(
                  value: false,
                  icon: const Icon(Icons.storefront_outlined, size: 16),
                  label: Text(s.tabActive)),
              ButtonSegment(
                  value: true,
                  icon: const Icon(Icons.inventory_2_outlined, size: 16),
                  label: Text(s.tabArchived)),
            ],
            selected: {_showArchive},
            onSelectionChanged: _bulkBusy
                ? null
                : (v) => setState(() {
                      _showArchive = v.first;
                      // The archive is a different roster with different actions;
                      // carrying a selection across would leave shops ticked that
                      // the bar's actions cannot touch.
                      _selection = SelectionState.off;
                    }),
          ),
          const SizedBox(height: IntesharSpacing.md),
          if (_showArchive) ...[
            // Restoring a shop moves it back into the Active segment and spends
            // one of the host's POS points, so both the list and the quota
            // behind this view are stale until we reload.
            PosArchiveView(
                entityId: _effectiveId, onChanged: () => _load(silent: true)),
          ] else ...[
          // PROD-204: of these two, what is open to this user of HQ.
          Row(spacing: IntesharSpacing.md, children: [
            if (_shown('hq.pos.add'))
              Expanded(
                child: FilledButton.icon(
                  onPressed: (_pageBusy || !_canAdd(q) || _addLocked)
                      ? null
                      : () => _onboardDialog(s),
                  icon: _isBusy('page:onboard')
                      ? const SizedBox(
                          width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.point_of_sale_outlined, size: 18),
                  label: Text(s.onboard),
                ),
              ),
            // Only HQ drilling into an agent may grant points (B-043). PROD-050: a main agent now opens this view
            // too (from a POS in الهيكل التنظيمي) — no grant button for it; the server refuses it anyway.
            if (_isDrill && _signedInType == EntityType.INTESHAR && _shown('hq.pos.points'))
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pageBusy ? null : () => _grantToTargetDialog(s),
                  icon: _isBusy('page:grant')
                      ? const SizedBox(
                          width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.card_giftcard, size: 18),
                  label: Text(s.grant),
                ),
              ),
          ]),
          if (_addLocked) ...[
            const SizedBox(height: IntesharSpacing.sm),
            Text(s.addLocked, style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
          ],
          if (q != null && q.available <= 0) ...[
            const SizedBox(height: IntesharSpacing.sm),
            // UX-28: this line told the manager to "ask headquarters" and then
            // left them to work out where. Asking is the ONLY way POS points
            // arrive (B-043: HQ distributes them, a parent agent cannot), so
            // the sentence now carries the action that performs it — a chat
            // message, prefilled, in the HQ thread.
            Row(children: [
              Expanded(
                child: Text(_canAdd(q) ? s.onlySubHasSlots : s.noSlots,
                    style: IntesharType.sans(12, color: _canAdd(q) ? cs.onSurfaceVariant : cs.error)),
              ),
              if (_canAskForSlots(q)) ...[
                const SizedBox(width: IntesharSpacing.sm),
                TextButton.icon(
                  onPressed: () => showSupplyRequest(
                    context,
                    ref,
                    kind: SupplyRequestKind.posPoints,
                    current: q.available,
                  ),
                  icon: const Icon(Icons.forum_outlined, size: 16),
                  label: Text(s.requestSlots),
                ),
              ],
            ]),
          ],
          const SizedBox(height: IntesharSpacing.lg),
          // PROD-050: «مالتي» or one of the sub-agents (call with the client, 30 Nov, point 1).
          if (_subAgents.isNotEmpty) ...[
            DropdownButtonFormField<String?>(
              key: const ValueKey('pos-host-filter'),
              initialValue: _subAgentId,
              isExpanded: true,
              decoration: InputDecoration(isDense: true, labelText: s.belongsTo),
              items: [
                DropdownMenuItem<String?>(value: null, child: _hostRow(s, s.ar ? 'مالتي' : 'Mine', _free?[_myId])),
                for (final a in _subAgents)
                  DropdownMenuItem<String?>(value: a.id, child: _hostRow(s, a.label, _free?[a.id])),
              ],
              onChanged: _bulkBusy ? null : _pickHost,
            ),
            const SizedBox(height: IntesharSpacing.sm),
          ],
          // B-129: find one shop without scrolling a paged list.
          Row(children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                enabled: !_bulkBusy,
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search, size: 18),
                  hintText: s.searchPos,
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          // UX-150: a bare x inside a search box.
                          tooltip:
                              MaterialLocalizations.of(context).deleteButtonTooltip,
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () {
                            _searchDebounce?.cancel();
                            _searchCtrl.clear();
                            setState(() => _query = '');
                            _load(silent: true, points: false);
                          },
                        ),
                ),
                onChanged: _onSearchChanged,
              ),
            ),
            // UX-11: the same switch, in the same place, as the Batches tab.
            if (_bulkActions(s).isNotEmpty)
              SelectionModeButton(
                state: _selection,
                enabled: !_bulkBusy && !_pageBusy,
                onChanged: (v) => setState(() => _selection = v),
              ),
          ]),
          const SizedBox(height: IntesharSpacing.sm),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilterChip(
              key: const ValueKey('only-stopped'),
              label: Text(s.onlyStopped),
              selected: _onlyStopped,
              onSelected: _bulkBusy
                  ? null
                  : (v) {
                      setState(() => _onlyStopped = v);
                      _load(silent: true, points: false);
                    },
            ),
          ),
          if (_selection.active) ...[
            const SizedBox(height: IntesharSpacing.sm),
            SelectionBar(
              state: _selection,
              visibleIds: [for (final st in _stores) st.id],
              onChanged: (v) => setState(() => _selection = v),
              onBusyChanged: (b) => setState(() => _bulkBusy = b),
              onCompleted: () => _load(silent: true),
              unit: _S.posUnit,
              actions: _bulkActions(s),
            ),
          ],
          const SizedBox(height: IntesharSpacing.md),
          if (_stores.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Text(
                  _query.isNotEmpty ? s.noPosMatches : _onlyStopped ? s.noStopped : s.empty,
                  textAlign: TextAlign.center,
                  style: IntesharType.sans(14, color: cs.onSurfaceVariant),
                ),
              ),
            )
          else
            for (final st in _stores)
              Padding(padding: const EdgeInsets.only(bottom: IntesharSpacing.sm2), child: _posCard(s, st, loc, cs)),
          if (_hasMore)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: IntesharSpacing.md),
              child: Center(
                child: _loadingMore
                    ? const SizedBox(
                        width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                    : OutlinedButton(onPressed: _loadMore, child: Text(s.loadMore)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// UX-11: what a selection of shops can be told to do, in bulk.
  ///
  /// Deliberately only the two reversible lifecycle levers. Archiving is left
  /// off: it starts a countdown to permanent deletion and the server wants an
  /// authenticator code per shop, so a "batch archive" would either weaken that
  /// gate or ask for forty codes. The PIN/password/2FA resets are left off for a
  /// different reason — each one produces a secret that has to be handed to one
  /// named operator, so doing forty at once produces forty secrets nobody
  /// collected.
  /// PROD-090: whether HQ left this shop option visible for the signed-in agent.
  bool _shown(String key) => optionVisible(ref.read(authStateProvider).signedIn?.entity, key);

  List<BulkAction> _bulkActions(_S s) => [
        if (_shown('pos.stop'))
        BulkAction(
          label: s.activate,
          icon: Icons.check_circle_outline,
          title: s.activateN,
          body: (_) => s.activateBody,
          run: (id) => _repo.setActive(id, true),
        ),
        if (_shown('pos.stop'))
        BulkAction(
          label: s.deactivate,
          icon: Icons.block,
          // Reversible — one tap of Activate puts it back — so it stops short of
          // the type-the-count gate. It still stops shops trading, so it is
          // rendered last, in danger tone, behind a divider.
          severity: BulkSeverity.danger,
          title: s.deactivateN,
          body: (_) => s.deactivateBody,
          run: (id) => _repo.setActive(id, false),
        ),
      ];

  Widget _quotaCard(_S s, PosSlotBalance q) => BrandKpiStrip(stats: [
        (s.available, q.root ? '∞' : Formatters.money(q.available)),
        (s.used, Formatters.money(q.used)),
        (s.total, q.root ? '∞' : Formatters.money(q.total)),
      ]);



  /// The shop's single POS operator (isPos) — falls back to the first user.
  /// The shop's POS operator, or null when it has none.
  ///
  /// B-130: this used to fall back to `users.first` when no user carried
  /// `isPos`. The server refuses every operator action for such a user —
  /// revoke returns 400 "No POS user with that phone on this entity", and the
  /// PIN/password/TOTP resets resolve no user at all. So the card showed a
  /// phone, enabled four buttons, and the server declined all of them: exactly
  /// the reported "الغاء الوصول غير فعال".
  ///
  /// Strict now, so the UI only offers what the server will accept.
  ///
  /// PROD-131: and exactly what it accepts — the flagged login, or a shop's user
  /// login when none carries the flag ([counterUserOf]; the server's `PosLogins`).
  /// Never the owner's ADMIN account, which is what B-130 was about.
  EntityUser? _operator(Entity store) => counterUserOf(store);

  /// PROD-122: the agent a shop sits under. A search across the agents names it ([Entity.hostName]); otherwise
  /// the list is one agent's own shops — the agent this page shows. Empty rather than a wrong name.
  String _agentOf(Entity store) {
    if (store.hostName.isNotEmpty) return store.hostName;
    final host = _effectiveId;
    if (host == null || (store.parent.isNotEmpty && store.parent != host)) return '';
    if (widget.targetEntityId != null) return widget.targetName ?? '';
    final sub = _subAgentId;
    if (sub != null) {
      for (final a in _subAgents) {
        if (a.id == sub) return a.name;
      }
      return '';
    }
    return ref.read(authStateProvider).signedIn?.entity.meta.name ?? '';
  }

  Widget _posCard(_S s, Entity store, String loc, ColorScheme cs) {
    final op = _operator(store);
    final phone = op?.phone ?? '';
    final name = store.meta.name.isNotEmpty ? store.meta.name : phone;
    final owner = store.profile?.ownerName ?? '';
    final agent = _agentOf(store);
    final gov = store.meta.governorates.isNotEmpty ? store.meta.governorates.first : '';
    final active = store.active;
    // UX-07: a hard gate on selling (`pos_home_page` refuses every sale until it
    // is set) that was already on the object this list fetches and was rendered
    // nowhere — so the single most common "the shop can't sell" cause was
    // invisible to the only people who get the phone call.
    final locationPending = store.profile?.locationConfirmedAt == null;
    // UX-24: null = we could not read it, and a missing line is honest where a
    // confident "0 د.ع" would be a lie that sends a manager to top up a shop
    // that is already funded.
    final balance = _balances?[store.id];
    final selecting = _selection.active;
    final selected = _selection.contains(store.id);
    return InkCard(
      density: CardDensity.dense,
      ruleColor: selected ? context.tones.brand : null,
      // UX-07: the whole card opens the shop's diagnostics. The row buttons keep
      // their own taps — they sit in a Wrap below and swallow theirs first.
      // UX-11: in selection mode the card ticks instead, so a roster is swept
      // with one tap per row rather than a menu per row.
      onTap: selecting
          ? () => setState(() => _selection = _selection.toggle(store.id))
          : () => showPosShopSheet(context, ref, store: store, agent: agent),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (selecting) ...[
            SelectionCheckbox(
              selected: selected,
              semanticLabel: name,
              onChanged: _bulkBusy
                  ? null
                  : (_) => setState(
                      () => _selection = _selection.toggle(store.id)),
            ),
            const SizedBox(width: IntesharSpacing.xs),
          ],
          Expanded(child: Text(name, style: IntesharType.sans(16, color: cs.onSurface, w: FontWeight.w700))),
          // UX-144: `cs.outline` is a hairline BORDER token — as pill text on
          // white it is 1.22:1, so "موقوف" was invisible and the only real signal
          // was the absence of green. Readable neutral + an icon, so the state is
          // never carried by colour alone.
          StampPill(
            label: active ? 'POS' : s.disabled,
            color: active ? context.status.success : cs.onSurfaceVariant,
            icon: active ? Icons.check_circle_outline : Icons.block,
          ),
        ]),
        if (locationPending) ...[
          const SizedBox(height: 6),
          StampPill(
            label: s.locationPending,
            color: cs.error,
            icon: Icons.location_off_outlined,
          ),
        ],
        const SizedBox(height: IntesharSpacing.xs),
        Text(phone, style: IntesharType.mono(12, color: cs.onSurfaceVariant)),
        if (owner.isNotEmpty) Text(owner, style: IntesharType.sans(12, color: cs.onSurface)),
        if (store.profile?.representative.isNotEmpty ?? false)
          Text(s.p('Representative: ${store.profile!.representative}', 'المندوب: ${store.profile!.representative}'),
              style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        // PROD-122 (Ammar, 17 Dec): every card names the agent the shop sits under, not only a search result
        // from across the agents (PROD-107).
        if (agent.isNotEmpty)
          Text(s.ar ? 'الوكيل: $agent' : 'Agent: $agent',
              style: IntesharType.sans(12, color: cs.onSurfaceVariant, w: IntesharWeight.semibold)),
        if (gov.isNotEmpty) Text(governorateLabel(gov, loc), style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
        // UX-24: three surfaces listed an agent's shops and none showed money, so
        // "which of my shops is out of credit?" could not be asked anywhere.
        if (balance != null)
          Padding(
            padding: const EdgeInsets.only(top: IntesharSpacing.xs),
            child: Row(children: [
              Text('${s.balance}: ',
                  style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
              Text(Formatters.iqd(balance.round()),
                  style: IntesharType.mono(12,
                      color: balance <= 0 ? context.status.danger : cs.onSurface,
                      w: FontWeight.w700)),
              if (balance <= 0) ...[
                const SizedBox(width: 6),
                Text(s.outOfCredit,
                    style: IntesharType.sans(12,
                        color: context.status.danger, w: FontWeight.w700)),
              ],
            ]),
          ),
        // B-130: greying four buttons with no explanation is what made this read
        // as broken. Say the shop has no POS operator, which is the actual state.
        if (phone.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: IntesharSpacing.xs),
            child: Text(
              loc == 'ar'
                  ? 'لا يوجد مستخدم نقطة بيع لهذا المتجر — إجراءات المستخدم غير متاحة'
                  : 'This shop has no POS user — operator actions are unavailable',
              style: IntesharType.sans(12, color: cs.error, w: IntesharWeight.semibold),
            ),
          ),
        const SizedBox(height: IntesharSpacing.sm2),
        // UX-83: each control carries its OWN progress and only this shop's row
        // waits — acting on one shop no longer greys out the whole list.
        Wrap(spacing: IntesharSpacing.sm, runSpacing: IntesharSpacing.sm, children: [
          // PROD-090: HQ can hide each of these for an agent (and its subtree); the server refuses them too.
          if (_shown('pos.edit')) _rowButton(store.id, 'edit', s.edit, () => _editDialog(s, store)),
          // PROD-200: name, owner, login phone, agent, governorate, address — never the password or the PIN.
          _rowButton(store.id, 'copy', s.copyDetails, () => copyShopDetails(context, store, agent: agent)),
          // PROD-059: the shop's «سجل الحركة» (sign-ins, balance, cards drawn, running balance).
          if (_shown('pos.activity'))
            _rowButton(store.id, 'activity', s.activity,
                () => showPosActivitySheet(context, storeId: store.id, storeName: name)),
          if (_shown('pos.resetPin'))
            _rowButton(store.id, 'pin', s.resetPin,
                phone.isEmpty ? null : () => _resetPin(s, store.id, name, phone)),
          if (_shown('pos.password'))
            _rowButton(store.id, 'password', s.resetPassword,
                phone.isEmpty ? null : () => _resetPassword(s, store.id, name, phone)),
          if (_shown('pos.resetTotp'))
            _rowButton(store.id, 'totp', s.resetTotp,
                phone.isEmpty ? null : () => _resetTotp(s, store.id, name, phone)),
          if (_shown('pos.stop'))
            _rowButton(store.id, 'active', active ? s.deactivate : s.activate,
                () => _toggleActive(s, store.id, active)),
          // PROD-109: HQ moves the shop, with its login and history, to another agent.
          if (_canMove)
            _rowButton(store.id, 'move', s.ar ? 'نقل لوكيل آخر' : 'Move to another agent', () => _move(s, store, name)),
          if (_shown('pos.archive'))
            _rowButton(store.id, 'archive', s.revoke,
                phone.isEmpty ? null : () => _confirmArchive(s, store, phone),
                style: OutlinedButton.styleFrom(foregroundColor: cs.error)),
        ]),
      ]),
    );
  }

  /// One control on a POS card. Shows a spinner in place of its own label while
  /// it works, and disables only the controls of the SAME shop meanwhile (UX-83).
  Widget _rowButton(String storeId, String action, String label, VoidCallback? onPressed,
      {ButtonStyle? style}) {
    final key = '$storeId:$action';
    final busy = _isBusy(key);
    return OutlinedButton(
      style: style,
      onPressed: (onPressed == null || _pageBusy || _bulkBusy || _rowBusy(storeId))
          ? null
          : onPressed,
      child: busy
          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
          : Text(label),
    );
  }

  /// Deactivating a shop stops its operator logging in, so confirm it (B-080).
  /// Re-activating is harmless and fires immediately.
  Future<void> _toggleActive(_S s, String storeId, bool active) async {
    if (active) {
      final ok = await confirmDeactivateShop(context, cancel: s.cancel, deactivate: s.deactivate);
      if (!ok) return;
    }
    await _run(() => _repo.setActive(storeId, !active), s.done, key: '$storeId:active');
  }

  /// PROD-109 (Ammar, 13 + 16 Dec; Ahmed: «للادمن فقط»): HQ picks the new agent, confirms with its code, and the
  /// shop moves with its login, password, PIN and history. The server refuses a shop that still has balance and a
  /// new agent with no free POS point, and says so.
  Future<void> _move(_S s, Entity store, String name) async {
    final picked = await showEntitySearchPicker(
      context,
      repository: EntityRepository(ref.read(apiClientProvider)),
      title: s.ar ? 'نقل "$name" إلى…' : 'Move "$name" to…',
      types: kPosPointHolderTypes,
      where: (row) => row.id != store.parent,
    );
    if (picked == null || !mounted) return;
    final from = store.hostName.isNotEmpty ? store.hostName : (widget.targetName ?? '');
    final code = await showConfirmCodeDialog(
      context,
      title: s.ar ? 'نقل نقطة البيع' : 'Move the point of sale',
      warning: s.ar
          ? 'ستنتقل "$name"${from.isEmpty ? '' : ' من "$from"'} إلى "${picked.label}" بحسابها وكلمة سرها ورمزها وسجلها، '
              'وتبيع بعدها من مخزون وأسعار الوكيل الجديد. يجب أن يكون رصيدها صفراً، وأن يكون عند الوكيل الجديد نقطة بيع متاحة.'
          : '"$name"${from.isEmpty ? '' : ' moves from "$from"'} to "${picked.label}" with its login, password, PIN and history, '
              "and sells from the new agent's stock and prices. Its balance must be 0, and the new agent needs a free POS point.",
      confirmLabel: s.ar ? 'نقل' : 'Move',
      destructive: false,
    );
    if (code == null || !mounted) return;
    await _run(() => _repo.move(entityId: store.id, toId: picked.id, totp: code),
        s.ar ? 'نُقلت إلى "${picked.label}"' : 'Moved to "${picked.label}"',
        key: '${store.id}:move');
  }

  /// C-12: removing a shop ARCHIVES it. The dialog puts the data download in
  /// front of the operator first, because archiving starts a countdown to
  /// permanent deletion and this is the moment that matters.
  Future<void> _confirmArchive(_S s, Entity store, String phone) async {
    final code = await showArchivePosDialog(
      context,
      ref,
      storeId: store.id,
      storeName: store.meta.name,
      retentionDays: _archiveRetentionDays,
    );
    if (code == null) return;
    await _run(
        () => _repo.revoke(
            // PROD-107: a search result may be under a sub-agent — the server wants the shop's own host.
            entityId: store.parent.isNotEmpty ? store.parent : (_effectiveId ?? ''), phone: phone, totp: code),
        s.done,
        key: '${store.id}:archive');
  }

  /// Reset the POS PIN and reveal the fresh manager-visible PIN once (B-047).
  Future<void> _resetTotp(_S s, String storeId, String name, String phone) async {
    if (!await confirmResetTotp(context, posName: name)) return;
    await _run(() => _repo.resetTotp(phone), s.done, key: '$storeId:totp');
  }

  Future<void> _resetPin(_S s, String storeId, String name, String phone) async {
    final typed = await askNewPin(context, posName: name);
    if (typed == null || !mounted) return;
    final key = '$storeId:pin';
    setState(() => _busy.add(key));
    final messenger = ScaffoldMessenger.of(context);
    try {
      final pin = await _repo.resetPin(phone, pin: typed);
      await _load(silent: true);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(s.pinResetTitle),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(s.pinResetBody, style: IntesharType.sans(14, color: Theme.of(ctx).colorScheme.onSurfaceVariant)),
            const SizedBox(height: IntesharSpacing.lg),
            SelectableText(
              pin,
              style: IntesharType.codec(size: 40, w: FontWeight.w900, letterSpacing: 8),
            ),
          ]),
          actions: [
            FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(s.close)),
          ],
        ),
      );
    } catch (e) {
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(friendlyError(e, context))));
    } finally {
      if (mounted) setState(() => _busy.remove(key));
    }
  }

  /// Change a POS user's login password (B-047).
  Future<void> _resetPassword(_S s, String storeId, String name, String phone) async {
    final ctrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${s.resetPassword} — $name'),
        content: Form(
          key: formKey,
          // PROD-008: the strong rule, with its checklist under the field.
          child: NewPasswordField(allowGenerate: true, 
            controller: ctrl,
            label: s.newPassword,
            autofocus: true,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) Navigator.pop(ctx, true);
            },
            child: Text(s.save),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _run(() => _repo.resetPassword(phone, ctrl.text.trim()), s.passwordResetDone,
          key: '$storeId:password');
    }
  }

  /// PROD-031: a sub-agent whose Main Agent took over adding its POS (the server refuses too).
  bool get _addLocked {
    final me = ref.read(authStateProvider).signedIn?.entity;
    return !_isDrill && me != null && me.type == EntityType.AGENT2 && me.meta.posCreationLocked;
  }

  /// PROD-031: a Main Agent may add a POS for itself or for one of its sub-agents.
  Future<List<EntitySummaryRow>> _subAgentsForOnboard() async {
    if (_isDrill || _signedInType != EntityType.AGENT1 || _subPosLocked) return const [];
    // PROD-050: the main agent's own sub-agents, even while the list shows one of them.
    final id = _myId;
    if (id == null || id.isEmpty) return const [];
    try {
      final page = await EntityRepository(ref.read(apiClientProvider)).children(id, size: 200);
      return page.items.where((e) => e.type == EntityType.AGENT2 && e.active).toList()
        ..sort((a, b) => a.name.compareTo(b.name));
    } catch (_) {
      return [for (final a in _subAgents) if (a.active) a]; // the ones the page's own list already has
    }
  }

  Future<void> _onboardDialog(_S s) async {
    final (subAgents, _) = await (_subAgentsForOnboard(), _loadFree()).wait;
    if (!mounted) return;
    final selfName = ref.read(authStateProvider).signedIn?.entity.meta.name ?? '';
    final selfId = widget.targetEntityId ?? _myId ?? '';
    // PROD-200: an account without a free point can't be chosen; one we know nothing about can (the server decides).
    bool hasPoint(String id) => (_free?[id] ?? 1) > 0;
    // The shop goes under the account the dialog shows: it starts on the one the page is filtered to (it used to say
    // «مباشرة» and still add the shop under the filtered sub-agent), and on none when that one has no point left.
    String? hostId = subAgents.any((a) => a.id == _subAgentId) ? _subAgentId : selfId;
    if (subAgents.isNotEmpty && !hasPoint(hostId!)) hostId = null;
    final phone = TextEditingController();
    final pw = TextEditingController();
    final name = TextEditingController();
    final owner = TextEditingController();
    final rep = TextEditingController();
    final addr = TextEditingController();
    // PROD-203: the account's own governorate stands there already; HQ may still choose another.
    List<String> choices() => _isHq ? const [] : _governoratesOf(hostId);
    String? startAt() => switch (_governoratesOf(hostId)) { [final only] => only, _ => null };
    String? gov = startAt();
    // B-080: optional location HINT. The shop still confirms its own location on
    // its map gate before it can sell — this just pre-centres that map, so the
    // operator isn't dropped in the middle of the country.
    LatLng? hint;
    final mapLink = TextEditingController();
    String? linkError;
    final formKey = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(s.onboard),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                // PROD-031: which agent the new POS belongs to.
                if (subAgents.isNotEmpty)
                  DropdownButtonFormField<String?>(
                    key: const ValueKey('onboard-belongs-to'),
                    initialValue: hostId,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: s.belongsTo, isDense: true),
                    items: [
                      for (final (id, name) in [(selfId, s.direct(selfName)), for (final a in subAgents) (a.id, a.name)])
                        DropdownMenuItem<String?>(value: id, enabled: hasPoint(id), child: _hostRow(s, name, _free?[id])),
                    ],
                    validator: (v) => v == null ? s.chooseHost : null,
                    onChanged: (v) => setD(() {
                      hostId = v;
                      final own = choices();
                      if (own.isNotEmpty && !own.contains(gov)) gov = startAt();
                    }),
                  ),
                // B-044: every field is mandatory, except «المندوب» (PROD-200).
                _field(phone, s.phone,
                    keyboard: TextInputType.phone,
                    digitsOnly: true,
                    validator: (v) {
                      final t = v?.trim() ?? '';
                      if (t.isEmpty) return s.required;
                      if (!RegExp(r'^07\d{9}$').hasMatch(t)) return s.invalidPhone;
                      return null;
                    }),
                // PROD-008: the strong rule, the same as every other password (with its
                // checklist under the field).
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: IntesharSpacing.xs),
                  child: NewPasswordField(allowGenerate: true, controller: pw, label: s.password, isDense: true),
                ),
                _field(name, s.posName, validator: _req(s)),
                _field(owner, s.ownerName, validator: _req(s)),
                _field(rep, s.representative),
                _governorateField(s, gov, choices(), (v) => setD(() => gov = v), note: s.governorateOfAgent),
                _field(addr, s.address, validator: _req(s)),
                const SizedBox(height: IntesharSpacing.sm),
                // B-131: paste the shared map link instead of pinning on a map.
                // Pinning is awkward on a phone and impossible unless you are
                // standing in the shop; in practice the location arrives as a
                // WhatsApp link. This is only the optional hint — the on-site
                // confirmation that gates selling (B-054) is untouched, and a
                // pasted link deliberately cannot satisfy it.
                TextFormField(
                  controller: mapLink,
                  decoration: InputDecoration(
                    labelText: s.locationLink,
                    hintText: 'https://maps.google.com/...',
                    isDense: true,
                    prefixIcon: const Icon(Icons.link, size: 18),
                  ),
                  onChanged: (v) {
                    final parsed = parseLatLngFromMapsLink(v);
                    setD(() {
                      hint = parsed == null
                          ? null
                          : LatLng(parsed.latitude, parsed.longitude);
                      linkError = v.trim().isEmpty || parsed != null
                          ? null
                          : (isShortenedMapLink(v) ? s.linkShortened : s.linkUnreadable);
                    });
                  },
                ),
                const SizedBox(height: IntesharSpacing.xs),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    linkError ??
                        (hint == null
                            ? s.locationHintNone
                            : '${s.locationFound}: ${hint!.latitude.toStringAsFixed(5)}, ${hint!.longitude.toStringAsFixed(5)}'),
                    style: IntesharType.sans(
                      12,
                      color: linkError != null
                          ? Theme.of(ctx).colorScheme.error
                          : Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
            FilledButton(
              onPressed: () {
                if (formKey.currentState?.validate() ?? false) Navigator.pop(ctx, true);
              },
              child: Text(s.create),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      // B-132: a duplicate phone is the one outcome that needs to STOP the
      // operator. The server answers 409 "Phone is already in use"; a snackbar
      // for that is missable, and the operator re-types the same number
      // believing the save simply failed. Everything else keeps the snackbar.
      if (!mounted) return; // the confirm dialog above is an async gap
      setState(() => _busy.add('page:onboard'));
      final messenger = ScaffoldMessenger.of(context);
      try {
        await _repo.onboard(
          entityId: hostId ?? selfId,
          phone: phone.text.trim(),
          password: pw.text,
          posName: name.text.trim(),
          posOwnerName: owner.text.trim(),
          posGovernorate: gov,
          posAddress: addr.text.trim(),
          posRepresentative: rep.text.trim(),
          posLatitude: hint?.latitude,
          posLongitude: hint?.longitude,
        );
        final under = subAgents.where((a) => a.id == hostId).map((a) => a.name).firstOrNull;
        if (mounted) messenger.showSnackBar(SnackBar(content: Text(under == null ? s.done : s.addedUnder(under))));
        await _load(silent: true);
      } catch (e) {
        if (!mounted) return;
        if (isDuplicatePhone(e)) {
          await _showAlreadyExistsDialog(s, phone.text.trim(), serverReason(e));
        } else if (hostId != selfId && (serverReason(e) ?? '').contains('slots')) {
          // PROD-031: the POS uses one of the SUB-AGENT's points; it has none left.
          messenger.showSnackBar(SnackBar(content: Text(s.subAgentNoSlots)));
        } else {
          messenger.showSnackBar(SnackBar(content: Text(friendlyError(e, context))));
        }
      } finally {
        if (mounted) setState(() => _busy.remove('page:onboard'));
      }
    }
  }

  /// A modal the operator has to acknowledge — the point of B-132 is that this
  /// outcome cannot be missed the way a snackbar can.
  Future<void> _showAlreadyExistsDialog(_S s, String phone, String? reason) async {
    final cs = Theme.of(context).colorScheme;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.person_off_outlined, color: cs.error),
        title: Text(s.alreadyExistsTitle),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          // C-06: prefer what the SERVER says. A phone is unique platform-wide, so
          // the clashing shop is often under another agent and therefore missing
          // from this operator's list — telling them to search it is what made
          // this look broken. The server names the holder when the caller may see
          // it, and says "another agent" when they may not.
          Text(reason?.trim().isNotEmpty == true ? reason!.trim() : s.alreadyExistsBody,
              textAlign: TextAlign.center),
          const SizedBox(height: IntesharSpacing.sm),
          Text(phone, style: IntesharType.mono(14, color: cs.onSurface)),
        ]),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s.close),
          ),
        ],
      ),
    );
  }

  /// Edit an existing POS profile (B-045, unified B-052: fields live on the STORE
  /// entity). Phone + credentials are unchanged (use the reset actions for those).
  Future<void> _editDialog(_S s, Entity store) async {
    final op = _operator(store);
    final phone = op?.phone ?? '';
    final name = TextEditingController(text: store.meta.name);
    final owner = TextEditingController(text: store.profile?.ownerName ?? '');
    final rep = TextEditingController(text: store.profile?.representative ?? '');
    final addr = TextEditingController(text: store.profile?.address ?? '');
    String? gov = store.meta.governorates.isNotEmpty ? store.meta.governorates.first : null;
    // PROD-203: only HQ changes it; an old shop without one may still get one of its agent's.
    final choices = _isHq ? const <String>[] : gov != null ? [gov] : _governoratesOf(store.parent);
    final formKey = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('${s.editPos} — $phone'),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                _field(name, s.posName, validator: _req(s)),
                _field(owner, s.ownerName, validator: _req(s)),
                _field(rep, s.representative),
                _governorateField(s, gov, choices, (v) => setD(() => gov = v), note: s.governorateHqOnly),
                _field(addr, s.address, validator: _req(s)),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
            FilledButton(
              onPressed: () {
                if (formKey.currentState?.validate() ?? false) Navigator.pop(ctx, true);
              },
              child: Text(s.save),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      await _run(
        () => _repo.update(
          phone: phone,
          posName: name.text.trim(),
          posOwnerName: owner.text.trim(),
          posGovernorate: gov ?? '',
          posAddress: addr.text.trim(),
          posRepresentative: rep.text.trim(),
        ),
        s.done,
        key: '${store.id}:edit',
      );
    }
  }

  /// Drill mode: HQ grants slots straight to the target agent (no recipient picker).
  ///
  /// UX-73: this field had NO validator and no `Form`, and the result was gated on
  /// `n > 0` after the dialog closed — so clearing the box or typing 0 dismissed
  /// the dialog and granted nothing, silently. POS slots are the scarce thing
  /// agents chase HQ for, so that silence reads as "HQ says they granted them, we
  /// see nothing". Validated like every other dialog on this page.
  Future<void> _grantToTargetDialog(_S s) async {
    final countCtrl = TextEditingController(text: '1');
    final formKey = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${s.grant} — ${widget.targetName ?? ''}'.trim()),
        content: Form(
          key: formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: _field(countCtrl, s.count,
              keyboard: TextInputType.number,
              digitsOnly: true,
              validator: (v) {
                final t = v?.trim() ?? '';
                if (t.isEmpty) return s.required;
                final n = int.tryParse(t);
                if (n == null || n < 1) return s.atLeastOne;
                return null;
              }),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) Navigator.pop(ctx, true);
            },
            child: Text(s.grant),
          ),
        ],
      ),
    );
    final n = int.tryParse(countCtrl.text.trim()) ?? 0;
    if (ok == true && n > 0) {
      await _run(() => _repo.grantSlots(destId: _effectiveId ?? '', count: n), s.done,
          key: 'page:grant');
    }
  }

  Widget _field(TextEditingController c, String label,
      {bool obscure = false,
      TextInputType? keyboard,
      bool digitsOnly = false,
      String? Function(String?)? validator}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: IntesharSpacing.xs),
      child: obscure
          ? PasswordField(controller: c, label: label, isDense: true, validator: validator)
          : TextFormField(
              controller: c,
              keyboardType: keyboard,
              inputFormatters: digitsOnly ? [FilteringTextInputFormatter.digitsOnly] : null,
              validator: validator,
              decoration: InputDecoration(labelText: label, isDense: true),
            ),
    );
  }

  /// Non-empty validator for the required POS fields (B-044 — every field mandatory).
  String? Function(String?) _req(_S s) =>
      (v) => (v == null || v.trim().isEmpty) ? s.required : null;
}
