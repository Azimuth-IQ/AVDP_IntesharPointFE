import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';

/// PROD-204 (the client, 31 Dec: «عند إضافة مستخدم جديد ادمن - اتاحة الأقسام وتفاصيلها للاضهار او الاخفاء»): what one of
/// HQ's own users may open and press. One line is a section of HQ's menu, or a button on one ([page] names the section).
///
/// The server has the same lines in the same order (`HqSections.java`) and refuses the requests of every line that isn't
/// open. Here they give the form its names, and the menu, the addresses and the buttons ask `optionVisible` with the key.
/// A new button needs its line on both sides; a test compares them, and the names with the menu's.
class HqSection {
  final String key;
  final String ar;
  final String en;

  /// The section this button stands on; null = a section of its own.
  final String? page;

  /// Where a section opens, and the heading it stands under in the menu ([kNavGroups]).
  final String route;
  final String group;

  /// The supplier whose page this is: offered only while that one is switched on.
  final Supplier? supplier;

  const HqSection._page(this.key, this.ar, this.en, this.route, this.group, {this.supplier}) : page = null;
  const HqSection._button(this.key, this.page, this.ar, this.en)
      : route = '',
        group = '',
        supplier = null;

  String label(String lang) => lang == 'ar' ? ar : en;
}

/// Group key → (Arabic, English): the headings of the menu, of the phone's "More" and of the form for HQ's users.
const Map<String, (String, String)> kNavGroups = {
  // UX-100: the pinned prefix — the same destinations, in the same order, as the
  // phone's bottom-bar primaries. See `_buildSidebarEntries`.
  'primary': ('الأساسية', 'Essentials'),
  'oversight': ('الإشراف', 'Oversight'),
  'inventory_stock': ('المخزون', 'Inventory & Stock'),
  'distribution': ('التوزيع', 'Distribution'),
  'network': ('الشبكة', 'Network'),
  'pos': ('منافذ البيع', 'Points of Sale'),
  'catalog': ('الكتالوج', 'Catalog'),
  // UX-102: Messages and Broadcast were buried in a six-item "Administration"
  // junk drawer at the tail of a 14-item More sheet — so the one REAL-TIME
  // destination in the product was among the least reachable things on a phone,
  // which flatly contradicts the unread-badge work that points at it.
  'comms': ('التواصل', 'Communication'),
  'administration': ('الإدارة', 'Administration'),
  'operations': ('العمليات', 'Operations'),
};

