import 'package:inteshar/features/system_activity/domain/operation_log.dart';

/// Turns a logged request into a sentence a human reads (B-108, B-110).
///
/// The activity feed used to print the raw route — an admin saw
/// `POST /api/auth/login` sitting next to a phone number and had to know the API
/// to read their own audit trail. The technical fields are not lost: method,
/// path, action and the rest still show in the row's tap-through detail sheet.
/// This is the headline only.
///
/// B-110: the dictionary covers **every** route the backend exposes — 121
/// distinct paths, GENERATED from the controllers, not guessed. The first pass
/// covered ~40 hand-picked ones and the feed still read as "Request", because
/// those were nearly all writes while READS dominate the log.
///
/// The count was long recorded as 123; that was two parse errors, not two
/// routes — the old snapshot matched inside comments and counted the two
/// disabled `/product/{update,delete}` mappings. `tool/gen_backend_routes.dart`
/// strips comments and is now the single source for both the fixture and the
/// drift test, so this cannot silently rot again.
class LogPhrase {
  /// The human headline, e.g. "Login request" / "طلب تسجيل دخول".
  final String title;

  /// Who it concerns, when known, e.g. "by phone 0770…" / "بالهاتف 0770…".
  final String? by;

  const LogPhrase(this.title, {this.by});

  String get line => by == null || by!.isEmpty ? title : '$title · $by';
}

/// Normalises a logged path so query strings, trailing slashes and casing don't
/// defeat matching. Lowercased — every key below must be lowercase too.
String _norm(String path) {
  var p = path.trim();
  final q = p.indexOf('?');
  if (q >= 0) p = p.substring(0, q);
  if (p.endsWith('/') && p.length > 1) p = p.substring(0, p.length - 1);
  return p.toLowerCase();
}