const List<HqSection> kHqSections = [
  // ── Oversight ──
  HqSection._page('hq.home', 'نشاط النظام', 'System Activity', '/hq/home', 'oversight'),
  HqSection._page('hq.reports', 'التقارير', 'Reports', '/hq/reports', 'oversight'),
  HqSection._button('hq.reports.money', 'hq.reports', 'الأموال', 'Money'),
  HqSection._button('hq.reports.stock', 'hq.reports', 'المخزون', 'Stock'),
  HqSection._button('hq.reports.activity', 'hq.reports', 'الحركة', 'Activity'),
  HqSection._page('hq.prints', 'سجل الطباعة', 'Print history', '/hq/print-operations', 'oversight'),
  HqSection._page('hq.priceLog', 'سجل تغيير الأسعار', 'Price-change log', '/hq/price-log', 'oversight'),

  // ── Inventory & stock ──
  HqSection._page('hq.inventory', 'المخزون', 'Inventory', '/hq/inventory', 'inventory_stock'),
  HqSection._button('hq.inventory.change', 'hq.inventory', 'تحويل وسحب وإخراج الكروت', 'Transfer, withdraw, retire'),
  HqSection._page('hq.batch', 'إضافة قسائم', 'Add vouchers', '/hq/batch', 'inventory_stock'),
  HqSection._button('hq.batch.upload', 'hq.batch', 'رفع الكروت', 'Upload cards'),
  HqSection._button('hq.batch.pause', 'hq.batch', 'إيقاف / استئناف الدفعة', 'Pause / resume a batch'),
  HqSection._button('hq.batch.withdraw', 'hq.batch', 'سحب / حذف الدفعة', 'Withdraw / delete a batch'),
  HqSection._button('hq.batch.export', 'hq.batch', 'تصدير الدفعة', 'Export a batch'),

  // ── Network ──
  HqSection._page('hq.hierarchy', 'الهيكل التنظيمي', 'Hierarchy', '/hq/entities', 'network'),
  HqSection._button('hq.agents.add', 'hq.hierarchy', 'إضافة وكيل', 'Add an agent'),
  HqSection._button('hq.agents.edit', 'hq.hierarchy', 'تعديل الحساب', 'Edit an account'),
  HqSection._button('hq.agents.users', 'hq.hierarchy', 'إدارة المستخدمين', 'Manage users'),
  HqSection._button('hq.agents.cards', 'hq.hierarchy', 'المنتجات المتاحة', 'Visible products'),
  HqSection._button('hq.agents.delete', 'hq.hierarchy', 'حذف وكيل', 'Delete an agent'),

  // ── Points of sale (`pos.*`: the same buttons HQ can hide on an agent's page, see `kHideableOptions`) ──
  HqSection._page('hq.pos', 'نقاط البيع', 'POS points', '/hq/pos-users', 'pos'),
  HqSection._button('hq.pos.points', 'hq.pos', 'منح نقاط', 'Grant points'),
  HqSection._button('hq.pos.add', 'hq.pos', 'إضافة نقطة بيع', 'Onboard POS'),
  HqSection._button('pos.edit', 'hq.pos', 'تعديل', 'Edit'),
  HqSection._button('pos.activity', 'hq.pos', 'سجل الحركة', 'Activity log'),
  HqSection._button('pos.resetPin', 'hq.pos', 'إعادة تعيين الرمز', 'Reset PIN'),
  HqSection._button('pos.password', 'hq.pos', 'تغيير كلمة المرور', 'Change password'),
  HqSection._button('pos.resetTotp', 'hq.pos', 'إعادة تعيين المصادقة', 'Reset 2FA'),
  HqSection._button('hq.pos.move', 'hq.pos', 'نقل إلى وكيل آخر', 'Move to another agent'),
  HqSection._button('pos.stop', 'hq.pos', 'إيقاف / تفعيل', 'Stop / start'),
  HqSection._button('pos.archive', 'hq.pos', 'أرشفة / إعادة تفعيل', 'Archive / restore'),
  HqSection._button('hq.pos.delete', 'hq.pos', 'حذف نهائي', 'Delete permanently'),
  HqSection._button('hq.pos.export', 'hq.pos', 'تصدير Excel', 'Export Excel'),
  HqSection._page('hq.takeBack', 'استرجاع الرصيد', 'Take back balance', '/hq/transfers', 'pos'),
  HqSection._page('hq.slider', 'شريط الصور', 'Home slider', '/hq/slider', 'pos'),
  HqSection._page('hq.app', 'تحميل التطبيق', 'Get the app', '/hq/app-download', 'pos'),

  // ── Catalog ──
  HqSection._page('hq.companies', 'الشركات', 'Companies', '/hq/companies', 'catalog'),
  HqSection._button('hq.companies.edit', 'hq.companies', 'إضافة وتعديل', 'Add and edit'),
  HqSection._button('hq.companies.delete', 'hq.companies', 'حذف', 'Delete'),
  HqSection._page('hq.catalog', 'الكتالوج', 'Catalog', '/hq/definitions', 'catalog'),
  HqSection._button('hq.catalog.edit', 'hq.catalog', 'إضافة وتعديل', 'Add and edit'),
  HqSection._button('hq.catalog.delete', 'hq.catalog', 'حذف', 'Delete'),
  HqSection._page('hq.prices', 'الأسعار', 'Prices', '/hq/pricing', 'catalog'),
  HqSection._button('hq.prices.edit', 'hq.prices', 'تغيير الأسعار', 'Change prices'),
  HqSection._page('hq.nojoom', 'الرابعة', 'Al-Rabiaa', '/hq/nojoom', 'catalog', supplier: Supplier.rabiaa),
  HqSection._button('hq.nojoom.cards', 'hq.nojoom', 'الاتصال والبطاقات', 'Connection and cards'),
  HqSection._button('hq.nojoom.companies', 'hq.nojoom', 'فتح الشركات وإغلاقها', 'Open and close companies'),
  HqSection._button('hq.nojoom.prices', 'hq.nojoom', 'تغيير الأسعار', 'Change prices'),
  HqSection._button('hq.nojoom.amounts', 'hq.nojoom', 'المحفظة ومبالغ الوكلاء', 'Wallet and agents\' amounts'),
  HqSection._page('hq.masal', 'تعبئة آسياسيل', 'Asiacell top-up', '/hq/asiacell', 'catalog', supplier: Supplier.asiacell),
  HqSection._button('hq.masal.cards', 'hq.masal', 'الاتصال والعروض', 'Connection and offers'),
  HqSection._button('hq.masal.companies', 'hq.masal', 'فتح الشركات وإغلاقها', 'Open and close companies'),
  HqSection._button('hq.masal.prices', 'hq.masal', 'تغيير الأسعار', 'Change prices'),
  HqSection._button('hq.masal.amounts', 'hq.masal', 'المحفظة ومبالغ الوكلاء', 'Wallet and agents\' amounts'),
  HqSection._page('hq.templates', 'قوالب القسائم', 'Voucher Templates', '/hq/templates', 'catalog'),

  // ── Communication ──
  HqSection._page('hq.chat', 'المحادثات', 'Conversations', '/hq/chat', 'comms'),
  HqSection._page('hq.notifications', 'الإشعارات', 'Notifications', '/hq/notifications', 'comms'),
  HqSection._button('hq.notifications.send', 'hq.notifications', 'إرسال إشعار', 'Send a notification'),

  // ── Administration ──
  HqSection._page('hq.users', 'المستخدمون / المشرفون', 'Users & supervisors', '/hq/users', 'administration'),
  HqSection._page('hq.companyAccounts', 'حسابات الشركات', 'Company accounts', '/hq/company-accounts', 'administration'),
  HqSection._page('hq.workingHours', 'ساعات العمل', 'Working Hours', '/hq/working-hours', 'administration'),
];

/// The buttons on the section [key], in the order of the list.
List<HqSection> hqButtonsOf(String key) => [for (final s in kHqSections) if (s.page == key) s];

/// The section an address of HQ's belongs to, also when it lies below it (`/hq/entities/<id>/inventory`); null = none.
HqSection? hqSectionAt(String location) => kHqSections
    .where((s) => s.page == null && (location == s.route || location.startsWith('${s.route}/')))
    .firstOrNull;

/// Whether [me] may open [location]. Only a user of HQ with chosen sections is ever refused one here.
bool hqPageOpen(Entity? me, String location) {
  final open = me?.effectiveHqOptions;
  final section = hqSectionAt(location);
  return open == null || section == null || open.contains(section.key);
}

/// Where a user of HQ with chosen sections starts: the first page open to it. Null = this account has no such list, or no
/// page that could open (its only one is of a supplier that was switched off since).
String? hqStartPage(Entity me) {
  final open = me.effectiveHqOptions;
  if (open == null) return null;
  return kHqSections
      .where((s) => s.page == null && open.contains(s.key) && (s.supplier?.onFor(me) ?? true))
      .firstOrNull
      ?.route;
}

/// What [me] can give to one of HQ's users: no more than it has itself, and no page of a supplier that is switched off,
/// except to a user who [has] it already.
List<HqSection> hqOffered(Entity? me, Set<String> has) {
  final mine = me?.effectiveHqOptions;
  final off = {
    for (final s in kHqSections)
      if (me != null && s.supplier != null && !s.supplier!.onFor(me)) s.key,
  };
  return [
    for (final s in kHqSections)
      if ((mine == null || mine.contains(s.key)) && (has.contains(s.key) || !off.contains(s.page ?? s.key))) s,
  ];
}

/// What is not complete about the section [s] for somebody with the lines [open]: «3 من 12» of its buttons, or that it is
/// only read. Null = it has them all, or none to give.
String? hqSectionNote(HqSection s, Iterable<String> open, {required bool ar}) {
  final buttons = hqButtonsOf(s.key);
  final on = buttons.where((b) => open.contains(b.key)).length;
  if (on == buttons.length) return null;
  if (on == 0) return ar ? 'للاطلاع فقط' : 'View only';
  return ar ? '$on من ${buttons.length}' : '$on of ${buttons.length}';
}