/// Route → (en, ar). Matched by exact-or-endsWith in insertion order, so the
/// MORE SPECIFIC key must come first: `/product/draw/recover-batch` before
/// `/product/draw/recover` before `/product/draw`.
const Map<String, (String, String)> _routes = {
  // ── Al-Rabiaa's cards (PROD-133) — first: '/me', '/agents' … below would otherwise claim these paths (matching is
  // first-entry-wins on the path's end).
  '/nojoom/me': ('Al-Rabiaa amount (own)', 'مبلغ الرابعة (الحساب نفسه)'),
  '/nojoom/mine/moves': ('Al-Rabiaa amounts from HQ', 'مبالغ الرابعة من الإدارة'),
  '/nojoom/mine/prices': ('Al-Rabiaa prices (own)', 'أسعار الرابعة (الحساب نفسه)'),
  '/nojoom/mine/report': ('Al-Rabiaa sales report (own)', 'تقرير مبيعات الرابعة (الحساب نفسه)'),
  '/nojoom/agents': ('Al-Rabiaa amounts by main agent', 'مبالغ الرابعة حسب الوكيل'),
  '/nojoom/give': ('Al-Rabiaa amount given to a main agent', 'منح وكيل رئيسي مبلغاً من الرابعة'),
  '/nojoom/take-back': ('Al-Rabiaa amount taken back', 'استرجاع مبلغ الرابعة من وكيل'),
  '/nojoom/whole': ('Selling from the whole Al-Rabiaa wallet switched', 'تغيير البيع من محفظة الرابعة كلها'),
  '/nojoom/moves': ('Al-Rabiaa amounts history', 'سجل مبالغ الرابعة'),
  '/nojoom/prices/accounts': ('Al-Rabiaa prices by agent', 'أسعار الرابعة حسب الوكيل'),
  '/nojoom/prices/losses': ('Al-Rabiaa prices below cost', 'أسعار الرابعة الخاسرة'),
  '/nojoom/prices/sync': ('Al-Rabiaa prices back to following', 'إرجاع أسعار الرابعة للمتابعة'),
  '/nojoom/prices': ('Al-Rabiaa prices', 'أسعار الرابعة'),
  '/nojoom/companies/open': ('Al-Rabiaa company opened or closed', 'فتح شركة من الرابعة أو إغلاقها'),
  '/nojoom/companies': ('Al-Rabiaa companies', 'شركات الرابعة'),
  '/nojoom/cards/publish': ('Al-Rabiaa card put on sale or hidden', 'عرض بطاقة من الرابعة أو إخفاؤها'),
  '/nojoom/cards/company': ('Al-Rabiaa card moved to another company', 'نقل بطاقة من الرابعة إلى شركة أخرى'),
  '/nojoom/cards/stock-first': ('Uploaded cards set to sell first', 'تقديم بيع البطاقات المرفوعة'),
  '/nojoom/cards': ('Al-Rabiaa card list', 'قائمة بطاقات الرابعة'),
  '/nojoom/report': ('Al-Rabiaa sales report', 'تقرير مبيعات الرابعة'),

  // ── Asiacell's top-ups and bundles (PROD-057) — first for the same reason.
  '/masal/me': ('Asiacell top-up amount (own)', 'مبلغ تعبئة آسياسيل (الحساب نفسه)'),
  '/masal/mine/moves': ('Asiacell top-up amounts from HQ', 'مبالغ تعبئة آسياسيل من الإدارة'),
  '/masal/mine/prices': ('Asiacell top-up prices (own)', 'أسعار تعبئة آسياسيل (الحساب نفسه)'),
  '/masal/mine/report': ('Asiacell top-up sales report (own)', 'تقرير مبيعات تعبئة آسياسيل (الحساب نفسه)'),
  '/masal/agents': ('Asiacell top-up amounts by main agent', 'مبالغ تعبئة آسياسيل حسب الوكيل'),
  '/masal/give': ('Asiacell top-up amount given to a main agent', 'منح وكيل رئيسي مبلغاً من تعبئة آسياسيل'),
  '/masal/take-back': ('Asiacell top-up amount taken back', 'استرجاع مبلغ تعبئة آسياسيل من وكيل'),
  '/masal/whole': ('Selling from the whole Asiacell wallet switched', 'تغيير البيع من محفظة تعبئة آسياسيل كلها'),
  '/masal/moves': ('Asiacell top-up amounts history', 'سجل مبالغ تعبئة آسياسيل'),
  '/masal/prices/accounts': ('Asiacell top-up prices by agent', 'أسعار تعبئة آسياسيل حسب الوكيل'),
  '/masal/prices/losses': ('Asiacell top-up prices below cost', 'أسعار تعبئة آسياسيل الخاسرة'),
  '/masal/prices/sync': ('Asiacell top-up prices back to following', 'إرجاع أسعار تعبئة آسياسيل للمتابعة'),
  '/masal/prices': ('Asiacell top-up prices', 'أسعار تعبئة آسياسيل'),
  '/masal/companies/open': ('Asiacell top-up opened or closed', 'فتح تعبئة آسياسيل أو إغلاقها'),
  '/masal/companies': ('Asiacell top-up opening checked', 'الاطلاع على فتح تعبئة آسياسيل'),
  '/masal/cards/publish': ('Asiacell top-up or bundle put on sale or hidden', 'عرض تعبئة أو باقة من آسياسيل أو إخفاؤها'),
  '/masal/cards/company': ('Asiacell top-up or bundle moved to another company', 'نقل تعبئة أو باقة من آسياسيل إلى شركة أخرى'),
  '/masal/cards/stock-first': ('Uploaded cards set to sell first', 'تقديم بيع البطاقات المرفوعة'),
  '/masal/cards': ('Asiacell top-ups and bundles', 'تعبئات آسياسيل وباقاتها'),
  '/masal/groups': ('Asiacell bundle groups', 'مجموعات باقات آسياسيل'),
  '/masal/report': ('Asiacell top-up sales report', 'تقرير مبيعات تعبئة آسياسيل'),
  '/masal/webhook': ('Message from Masal', 'رسالة من ماسال'),

  // ── auth ────────────────────────────────────────────────────────────────
  '/auth/login': ('Login request', 'طلب تسجيل دخول'),
  '/auth/logout': ('Signed out', 'تسجيل خروج'),
  '/auth/renew': ('Session renewed', 'تجديد الجلسة'), // PROD-081
  '/auth/change-password': ('Password change', 'تغيير كلمة المرور'),
  '/auth/forgot-password': ('Password help requested', 'طلب مساعدة بكلمة المرور'),
  '/auth/set-pin': ('POS PIN set', 'تعيين الرمز السري'),
  '/auth/verify-pin': ('POS unlock attempt', 'محاولة فتح نقطة البيع'),
  '/auth/pos-lock/off': ('POS PIN switched off', 'إيقاف طلب رمز نقطة البيع'), // PROD-193
  '/auth/pos-lock/on': ('POS PIN switched on', 'تفعيل طلب رمز نقطة البيع'),

  // ── selling (the events that matter most in an audit) ────────────────────
  '/product/sendforprinting': ('Voucher sold', 'بيع كرت'),
  '/product/draw-bulk': ('Bulk voucher sale', 'بيع عدة كروت'),
  '/product/draw/recover-batch': ('Bulk sale recovery', 'استرجاع بيع متعدد'),
  '/product/draw/recover': ('Sale recovery', 'استرجاع عملية بيع'),
  '/product/draw': ('Voucher drawn', 'سحب كرت'),
  '/product/bulk-quote': ('Bulk sale quote', 'تسعير بيع متعدد'),
  '/product/confirmprint': ('Print confirmed', 'تأكيد الطباعة'),
  '/product/print-operations/summary': ('Sales totals', 'إجماليات المبيعات'),
  '/product/print-operations': ('Print history', 'سجل الطباعة'),
  '/product/trace': ('Card search by serial number', 'البحث عن كرت برقم السيريال'), // PROD-207

  // ── stock ───────────────────────────────────────────────────────────────
  '/product/batch': ('Voucher batch uploaded', 'رفع دفعة كروت'),
  '/product/create': ('Vouchers uploaded', 'رفع كروت'),
  '/product/setstatus': ('Voucher status corrected', 'تصحيح حالة كرت'),
  '/product/setpin': ('Voucher code corrected', 'تعديل رمز كرت'),
  '/product/update': ('Voucher updated', 'تعديل كرت'),
  '/product/delete': ('Voucher deleted', 'حذف كرت'),
  '/product/sellable': ('Sellable stock', 'المخزون القابل للبيع'),
  '/product/summarybyentity': ('Stock summary', 'ملخص المخزون'),
  '/product/readbyentityandsku': ('Stock by category', 'المخزون حسب الفئة'),
  '/product/readbyentityvalue': ('Stock value', 'قيمة المخزون'),
  '/product/readfullinventoryvalue': ('Inventory value', 'قيمة المخزون الكلية'),
  '/product/readbyentity': ('Stock list', 'قائمة المخزون'),
  '/product/read': ('Voucher lookup', 'استعلام كرت'),
  '/inventory/batch/export': ('Batch exported', 'تصدير دفعة'),
  '/inventory/batch/pause': ('Batch paused', 'إيقاف دفعة'),
  '/inventory/withdraw': ('Stock withdrawn from an agent', 'سحب كروت من مخزن وكيل'),
  // C-19. Order matters — the match is a substring test, so `/inventory/retire`
  // would swallow both of the longer keys if it came first.
  '/inventory/transfer': ('Stock moved between agents', 'تحويل كروت بين الوكلاء'),
  '/inventory/retire/restore': ('Retired stock restored', 'إرجاع كروت مسحوبة نهائياً'),
  '/inventory/retired': ('Retired stock list', 'قائمة الكروت المسحوبة نهائياً'),
  '/inventory/retire': ('Stock retired permanently', 'إخراج كروت من السستم نهائياً'),
  '/inventory/batch/withdraw': ('Batch withdrawn', 'سحب دفعة'),
  '/inventory/batch/lock': ('Code for the batch buttons', 'رمز أزرار الدفعات'), // PROD-212
  '/inventory/batches': ('Batch list', 'قائمة الدفعات'),
  '/inventory/batches/mine': ('My batches', 'دفعاتي'), // PROD-083
  '/inventory/batch': ('Batch deleted', 'حذف دفعة'),

  // ── categories (product definitions) ─────────────────────────────────────
  '/definition/create': ('Category created', 'إنشاء فئة'),
  '/definition/update': ('Category updated', 'تعديل فئة'),
  '/definition/template': ('Category print template saved', 'حفظ قالب طباعة فئة'), // PROD-023
  '/definition/delete': ('Category deleted', 'حذف فئة'),
  '/definition/adopt-code': ('Cards put back under their category', 'إرجاع كروت إلى فئتها'), // PROD-056
  '/definition/sync-names': ('Card names synced with their categories', 'مزامنة أسماء الكروت مع فئاتها'), // PROD-056
  '/definition/restrictions': ('Category restrictions', 'قيود الفئات'),
  '/definition/restrict': ('Category restricted', 'تقييد فئة'),
  '/definition/readall': ('Category list', 'قائمة الفئات'),
  '/definition/read': ('Category lookup', 'استعلام فئة'),

  // ── money ───────────────────────────────────────────────────────────────
  '/balance/reclaim': ('Balance taken back', 'استرجاع رصيد'),
  '/balance/grant': ('Balance transfer', 'تحويل رصيد'),
  '/balance/bulk': ('Balances of listed accounts', 'أرصدة الحسابات المعروضة'),
  '/balance/children-credit': ('Credit of the accounts below', 'رصيد الحسابات التابعة'),
  '/balance/grants': ('Transfer history', 'سجل التحويلات'),
  '/balance': ('Balance check', 'استعلام رصيد'),

  // ── the link with Masal, for Asiacell's top-ups (PROD-057) ──────────────
  '/supplier/masal/connection': ('Masal connected or disconnected', 'وصل ماسال أو فصلها'),
  '/supplier/masal/test': ('Masal connection tested', 'اختبار الاتصال بماسال'),
  '/supplier/masal/wallet/add': ('Added to HQ\'s Asiacell top-up amount', 'إضافة إلى مبلغ الإدارة لتعبئة آسياسيل'),
  '/supplier/masal/wallet/take-off': ('Taken off HQ\'s Asiacell top-up amount', 'خصم من مبلغ الإدارة لتعبئة آسياسيل'),
  '/supplier/masal/wallet/use': ('Asiacell top-up wallet that counts chosen', 'اختيار محفظة تعبئة آسياسيل المعتمدة'),
  '/supplier/masal/low-below': ('Masal low-wallet alert set', 'ضبط تنبيه انخفاض محفظة ماسال'),
  '/supplier/masal/sync': ('Masal\'s list read again', 'قراءة قائمة ماسال من جديد'),
  '/supplier/masal/orders': ('Asiacell top-up sales', 'مبيعات تعبئة آسياسيل'),
  '/supplier/masal/reconcile': ('Unconfirmed Asiacell top-ups checked', 'فحص تعبئات آسياسيل غير المؤكدة'),
  '/supplier/masal/status': ('Masal status', 'حالة ماسال'),
  '/live/check': ('Customer\'s number checked before a top-up', 'فحص رقم الزبون قبل التعبئة'),

  // ── the link with Al-Rabiaa (PROD-133) ──────────────────────────────────
  '/supplier/connection': ('Al-Rabiaa connected or disconnected', 'وصل الرابعة أو فصلها'),
  '/supplier/test': ('Al-Rabiaa connection tested', 'اختبار الاتصال بالرابعة'),
  '/supplier/wallet/add': ('Added to HQ\'s Al-Rabiaa amount', 'إضافة إلى مبلغ الإدارة لبطاقات الرابعة'),
  '/supplier/wallet/take-off': ('Taken off HQ\'s Al-Rabiaa amount', 'خصم من مبلغ الإدارة لبطاقات الرابعة'),
  '/supplier/wallet/use': ('Al-Rabiaa wallet that counts chosen', 'اختيار محفظة الرابعة المعتمدة'),
  '/supplier/low-below': ('Al-Rabiaa low-wallet alert set', 'ضبط تنبيه انخفاض محفظة الرابعة'),
  '/supplier/nojoom/sync': ('Al-Rabiaa card list read again', 'قراءة قائمة الرابعة من جديد'),
  '/supplier/offers/unmap': ('Al-Rabiaa card stopped in a governorate', 'إيقاف بيع بطاقة من الرابعة في محافظة'),
  '/supplier/offers/map': ('Al-Rabiaa card sold in a governorate', 'بيع بطاقة من الرابعة في محافظة'),
  '/supplier/offers': ('Al-Rabiaa offers', 'عروض الرابعة'),
  '/supplier/orders': ('Al-Rabiaa sales', 'مبيعات الرابعة'),
  '/supplier/reconcile': ('Unconfirmed Al-Rabiaa sales checked', 'فحص مبيعات الرابعة غير المؤكدة'),
  '/supplier/simulator/faults': ('Simulator faults armed', 'تفعيل أعطال المحاكي'),
  '/supplier/simulator/reset': ('Simulator reset', 'إعادة ضبط المحاكي'),
  '/supplier/simulator/stock': ('Simulator stock set', 'ضبط مخزون المحاكي'),
  '/supplier/simulator/refund': ('Simulator refund', 'إرجاع في المحاكي'),
  '/supplier/simulator/bein': ('Simulator BeIN status set', 'ضبط حالة BeIN في المحاكي'),
  '/supplier/simulator/wallet': ('Simulator wallet set', 'ضبط محفظة المحاكي'),
  '/supplier/simulator': ('Simulator state', 'حالة المحاكي'),
  '/supplier/statement/refresh': ('Al-Rabiaa\'s own sales list read again', 'إعادة قراءة كشف الرابعة'),
  '/supplier/statement': ('Monthly check with Al-Rabiaa', 'المطابقة الشهرية مع الرابعة'),
  '/supplier/status': ('Al-Rabiaa status', 'حالة الرابعة'),
  '/live/bein-provinces': ('BeIN provinces', 'محافظات BeIN'),
  '/live/activation/receiver': ('Al-Rabiaa receiver checked', 'التحقق من جهاز الرابعة'),
  '/live/activation': ('Al-Rabiaa receiver activation', 'تفعيل جهاز الرابعة'),
  '/pricing/set-bulk': ('Prices uploaded', 'رفع الأسعار'),
  '/pricing/set': ('Price set', 'تعديل سعر'),
  '/pricing/catalog': ('Price list', 'قائمة الأسعار'),
  '/pricing/unpriced-agents': ('Unpriced agents check', 'فحص الوكلاء بلا أسعار'),
  // PROD-040: HQ opened the price-change log.
  '/price-changes': ('Price-change log opened', 'فتح سجل تغيير الأسعار'),
  // PROD-026: a Main Agent opens pricing with the authenticator code; leaving closes it.
  '/pricing/unlock': ('Prices opened with the code', 'فتح الأسعار برمز المصادقة'),
  '/pricing/lock': ('Prices closed', 'إغلاق الأسعار'),

  // ── POS quota / network ─────────────────────────────────────────────────
  '/pos-quota/network/summary': ('POS network summary', 'ملخص شبكة نقاط البيع'),
  '/pos-quota/network/export': ('POS Excel export', 'تصدير نقاط البيع'), // PROD-091
  '/pos-quota/network': ('POS network', 'شبكة نقاط البيع'),
  '/pos-quota/reclaim': ('POS points taken back', 'استرجاع نقاط بيع'),
  '/pos-quota/children': ('Free POS points of the sub-agents', 'نقاط البيع المتاحة عند الوكلاء الفرعيين'), // PROD-200
  '/pos-quota/grants': ('POS slot history', 'سجل حصص نقاط البيع'),
  '/pos-quota/grant': ('POS slots granted', 'منح حصص نقاط بيع'),
  '/pos-quota': ('POS quota', 'حصة نقاط البيع'),

  // ── POS points ──────────────────────────────────────────────────────────
  '/pos-users/onboard': ('POS point created', 'إنشاء نقطة بيع'),
  '/pos-users/archived': ('Archived POS points', 'قائمة نقاط البيع المؤرشفة'),
  '/pos-users/export': ('POS data exported', 'تصدير بيانات نقطة بيع'),
  '/pos-users/activity': ('POS activity log', 'سجل حركة نقطة البيع'), // PROD-059
  '/pos-users/purge': ('POS point deleted permanently', 'حذف نهائي لنقطة بيع'),
  '/pos-users/restore': ('POS point restored', 'إعادة تفعيل نقطة بيع'),
  '/pos-users/move': ('POS point moved to another agent', 'نقل نقطة بيع إلى وكيل آخر'), // PROD-109
  '/pos-users/revoke': ('POS point archived', 'أرشفة نقطة بيع'),
  '/pos-users/reset-password': ('POS password reset', 'إعادة تعيين كلمة مرور نقطة بيع'),
  '/pos-users/reset-pin': ('POS PIN reset', 'إعادة تعيين رمز نقطة بيع'),
  '/pos-users/reset-totp': ('POS 2FA reset', 'إعادة تعيين تحقق نقطة بيع'),
  '/pos-users/update': ('POS point updated', 'تعديل نقطة بيع'),
  '/pos-users/list/page': ('POS points list', 'قائمة نقاط البيع'),
  '/pos-users/list': ('POS points list', 'قائمة نقاط البيع'),
  '/pos/confirm-location': ('POS location confirmed', 'تأكيد موقع نقطة البيع'),
  '/pos/statement/page': ('POS statement page', 'صفحة كشف حساب نقطة البيع'),
  '/pos/statement': ('POS statement', 'كشف حساب نقطة البيع'),

  // ── accounts ────────────────────────────────────────────────────────────
  '/entity/users/resettotp': ('2FA reset', 'إعادة تعيين التحقق بخطوتين'),
  '/entity/users/add': ('User added', 'إضافة مستخدم'),
  // UX-156: /remove keeps its path but no longer destroys the account — it
  // archives it. The sentence has to say what actually happened, or the audit
  // trail reads as a delete that never occurred.
  '/entity/users/archived': ('Archived users', 'قائمة المستخدمين المؤرشفين'),
  '/entity/users/restore': ('User restored', 'إعادة تفعيل مستخدم'),
  '/entity/users/remove': ('User archived', 'أرشفة مستخدم'),
  '/entity/users/update': ('User updated', 'تعديل مستخدم'),
  '/entity/users': ('User list', 'قائمة المستخدمين'),
  '/entity/create': ('Account created', 'إنشاء حساب'),
  '/entity/update': ('Account updated', 'تعديل حساب'),
  '/entity/dependents': ('Checked what an account holds', 'فحص الحسابات التابعة'),
  '/entity/delete': ('Account deleted', 'حذف حساب'),
  '/entity/setactive': ('Account enabled or disabled', 'تفعيل أو إيقاف حساب'),
  '/entity/resetpassword': ('Password reset', 'إعادة تعيين كلمة المرور'),
  '/entity/workinghours': ('Working hours changed', 'تعديل ساعات العمل'),
  '/entity/branding': ('Branding loaded', 'تحميل الهوية'),
  '/entity/children': ('Sub-accounts list', 'قائمة الحسابات الفرعية'),
  '/entity/chain': ('Parent accounts', 'الحسابات الأعلى'),
  '/entity/readwithchildren': ('Account tree', 'شجرة الحسابات'),
  '/entity/getwithchildren': ('Account tree', 'شجرة الحسابات'),
  '/entity/readall': ('Account list', 'قائمة الحسابات'),
  '/entity/search': ('Account search', 'بحث في الحسابات'),
  '/entity/summary': ('Accounts overview', 'نظرة عامة على الحسابات'),
  '/entity/posstats': ('POS statistics', 'إحصائيات نقاط البيع'),
  '/entity/me': ('Session loaded', 'تحميل الجلسة'),
  '/entity/read': ('Account lookup', 'استعلام حساب'),

  // ── companies ───────────────────────────────────────────────────────────
  '/company/create': ('Company created', 'إنشاء شركة'),
  '/company/update': ('Company updated', 'تعديل شركة'),
  '/company/template': ('Company print template saved', 'حفظ قالب طباعة شركة'), // PROD-023
  '/company/delete': ('Company deleted', 'حذف شركة'),
  '/company/restrictions': ('Company restrictions', 'قيود الشركات'),
  '/company/restrict': ('Company restricted', 'تقييد شركة'),
  '/company/readall': ('Company list', 'قائمة الشركات'),
  '/company/read': ('Company lookup', 'استعلام شركة'),

  // ── company accounts (PROD-037: Asiacell / Zain read-only logins) ────────
  '/company-portal/uploads': ('Company uploads report opened', 'فتح تقرير الشركة للكروت المرفوعة'),
  '/company-portal/exported': ('Company report saved as Excel', 'حفظ تقرير الشركة كملف Excel'),
  '/company-portal/me': ('Company page opened', 'فتح صفحة حساب الشركة'),
  '/company-accounts/activity': ('Company account activity viewed', 'عرض نشاط حساب شركة'),
  '/company-accounts/password': ('Company account password set', 'تعيين كلمة مرور حساب شركة'),
  '/company-accounts/active': ('Company account switched on or off', 'تشغيل أو إيقاف حساب شركة'),
  '/company-accounts': ('Company accounts', 'حسابات الشركات'),

  // ── transfers (legacy transaction flow) ──────────────────────────────────
  '/transactions/create': ('Transfer created', 'إنشاء تحويل'),
  '/transactions/update': ('Transfer updated', 'تعديل تحويل'),
  '/transactions/delete': ('Transfer deleted', 'حذف تحويل'),
  '/transactions/feed': ('Transfers feed', 'تدفق التحويلات'),
  '/transactions/recent': ('Recent transfers', 'أحدث التحويلات'),
  '/transactions/page': ('Transfers list', 'قائمة التحويلات'),
  '/transactions/readall': ('Transfers list', 'قائمة التحويلات'),
  '/transactions/read': ('Transfer lookup', 'استعلام تحويل'),

  // ── messaging ───────────────────────────────────────────────────────────
  '/chat/send': ('Message sent', 'إرسال رسالة'),
  '/chat/read': ('Messages read', 'قراءة الرسائل'),
  '/chat/messages': ('Conversation opened', 'فتح المحادثة'),
  '/chat/threads': ('Conversations list', 'قائمة المحادثات'),
  '/notifications': ('Notification sent', 'إرسال إشعار'),
  '/notifications/sent': ('Sent notifications list', 'قائمة الإشعارات المرسلة'),
  '/notifications/bell': ('Notifications opened in the app', 'فتح الإشعارات في التطبيق'), // PROD-208
  '/notifications/seen': ('Notifications seen', 'قراءة الإشعارات'),

  // ── reports ─────────────────────────────────────────────────────────────
  '/reports/balances': ('Balances report', 'تقرير الأرصدة'),
  '/reports/sales': ('Sales report', 'تقرير المبيعات'),
  '/reports/transfers': ('Transfers report', 'تقرير التحويلات'),
  // PROD-045: the same report, one row per upload (before '/reports/uploads': first match wins).
  '/reports/uploads/batches': ('Uploads report', 'تقرير الكروت المرفوعة'),
  '/reports/uploads': ('Uploads report', 'تقرير الكروت المرفوعة'),
  '/reports/prices/agents': ('Prices of all agents exported', 'تصدير أسعار كل الوكلاء'), // PROD-205
  '/reports/prices': ('Prices report', 'تقرير الأسعار'), // PROD-053

  // ── oversight / platform ────────────────────────────────────────────────
  '/admin/overview': ('Oversight dashboard', 'لوحة المتابعة'),
  '/admin/users': ('User directory', 'دليل المستخدمين'),
  '/logs/client': ('App error reported', 'تقرير خطأ من التطبيق'),
  '/logs/read': ('Activity entry opened', 'فتح سجل نشاط'),
  '/logs': ('Activity log', 'سجل النشاط'),
  '/slider/reorder': ('Slider reordered', 'ترتيب الشرائح'),
  '/slider': ('Slider', 'الشرائح'),
  '/storage/upload': ('File uploaded', 'رفع ملف'),

  // ── app updates ─────────────────────────────────────────────────────────
  '/app/upload-apk': ('App file uploaded', 'رفع ملف التطبيق'),
  '/app/release': ('App release published', 'نشر إصدار جديد'),
  '/app/download': ('App downloaded', 'تنزيل التطبيق'),
  '/app/check': ('Update check', 'فحص التحديثات'),
  '/app/latest': ('Update check', 'فحص التحديثات'),
};

/// Routes carrying an id in the middle, which `endsWith` can't match.
const List<(String prefix, String suffix, String en, String ar)> _patterns = [
  ('/notifications/', '/read', 'Notification read', 'قراءة إشعار'),
  ('/supplier/masal/orders/', '/resolve', 'Asiacell top-up sale settled by HQ', 'حسم عملية تعبئة آسياسيل'),
  ('/supplier/orders/', '/resolve', 'Al-Rabiaa sale settled by HQ', 'حسم عملية بيع من الرابعة'),
];

/// Path-prefix families where the tail varies (a settings key, a slider id).
const List<(String prefix, String en, String ar)> _prefixes = [
  ('/settings/', 'Platform setting changed', 'تعديل إعداد النظام'),
  ('/health/', 'Health check', 'فحص النظام'),
  ('/slider/', 'Slider updated', 'تعديل الشرائح'),
];

/// Fallback — a translated "request", never a URL.
const _fallback = ('Request', 'طلب');

LogPhrase logPhrase(OperationLog log, {required bool ar}) {
  String pick((String, String) p) => ar ? p.$2 : p.$1;

  final by = log.userPhone.trim().isEmpty
      ? null
      : (ar ? 'بالهاتف ${log.userPhone}' : 'by phone ${log.userPhone}');

  final path = _norm(log.path);
  if (path.isEmpty) {
    // Client-side entries carry an action instead of a route.
    final action = log.action.trim();
    return LogPhrase(action.isNotEmpty ? action : pick(_fallback), by: by);
  }

  final p = path.startsWith('/api') ? path.substring(4) : path;

  for (final e in _routes.entries) {
    if (p == e.key || p.endsWith(e.key)) return LogPhrase(pick(e.value), by: by);
  }
  for (final (prefix, suffix, en, arT) in _patterns) {
    if (p.contains(prefix) && p.endsWith(suffix)) {
      return LogPhrase(ar ? arT : en, by: by);
    }
  }
  for (final (prefix, en, arT) in _prefixes) {
    if (p.contains(prefix)) return LogPhrase(ar ? arT : en, by: by);
  }
  return LogPhrase(pick(_fallback), by: by);
}
