import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:file_picker/file_picker.dart';
import 'package:inteshar/core/api/error_mapper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/core/geo/governorates.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/core/files/report_export.dart';
import 'package:inteshar/features/entities/data/entity_repository.dart';
import 'package:inteshar/features/entities/domain/entity_summary_row.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/entities/presentation/confirm_code_dialog.dart';
import 'package:inteshar/features/pricing/data/pricing_repository.dart';
import 'package:inteshar/features/pricing/domain/agent_price_matrix.dart';
import 'package:inteshar/features/pricing/domain/price_filter.dart';
import 'package:inteshar/features/pricing/domain/price_sheet.dart';
import 'package:inteshar/features/pricing/domain/pricing_models.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/entity_search_picker.dart';
import 'package:inteshar/shared/widgets/error_state.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';
import 'package:inteshar/shared/widgets/responsive.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Test seam for the UX-88 write confirmations. A price upload's snackbar is the
/// only report the operator gets about a 200-row write, and its wording is
/// decided by arithmetic (full vs short) plus Arabic number agreement — neither
/// visible in a widget test. Assert the strings.
PricingStrings pricingStringsFor(bool ar) => _S(ar);

typedef PricingStrings = _S;

class _S {
  final bool ar;
  const _S(this.ar);
  factory _S.of(BuildContext c) =>
      _S(Localizations.localeOf(c).languageCode == 'ar');
  String p(String en, String arT) => ar ? arT : en;

  String get eyebrow => p('Pricing', 'التسعير');
  String get title => p('Prices', 'الأسعار');
  String get subtitle =>
      p('Set your selling price per category', 'حدّد سعر بيعك لكل فئة');
  String get balanceLabel => p('Inventory worth', 'قيمة المخزون');
  // UX-20: two large IQD figures live one tap apart — this one and the
  // dashboard's الرصيد (base − grantsOut). They never agree, so each has to
  // state what it is made of instead of leaving the operator to guess.
  String get worthBasis =>
      p('available × official price', 'المتوفر × السعر الرسمي');
  String unpriced(int n) => p('$n unpriced', '$n بدون سعر');
  String get official => p('Official', 'الرسمي');
  // UX-21: "الرسمي" alone never said which side of the trade it is. For an agent
  // pricing its own account the platform default IS what it pays — its cost.
  String get officialCost => p('Official (your cost)', 'الرسمي (كلفتك)');
  // UX-01: …except at HQ, which SETS that default on `ProductDefinition` and buys
  // from nobody. "كلفتك" on the platform's own screen names a cost that does not
  // exist, so HQ gets the default named as what it is.
  String get officialDefault =>
      p('Official (platform default)', 'الرسمي (الافتراضي)');
  String get yourPrice => p('Your price', 'سعرك');
  // UX-23: with a sub-agent selected, "سعرك" is a lie on every field and, worse,
  // on the exported sheet's column header — two agents, two sheets, one column
  // name is exactly how the wrong prices get uploaded to the wrong agent.
  String priceOf(String agent) => p('$agent’s price', 'سعر $agent');
  // UX-21: the one number the business runs on, computed instead of subtracted
  // 40 times by hand. "Margin" only when it IS the caller's margin.
  String get margin => p('Your margin', 'هامشك');
  String get vsOfficial => p('vs official', 'الفرق عن الرسمي');
  String get belowCost => p('below cost', 'دون الكلفة');
  // Pricing someone else's account, the official price is not THEIR cost (their
  // cost is my price), so the warning stays factual about what it compared.
  String get belowOfficial => p('below official', 'دون السعر الرسمي');
  String get available => p('Available', 'المتوفر');
  String get lineValue => p('Value', 'القيمة');
  // UX-22: the value readout is deliberately independent of the price typed
  // (B-082 — stock is valued at the platform price). Say so, or lowering a price
  // and watching it not move reads as "it didn't save".
  String get atOfficialPrice => p('at official price', 'بالسعر الرسمي');
  String get save => p('Save prices', 'حفظ الأسعار');
  // UX-09: the Save is ONE request now, and it says how many rows the server
  // reported back rather than "done" over a write that may have stopped short.
  String savedN(int n) => p(
      n == 1 ? '1 price saved' : '$n prices saved',
      'تم حفظ ${pricesPhrase(n)}');
  String savedPartial(int applied, int total) => p(
      'Saved $applied of $total prices — reloading to show what applied',
      'تم حفظ $applied من $total سعر — يُعاد التحميل لعرض ما طُبّق');

  /// Arabic agrees a counted noun three different ways, so one "$n سعر" template
  /// reads wrong for most values. Dual for 2, broken plural for 3–10, accusative
  /// singular from 11 up. (A "من"-comparison like "$applied من $total سعر" keeps
  /// the singular and is already correct — these are for the standalone counts.)
  String pricesPhrase(int n) => p(
      n == 1 ? '1 price' : '$n prices',
      switch (n) {
        1 => 'سعر واحد',
        2 => 'سعرين',
        <= 10 => '$n أسعار',
        _ => '$n سعراً',
      });

  String accountsPhrase(int n) => p(
      n == 1 ? '1 account' : '$n accounts',
      switch (n) {
        1 => 'حساب واحد',
        2 => 'حسابين',
        <= 10 => '$n حسابات',
        _ => '$n حساباً',
      });
  String get nothingToSave =>
      p('No price changes to save', 'لا توجد تغييرات على الأسعار');
  // The whole batch is one request, so a failure is all-or-nothing on the wire
  // — say so instead of leaving the operator to guess how far it got.
  String get saveFailedNone => p('No prices were saved', 'لم يتم حفظ أي سعر');
  String get uncategorized => p('Uncategorized', 'بدون شركة');
  String get empty =>
      p('No categories in the catalog yet.', 'لا توجد فئات في الكتالوج بعد.');
  String get byGovernorate => p('By governorate', 'حسب المحافظة');
  String get untagged => p('No region', 'بدون محافظة');
  String get allRegions => p('All regions', 'كل المحافظات');
  String get unauthorized =>
      p('Pricing access not granted', 'لا تملك صلاحية إدارة الأسعار');
  // PROD-026: a Main Agent opens pricing with the authenticator code, every time.
  String get unlockTitle => p('Authentication code', 'رمز المصادقة');
  String get unlockBody => p('Enter the code from your authenticator app to open prices.',
      'أدخل الرمز من تطبيق المصادقة لفتح الأسعار.');
  String get unlockOpen => p('Open prices', 'فتح الأسعار');
  String get unlockWrong =>
      p('That code is not right. Try the current code.', 'الرمز غير صحيح. أدخل الرمز الحالي.');
  String get lockedBody => p('Prices are locked. Enter your authenticator code to open them.',
      'الأسعار مقفلة. أدخل رمز المصادقة لفتحها.');
  String get lockedButton => p('Enter the code', 'إدخال الرمز');
  String get exportXlsx => p('Export', 'تصدير');
  String get uploadXlsx => p('Upload', 'رفع');
  // UX-10: the spreadsheet round trip IS the tool for "set 200 prices", but it
  // sat in the page header looking like chrome while the grid below invited
  // hand-typing. It belongs beside the grid it replaces, saying what it is for.
  String get bulkTitle => p('Bulk price update', 'تحديث الأسعار بالجملة');
  String get bulkHint => p(
      'Download these rows as Excel, edit the price column, upload it back — faster than typing each one.',
      'نزّل هذه الصفوف كملف Excel، عدّل عمود السعر، ثم أعد رفعه — أسرع من كتابة كل صف.');
  // PROD-041 (client 29 Nov, the owner 30 Nov): one sheet with a price column per agent, uploaded back.
  String get exportAll => p('Export all', 'تصدير الكل');
  String exportAllTip(EntityType? tier) => switch (tier) {
        EntityType.AGENT1 => p('One sheet: a price column for each main agent', 'ملف واحد: عمود أسعار لكل وكيل رئيسي'),
        EntityType.AGENT2 => p('One sheet: a price column for each sub-agent', 'ملف واحد: عمود أسعار لكل وكيل فرعي'),
        _ => p('One sheet: a price column for each agent', 'ملف واحد: عمود أسعار لكل وكيل'),
      };
  String get matrixSheet => p('Prices', 'الأسعار');
  String get matrixNotesSheet => p('Notes', 'ملاحظات');
  String get matrixIdRow => p('Agent ID — do not edit this row', 'معرّف الوكيل — لا تعدّل هذا الصف');
  List<String> get matrixNotes => [
        p('One column per agent. Change the prices you want, then upload the file on the Prices page (Upload).',
            'عمود لكل وكيل. عدّل الأسعار التي تريدها ثم ارفع الملف من صفحة الأسعار (رفع).'),
        p('A grey italic price is what the agent inherits: it has no price of its own yet.',
            'السعر الرمادي المائل هو السعر الموروث: لم يُحدَّد للوكيل سعر خاص بعد.'),
        p('An empty cell, or a price left as it is, changes nothing.',
            'الخانة الفارغة، أو السعر المتروك كما هو، لا يغيّر شيئًا.'),
        p('Do not edit the second row: it tells the upload which agent each column belongs to.',
            'لا تعدّل الصف الثاني: منه يعرف الرفع لأي وكيل كل عمود.'),
        p('Asiacell / Zain: a price below what the agent inherits is not saved; the upload lists each one.',
            'آسيا سيل / زين: السعر الأقل من سعر الجهة الأعلى لا يُحفظ، ويُعرض كل واحد منها عند الرفع.'),
      ];
  String get matrixTitle => p('Prices for all agents', 'أسعار كل الوكلاء');
  String matrixSummary(int prices, int agents) => p(
      '${pricesPhrase(prices)} to change, for ${accountsPhrase(agents)}',
      'سيتغيّر ${pricesPhrase(prices)} لـ ${accountsPhrase(agents)}');
  String get matrixNothing => p('The sheet changes no price.', 'الملف لا يغيّر أي سعر.');
  String matrixUnchanged(int n) => p('$n unchanged', '$n بدون تغيير');
  String matrixSkipped(int n) =>
      p('$n skipped (zero, or a category the agent does not have)', '$n تم تجاهلها (صفر، أو فئة ليست لدى الوكيل)');
  String matrixUnreadable(int n) => p('$n cells are not numbers', '$n خانة ليست رقمًا');
  String matrixForeign(String names) =>
      p('Not your agents, so ignored: $names', 'ليسوا من وكلائك، فتم تجاهلهم: $names');
  String matrixBelowFloorTitle(int n) => p(
      '${pricesPhrase(n)} not saved — below the floor (Asiacell / Zain)',
      'لم يُحفظ ${pricesPhrase(n)} — أقل من سعر الجهة الأعلى (آسيا سيل / زين)');
  String matrixBelowFloorLine(String agent, String category, String price, String floor) => p(
      '$agent · $category: $price (lowest allowed $floor)',
      '$agent · $category: $price (الحد الأدنى $floor)');
  String get ok => p('OK', 'حسنًا');
  // PROD-043 (call with the client, 29 Nov): the top of the page folds away so the price list has the screen.
  String get foldTop => p('Hide', 'إخفاء');
  String get unfoldTop => p('Show', 'إظهار');
  String get foldTopTip => p('Hide the top of the page to see more prices', 'إخفاء أعلى الصفحة لعرض أسعار أكثر');
  String get unfoldTopTip =>
      p('Show the inventory worth, search and Excel again', 'إظهار قيمة المخزون والبحث والإكسل من جديد');
  String get applyToSelf => p('Apply to me', 'تطبيق على حسابي');
  String get alsoAgents => p('Also apply to agents…', 'تطبيق على وكلاء أيضاً…');
  // B-125: apply one sheet to every sub-agent in one action.
  // UX-01: named for the tier actually in the list. HQ's direct children are MAIN
  // agents, so "كل وكلائي الفرعيين" on the HQ screen would describe the wrong set
  // of accounts the sheet is about to overwrite.
  String allTargets(int n, EntityType? tier) => switch (tier) {
        EntityType.AGENT1 =>
          p('All my main agents ($n)', 'كل وكلائي الرئيسيين ($n)'),
        EntityType.AGENT2 =>
          p('All my sub-agents ($n)', 'كل وكلائي الفرعيين ($n)'),
        _ => p('All my agents ($n)', 'كل وكلائي ($n)'),
      };
  String get clearTargets => p('Clear', 'مسح');
  String get colSku => p('SKU', 'الرمز');
  String get colName => p('Name', 'الاسم');
  String get colGov => p('Governorate', 'المحافظة');
  String get searchHint => p('Search category, SKU or company…', 'ابحث بالفئة أو الرمز أو الشركة…');
  String get company => p('Company', 'الشركة');
  String get allCompanies => p('All companies', 'كل الشركات');
  String get allGovernorates => p('All governorates', 'كل المحافظات');
  String get clearFilters => p('Clear filters', 'مسح عوامل التصفية');
  String get colOfficial => p('Official price', 'السعر الرسمي');
  String get colYour => p('Your price', 'سعرك');
  String parsed(int n) => p('$n prices parsed', 'تم قراءة ${pricesPhrase(n)}');

  /// UX-88: the spreadsheet path is the tool for "set 200 prices", and it used to
  /// confirm with "Applied to 2 account(s)" — the one number in that sentence
  /// counts the accounts, never the prices, so the operator who just uploaded a
  /// 200-row file learned nothing about the 200 rows. Name both, and name a short
  /// write as short, the way the withdraw toast does ("Withdrew 60 of 100").
  String appliedPrices(int prices, int accounts) => p(
      'Applied ${pricesPhrase(prices)} to ${accountsPhrase(accounts)}',
      'تم تطبيق ${pricesPhrase(prices)} على ${accountsPhrase(accounts)}');
  String appliedPricesPartial(int applied, int total, int accounts) => p(
      'Applied $applied of $total prices to ${accountsPhrase(accounts)}',
      'تم تطبيق $applied من $total سعر على ${accountsPhrase(accounts)}');
  String get nothingParsed => p('No prices found in the file', 'لا توجد أسعار في الملف');
  // PROD-130: what the page says while a sheet is being applied, and when the answer is late.
  String applyingPrices(int accounts) => p(
      'Applying the prices to ${accountsPhrase(accounts)}… keep this page open',
      'جارٍ تطبيق الأسعار على ${accountsPhrase(accounts)}… أبقِ الصفحة مفتوحة');
  String get stillApplying => p(
      'The prices are still being applied. Do not upload the file again — refresh this page in a minute to see them.',
      'ما زال تطبيق الأسعار جارياً. لا ترفع الملف مرة ثانية — حدّث الصفحة بعد دقيقة لترى الأسعار.');
  // PROD-038: Asiacell / Zain may not be priced below the price from above.
  String floorHint(String amount) =>
      p('Not below $amount — the price from above', 'لا يقل عن $amount — سعر الجهة الأعلى');
  String belowFloorBlocked(int n) => p(
      '$n ${n == 1 ? 'price is' : 'prices are'} below the price from above (Asiacell / Zain). Raise ${n == 1 ? 'it' : 'them'} first.',
      '$n سعر أقل من سعر الجهة الأعلى (آسيا سيل / زين). ارفعها أولًا.');
  String uploadBelowFloor(int n) => p(
      '$n ${n == 1 ? 'row is' : 'rows are'} below the price from above (Asiacell / Zain) and will not apply.',
      '$n صف أقل من سعر الجهة الأعلى (آسيا سيل / زين) ولن يُطبَّق.');
  String uploadMerged(int n) => p(
      '$n repeated ${n == 1 ? 'row' : 'rows'} for the same category merged — one price per category.',
      'دُمج $n صف مكرر لنفس الفئة — سعر واحد لكل فئة.');
  // B-117: export/upload follow the filters on screen.
  String get nothingToExport =>
      p('Nothing to export in the current filter', 'لا توجد بيانات ضمن التصفية الحالية');
  String scopedTo(String scope) =>
      p('Export & upload follow: $scope', 'التصدير والرفع يتبعان: $scope');
  // B-121/B-126: whose prices are being edited.
  String get pricingFor => p('Pricing for', 'التسعير لـ');
  String get myOwnPrices => p('My own prices', 'أسعار حسابي');
  // UX-21: name the direction. This screen sets what the caller's CHILDREN pay
  // it; the official price is what the caller itself pays.
  String get pricingForMeHint => p(
      'Your selling prices — what your agents and shops pay you.',
      'أسعار بيعك — ما يدفعه وكلاؤك ومتاجرك لك.');
  // UX-23: this is the price the target SELLS at — what its own children pay it —
  // not what it pays me. The old wording left that open, and the whole screen
  // hinges on it (`buildDebitChain` prices a shop at its parent's rate).
  //
  // UX-01: HQ prices for MAIN agents, whose customers are sub-agents, so the
  // sentence names the right buyer for the tier in hand rather than always
  // saying "its shops".
  String pricingForAgentHint(EntityType? tier) => switch (tier) {
        EntityType.AGENT1 => p(
            'This main agent’s selling price — what its sub-agents and shops pay it. Export and upload follow this choice.',
            'سعر بيع هذا الوكيل الرئيسي — ما يدفعه وكلاؤه الفرعيون ومتاجره له. التصدير والرفع يتبعان هذا الاختيار.'),
        _ => p(
            'This sub-agent’s selling price — what its shops pay it. Export and upload follow this choice.',
            'سعر بيع هذا الوكيل الفرعي — ما تدفعه متاجره له. التصدير والرفع يتبعان هذا الاختيار.'),
      };
  String get cancel => p('Cancel', 'إلغاء');
  String get apply => p('Apply', 'تطبيق');
  // UX-69: a bare number in a box labelled "بغداد" reads as a price, a stock
  // count or a value with equal plausibility. Name the currency, name the field,
  // and keep the governorate as a heading rather than as the field's own label.
  String get currency => p('IQD', 'د.ع');
  String get edited => p('Edited', 'معدّل');
  String saveN(int n) => p('Save prices ($n)', 'حفظ الأسعار ($n)');
  // UX-68: switching the pricing target reloads the catalog, which disposes every
  // controller — a screenful of typed prices used to vanish with no prompt.
  String get unsavedTitle => p('Unsaved prices', 'أسعار غير محفوظة');
  String unsavedBody(int n) => p(
      '$n price(s) you typed have not been saved. Leaving now discards them.',
      'لديك $n سعر لم يتم حفظه. المغادرة الآن ستتجاهلها.');
  String get keepEditing => p('Keep editing', 'متابعة التعديل');
  String get discard => p('Discard', 'تجاهل');
}

/// One decimal below 10%, whole numbers above — and never a trailing `.0`, so a
/// 25% margin reads "25%" rather than "25.0%" (UX-21).
String _pct(num v) {
  if (v >= 10) return v.round().toString();
  final one = v.toStringAsFixed(1);
  return one.endsWith('.0') ? one.substring(0, one.length - 2) : one;
}

/// A SKU is "regional" when its stock is broken down by governorate (a real
/// governorate bucket, or more than one bucket). Regional SKUs are priced ONLY
/// per governorate — they get no standalone global/"all regions" price (B-041).
///
/// PROD-038: no row is regional any more — one price per agent per category.
bool _regionalRow(CategoryPriceRow row) => isRegionalRow(row);

/// UX-01/UX-21: how the two figures on a price card are NAMED depends on whose
/// account is being priced.
///
///   * an agent pricing itself — the platform default is what it pays (its cost),
///     so the computed difference is its margin;
///   * **HQ** pricing itself — it *sets* that default and buys from nobody, so
///     "your cost" would name a cost that does not exist; the difference is
///     simply the gap from the official price;
///   * pricing somebody else's account — the official price is not their cost
///     (their cost is my price), so neither word applies.
///
/// One object so the field caption, the margin caption and the loss warning can
/// never end up describing three different trades.
class _PriceWording {
  /// Caption on the platform default shown at the top of the card.
  final String official;

  /// Caption over the computed difference between the typed price and [official].
  final String delta;

  /// Warning shown when that difference is negative.
  final String below;
  const _PriceWording(this.official, this.delta, this.below);

  factory _PriceWording.of(_S s, {required bool forSelf, required bool hq}) {
    if (!forSelf) return _PriceWording(s.official, s.vsOfficial, s.belowOfficial);
    if (hq) return _PriceWording(s.officialDefault, s.vsOfficial, s.belowOfficial);
    return _PriceWording(s.officialCost, s.margin, s.belowCost);
  }
}

class PricingPage extends ConsumerStatefulWidget {
  const PricingPage({super.key});

  @override
  ConsumerState<PricingPage> createState() => _PricingPageState();
}

class _PricingPageState extends ConsumerState<PricingPage> {
  PricingCatalog? _catalog;
  bool _loading = true;
  bool _saving = false;

  /// PROD-130: «جارٍ تطبيق الأسعار على N حساب…» while a sheet is being applied (null otherwise). Applying to every
  /// agent is one request that can take a while; a page that only greys its buttons looks stuck, and the operator
  /// uploads the file again.
  String? _applyingText;
  bool _unpricedOnly = false; // B-080: filter the list to categories still on defaults
  // B-114: the unpriced pill was the ONLY filter — no way to find one category in
  // a multi-company catalog, or to see just the SKUs priced for one governorate.
  String _query = '';
  // B-121: WHICH account these prices belong to. Null = my own. A Main Agent
  // picks a sub-agent and the whole screen — list, export, upload — follows it.
  //
  // UX-14: the whole ROW is kept, not an id + a name, because the picker can now
  // return any descendant seller — including one that is not among [_targets] —
  // and the tier and governorate on the row are what the wording below reads.
  EntitySummaryRow? _targetRow;

  String? get _targetId => _targetRow?.id;
  String get _targetName => _targetRow?.name ?? '';

  /// UX-01: the accounts this caller may price FOR — its direct children of any
  /// seller tier, so HQ gets its Main Agents and a Main Agent gets its Sub Agents.
  List<EntitySummaryRow> _targets = const [];
  String _company = ''; // '' = every company
  String _gov = ''; // '' = every governorate
  Object? _error;

  /// PROD-043: the search text lives here, not in a throwaway field, so folding the top away (or the layout
  /// switching between one row and stacked) never shows an empty box over a filtered list — and «مسح» empties it.
  final TextEditingController _searchCtrl = TextEditingController();

  /// PROD-043: the top of the page (worth, picker, filters, Excel) folded away; remembered on this device.
  bool _folded = false;
  static const String _kFoldedKey = 'pricing_top_folded';

  /// PROD-043: from this width the picker, search and company fit on one row.
  static const double _kOneRowWidth = 760;

  Future<void> _loadFolded() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getBool(_kFoldedKey) ?? false;
      if (mounted && saved != _folded) setState(() => _folded = saved);
    } catch (_) {
      // No device storage (a locked-down browser): the page simply opens unfolded.
    }
  }

  void _setFolded(bool folded) {
    setState(() => _folded = folded);
    unawaited(SharedPreferences.getInstance()
        .then((prefs) => prefs.setBool(_kFoldedKey, folded))
        .then((_) {}, onError: (Object _) {}));
  }

  /// The price list is on screen — the only state in which there is anything to fold.
  bool get _catalogShown =>
      _authorized && !_locked && !_loading && _error == null && (_catalog?.rows.isNotEmpty ?? false);

  /// B-117: one description of "in scope", shared by the list, the Excel export
  /// and the upload. Derived rather than stored so it cannot fall out of step
  /// with the controls that set these fields.
  PriceFilter get _filter => PriceFilter(
        query: _query,
        company: _company,
        governorate: _gov,
        unpricedOnly: _unpricedOnly,
      );
  bool _authorized = true;

  /// PROD-026: a Main Agent's prices stay closed until the authenticator code is typed — on
  /// every visit, and again if the server's unlock ran out while the page sat idle (423).
  bool _locked = false;

  /// Kept from [initState] so [dispose] can close pricing without touching `ref`.
  PricingRepository? _lockRepo;

  /// UX-68: set for the single frame in which an answered discard prompt lets the
  /// route pop; otherwise [PopScope] would veto its own retry forever.
  bool _allowPop = false;

  final Map<String, TextEditingController> _ctrls = {};

  /// UX-69: the value each field was LOADED with, so an edited row can be marked
  /// before the single bottom Save writes it. Same key space as [_ctrls].
  final Map<String, String> _original = {};

  /// How many fields currently differ from what was loaded — the Save button says
  /// it, so "which of my 60 rows will be written" is answerable without counting.
  final ValueNotifier<int> _dirtyCount = ValueNotifier<int>(0);

  bool _fieldDirty(String key) =>
      parseAmount(_ctrls[key]?.text) != parseAmount(_original[key]);

  /// The signed-in entity's own tier. UX-01: the page is mounted at `/hq/pricing`
  /// as well as `/agent1/pricing`, and HQ is the one tier that has no cost.
  EntityType? get _callerType =>
      ref.read(authStateProvider).signedIn?.entity.type;
  bool get _callerIsHq => _callerType == EntityType.INTESHAR;

  /// The signed-in entity's id — the account the prices belong to when no target
  /// is picked, and the one row the agent picker must not offer as a "target".
  String get _myId =>
      ref.read(authStateProvider).signedIn?.entity.id ??
      '';

  /// The tier of the account currently being priced for, or null when pricing my
  /// own. Drives the wording — a Main Agent's customers are sub-agents, a Sub
  /// Agent's are shops.
  EntityType? get _targetType => _targetRow?.type;

  /// The tier the picker is offering, or null when it offers more than one.
  EntityType? get _targetsTier {
    final tiers = _targets.map((t) => t.type).toSet();
    return tiers.length == 1 ? tiers.first : null;
  }

  /// UX-68: anything typed and not yet written by the bottom Save. Both exits
  /// that throw it away — switching the pricing target (which reloads and
  /// disposes every controller) and leaving the route — go through
  /// [_confirmDiscard] first.
  ///
  /// Mirrors the guard already in `voucher_templates_page.dart` (`_dirty` + a
  /// discard/keep dialog) rather than inventing a second idiom for it.
  Future<bool> _confirmDiscard(_S s) async {
    final n = _dirtyCount.value;
    if (n == 0) return true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.unsavedTitle),
        content: Text(s.unsavedBody(n)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(s.keepEditing),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(s.discard),
          ),
        ],
      ),
    );
    return discard == true;
  }

  void _recountDirty() {
    final n = _ctrls.keys.where(_fieldDirty).length;
    if (_dirtyCount.value != n) _dirtyCount.value = n;
  }

  PricingRepository get _repo => PricingRepository(ref.read(apiClientProvider));

  /// PROD-204: a user of HQ may have been given the prices to read only.
  bool get _mayEdit => ref.shows('hq.prices.edit');

  @override
  void initState() {
    super.initState();
    _loadFolded();
    // Guard: only agents with MANAGE_PRICING may load the catalog. An AGENT1
    // user that reaches this route without the capability sees an empty state
    // and the catalog fetch is skipped entirely (no needless server call).
    final auth = ref.read(authStateProvider).valueOrNull;
    _authorized =
        auth is AuthAuthenticated && auth.can({Capability.MANAGE_PRICING});
    if (_authorized) {
      if (_callerType == EntityType.AGENT1) {
        _lockRepo = _repo;
        _locked = true;
        _loading = false;
        WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
      } else {
        _load();
      }
      _loadTargets();
    } else {
      _loading = false;
    }
  }

  /// PROD-026: asks for the code and opens pricing. [reload] loads the catalog afterwards — not
  /// when a Save hit the lock, so the prices typed so far stay on screen. Backing out leaves the
  /// page; too many wrong codes (429) does too. True when pricing is open.
  Future<bool> _unlock({bool reload = true, String? problem}) async {
    if (!mounted) return false;
    final s = _S.of(context);
    final code = await showConfirmCodeDialog(
      context,
      title: s.unlockTitle,
      warning: problem ?? s.unlockBody,
      confirmLabel: s.unlockOpen,
      destructive: false,
      useRootNavigator: false, // PROD-073 (F13): leaving the page takes the code box with it
    );
    if (!mounted) return false;
    if (code == null) {
      _leave();
      return false;
    }
    try {
      await _repo.unlockPricing(code);
    } catch (e) {
      if (!mounted) return false;
      // PROD-039: the interceptor throws a DioException that WRAPS the ApiException, so a bare
      // `e is ApiException` never matched and every branch below was dead. Unwrap first.
      final status = ApiException.from(e)?.statusCode;
      // A server from before PROD-026 has no /unlock (404) and does not lock pricing: carry on. This
      // lets the app go out first in a release — an agent never meets a prompt that cannot succeed.
      if (status == 404) {
        setState(() => _locked = false);
        if (reload) await _load();
        return true;
      }
      if (status == 429) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e, context))));
        _leave();
        return false;
      }
      final wrong = status == 403;
      return _unlock(reload: reload, problem: wrong ? s.unlockWrong : friendlyError(e, context));
    }
    if (!mounted) return false;
    setState(() => _locked = false);
    if (reload) await _load();
    return true;
  }

  /// A pricing call refused because the unlock ran out (or was never made).
  ///
  /// PROD-039: unwraps the DioException the interceptor throws. The bare `e is ApiException` this
  /// used to be never matched, so a lock that ran out mid-upload fell through to a snackbar showing
  /// the server's raw `PRICING_LOCKED: …` text and the file was not applied (client, 28 Nov).
  static bool _isLocked(Object e) => ApiException.from(e)?.statusCode == 423;

  void _leave() {
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/agent1/home');
    }
  }

  @override
  void dispose() {
    // PROD-026: leaving closes pricing on the server too, so the next visit asks again.
    _lockRepo?.lockPricing().catchError((_) {});
    for (final c in _ctrls.values) {
      c.dispose();
    }
    _dirtyCount.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  /// B-121: the accounts this one may price for. Best-effort — the picker simply
  /// does not appear when there are none (a sub-agent pricing itself, or an agent
  /// with no children), which is the correct behaviour rather than an empty
  /// dropdown.
  ///
  /// UX-30 asked for STORE children to be added here so a Main Agent could price
  /// for a directly-attached shop. Deliberately NOT done — a price row written
  /// against a STORE is never read by anything:
  ///
  ///   * `InventoryController.buildDebitChain` (BE:1117) starts the price cascade
  ///     at the CALLER'S PARENT — "a store sells at the sub-agent's price".
  ///   * `/product/sellable` (BE:570) uses `priceTier = target.getParent()` for
  ///     every wallet-backed target (AGENT2/STORE).
  ///   * `TransactionProcessor.computeOrderCost` prices at `sourceId`, the seller.
  ///
  /// The pricing axis is the SELLER, so `AgentPrice(entityId = someStore)` would
  /// only ever govern that store's own children — and a STORE is a leaf. Widening
  /// the picker would hand the operator a field that saves successfully, reloads
  /// with their number in it, and changes nothing anyone is ever charged.
  ///
  /// UX-01: the filter used to be `type == AGENT2`, which is only correct for the
  /// one tier this page was mounted for. HQ's direct children are AGENT1s, so at
  /// `/hq/pricing` that filter produced an EMPTY picker — the platform admin could
  /// set `ProductDefinition.defaultPrice` and nothing else, while the landing page
  /// went on reporting main agents still on defaults. The rule is the seller axis,
  /// not a hardcoded tier: any direct child that can itself sell (AGENT1 or
  /// AGENT2) is a valid target; a STORE still is not, for the reason above.
  ///
  /// UX-14: these are the caller's DIRECT children, and since the agent picker
  /// became a server search they are no longer the set you can price for — they
  /// are the set "All my agents (N)" writes to in one go, and the test for
  /// whether this account has anyone below it at all.
  Future<void> _loadTargets() async {
    try {
      final rows = await EntityRepository(ref.read(apiClientProvider))
          .children(_myId, page: 0, size: 200);
      if (!mounted) return;
      setState(() => _targets = rows.items
          .where((e) =>
              e.type == EntityType.AGENT1 || e.type == EntityType.AGENT2)
          .toList());
    } catch (_) {
      // No picker; the screen still prices the caller's own account.
    }
  }

  /// UX-23: what the editable column actually is. Pricing my own account it is
  /// "my price"; with a target selected it names that account, so the field, the
  /// margin caption and the exported sheet's header all agree on whose price
  /// this is.
  /// [maxChars] is deliberately tight: this lands in a 152px field's floating
  /// label, which clips rather than wrapping. The exported sheet's header takes
  /// the full name — it has the room.
  String _priceLabel(_S s, {int maxChars = 12}) {
    if (_targetId == null || _targetName.trim().isEmpty) return s.yourPrice;
    final n = _targetName.trim();
    return s.priceOf(
        n.length > maxChars ? '${n.substring(0, maxChars - 1)}…' : n);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final catalog = await _repo.catalog(entityId: _targetId);
      if (!mounted) return;
      for (final c in _ctrls.values) {
        c.dispose();
      }
      _ctrls.clear();
      _original.clear();
      for (final row in catalog.rows) {
        // Base (SKU-wide) field keyed "sku::"; one field per governorate keyed "sku::gov".
        _bind('${row.sku}::', row.effectivePrice);
        for (final g in row.governorates) {
          _bind('${row.sku}::${g.governorate}', g.effectivePrice);
        }
      }
      _recountDirty();
      setState(() {
        _catalog = catalog;
        _loading = false;
      });
    } catch (e) {
      if (mounted && _isLocked(e)) {
        setState(() {
          _locked = true;
          _loading = false;
        });
        _unlock();
        return;
      }
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  /// Creates the field for [key], remembers what it was loaded with, and keeps
  /// the dirty count live as the operator types (UX-69).
  void _bind(String key, num value) {
    final text = _fmt(value);
    _original[key] = text;
    _ctrls[key] = TextEditingController(text: text)..addListener(_recountDirty);
  }

  // PROD-147: a price is whole dinars; a stored 7700.000000000001 shows as 7700.
  String _fmt(num v) => v.isFinite ? v.round().toString() : v.toString();

  /// UX-09: the rows the bottom Save is about to write, in exactly the shape
  /// `/api/pricing/set-bulk` takes.
  ///
  /// The selection rules are the ones the old per-row loop used — a non-regional
  /// SKU contributes ONE base row keyed `''`, a regional SKU contributes a row
  /// per governorate (including the untagged `""` bucket) — so *what* gets
  /// written is unchanged. Only the number of round trips is.
  List<Map<String, dynamic>> _pendingPrices(PricingCatalog catalog) {
    final out = <Map<String, dynamic>>[];
    for (final row in catalog.rows) {
      if (!_regionalRow(row)) {
        final baseVal = parseAmount(_ctrls['${row.sku}::']?.text);
        if (baseVal != null &&
            (row.agentPrice == null || row.agentPrice != baseVal)) {
          out.add({'sku': row.sku, 'governorate': '', 'price': baseVal});
        }
        continue;
      }
      for (final g in row.governorates) {
        final value = parseAmount(_ctrls['${row.sku}::${g.governorate}']?.text);
        if (value == null) continue;
        if (g.agentPrice == null || g.agentPrice != value) {
          out.add({
            'sku': row.sku,
            'governorate': g.governorate,
            'price': value,
          });
        }
      }
    }
    return out;
  }

  /// UX-09: ONE request for the whole grid.
  ///
  /// This used to be a `setPrice` per changed field, awaited in sequence — 60
  /// SKUs across 3 governorates is up to 180 serial round trips behind a single
  /// spinner, and a failure at number 90 left 89 prices written, showed one
  /// snackbar naming neither, and left no record of what had applied. The Excel
  /// path already posted the same payload in a single `set-bulk`; the DEFAULT
  /// path was the slow non-atomic one.
  ///
  /// `set-bulk` answers with a per-account applied count, so a short write is
  /// reported as a short write instead of as "saved".
  Future<void> _save() async {
    final s = _S.of(context);
    final catalog = _catalog;
    if (catalog == null) return;
    final pending = _pendingPrices(catalog);
    if (pending.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.nothingToSave)));
      return;
    }
    // PROD-038: the server would refuse an Asiacell / Zain price under the floor; say so here,
    // with the count, rather than saving the rest and leaving those quietly unchanged.
    if (!_callerIsHq) {
      final below = belowFloorCount(catalog.rows, pending);
      if (below > 0) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.belowFloorBlocked(below))));
        return;
      }
    }
    setState(() => _saving = true);
    try {
      // Empty target list = the caller's own account (the server's default),
      // which is what an empty `entityId` meant on the old per-row call.
      final result = await _repo.setBulk(
        prices: pending,
        entityIds: [
          if (_targetId != null && _targetId!.isNotEmpty) _targetId!,
        ],
        source: 'PAGE', // PROD-040: the price-change log says "price page"
      );
      // One target, so one count — but take the smallest either way rather than
      // reporting the most flattering number.
      final applied = result.values.isEmpty
          ? pending.length
          : result.values.reduce((a, b) => a < b ? a : b);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(applied >= pending.length
              ? s.savedN(pending.length)
              : s.savedPartial(applied, pending.length)),
        ));
      }
      // Reload either way: the catalog IS the record of what applied, so the
      // grid re-reads it rather than trusting the numbers still on screen.
      await _load();
    } catch (e) {
      if (mounted && _isLocked(e)) {
        // Idle past the unlock: ask again and save the same typed prices — nothing is reloaded.
        setState(() => _locked = true);
        if (await _unlock(reload: false)) return _save();
        return;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('${friendlyError(e, context)} · ${s.saveFailedNone}'),
        ));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// B-059: download the catalog to XLSX — official prices as the baseline, plus
  /// a "your price" column (current price if set, else the official default).
  /// Filename-safe agent name. Arabic is kept — the OS handles it and a
  /// transliteration would make the file harder for the operator to recognise.
  String _slugName(String name) {
    final cleaned = name
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return cleaned.isEmpty ? 'agent' : cleaned;
  }

  Future<void> _exportXlsx(_S s) async {
    final catalog = _catalog;
    if (catalog == null) return;
    // B-114: the governorate column read as "missing" because it held a raw code
    // for regional SKUs and was EMPTY for the rest — and most SKUs are untagged.
    // Write a readable name, and say "all governorates" explicitly rather than
    // leaving a blank the customer has to interpret. The upload path resolves
    // both back (governorateFromAnything), so an exported sheet still re-imports.
    //
    // B-117: the sheet is the FILTERED view. Exporting everything while the
    // screen showed one governorate is what made the export unusable — you had
    // to re-filter in Excel to find the rows you were already looking at.
    final loc = Localizations.localeOf(context).languageCode;
    final filter = _filter;
    //
    // UX-42: the two price columns go out as real numbers, so the sheet can be
    // summed and sorted in Excel instead of being 60 rows of left-aligned text.
    // The upload reads a numeric cell back as its digits, so the round trip is
    // unchanged.
    final rows = buildPriceSheetCells(
      rows: catalog.rows,
      filter: filter,
      locale: loc,
      allGovernoratesLabel: loc == 'ar' ? 'كل المحافظات' : 'All governorates',
    );
    if (rows.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.nothingToExport)));
      }
      return;
    }
    // B-123: the file is named for the agent it belongs to. Two sheets for two
    // sub-agents landing in Downloads as `inteshar-prices.xlsx` and
    // `inteshar-prices (1).xlsx` is how the wrong prices get uploaded back.
    final stem = _targetId == null
        ? priceSheetFileName(filter)
        : '${priceSheetFileName(filter)}-${_slugName(_targetName)}';
    // UX-23: the price column is named for the account it belongs to. The file
    // name already carried the agent (B-123) but the column inside still said
    // "سعرك", so two sheets open side by side in Excel were indistinguishable —
    // the last step before the wrong prices are uploaded to the wrong agent.
    // The upload parses by column INDEX (cells 0/2/4), so renaming the header is
    // safe for the round trip.
    await exportRowsToXlsx(
      fileName: stem,
      sheetName: 'Prices',
      headers: [
        s.colSku,
        s.colName,
        s.colGov,
        s.colOfficial,
        _targetId == null ? s.colYour : s.priceOf(_targetName.trim()),
      ],
      rows: rows,
    );
  }

  // ── PROD-041: one sheet for every agent ────────────────────────────────────

  /// Every agent this account prices ([_targets]) with its current prices. PROD-039's rule for a lock that ran
  /// out: ask for the code once and read again. Null when the code prompt was backed out of.
  Future<List<MatrixAgent>?> _matrixAgents() async {
    final targets = List.of(_targets);
    for (var attempt = 0;; attempt++) {
      try {
        final catalogs = await Future.wait([for (final t in targets) _repo.catalog(entityId: t.id)]);
        return [
          for (var i = 0; i < targets.length; i++)
            MatrixAgent(id: targets[i].id, name: targets[i].name, catalog: catalogs[i]),
        ];
      } catch (e) {
        if (!mounted || attempt > 0 || !_isLocked(e)) rethrow;
        setState(() => _locked = true);
        if (!await _unlock(reload: false)) return null;
      }
    }
  }

  /// «تصدير الكل»: a row per category (the filters on screen apply), the official price, a column per agent.
  Future<void> _exportAll(_S s) async {
    if (_targets.isEmpty) return;
    setState(() => _saving = true);
    try {
      final agents = await _matrixAgents();
      if (agents == null || !mounted) return;
      final filter = _filter;
      final rows = matrixRows(filter.apply(_catalog?.rows ?? const []), agents, keep: filter.matches);
      // PROD-058 (client, 2 Dec): a Main / Sub Agent's sheet showed HQ's official price where the client expects
      // the agent's own current price (what HQ priced it at, and what its agents inherit). HQ's sheet keeps official.
      Map<String, num>? basePrices;
      var baseLabel = s.colOfficial;
      if (!_callerIsHq) {
        final own = _targetId == null ? _catalog : await _repo.catalog();
        if (!mounted) return;
        basePrices = {for (final r in own?.rows ?? const <CategoryPriceRow>[]) r.sku: r.effectivePrice};
        final me = ref.read(authStateProvider).signedIn?.entity.meta.name.trim() ?? '';
        baseLabel = me.isEmpty ? s.colYour : s.priceOf(me);
      }
      final bytes = buildAgentPriceMatrixXlsx(
        rows: rows,
        agents: agents,
        basePrices: basePrices,
        labels: MatrixLabels(
          sku: s.colSku,
          name: s.colName,
          official: baseLabel,
          idRow: s.matrixIdRow,
          sheet: s.matrixSheet,
          notesSheet: s.matrixNotesSheet,
          notes: s.matrixNotes,
        ),
      );
      if (bytes == null) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.nothingToExport)));
        return;
      }
      await saveXlsxBytes('${priceSheetFileName(filter)}-all-agents', bytes);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e, context))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// The all-agents sheet coming back: compared with each agent's prices now, previewed per agent, then saved
  /// one agent at a time. Prices under the Asiacell / Zain floor are never sent; they are listed in the preview
  /// and, after saving, in an error alert — each one (agent · category · price · floor), not just counted.
  Future<void> _uploadMatrix(_S s, ParsedMatrix sheet) async {
    if (sheet.prices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.nothingParsed)));
      return;
    }
    setState(() => _saving = true);
    List<MatrixAgent>? agents;
    try {
      agents = await _matrixAgents();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e, context))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (agents == null || !mounted) return;
    final plan = planAgentPriceMatrix(
      sheet: sheet,
      agents: {for (final a in agents) a.id: a},
      // PROD-038: HQ is not held to the floor; a Main Agent pricing its sub-agents is.
      enforceFloor: !_callerIsHq,
    );
    final go = await _confirmMatrix(s, plan, agents, sheet.unreadable);
    if (go != true || !mounted) return;

    final applyingTo = agents.where((a) => plan.pricesByAgent[a.id]?.isNotEmpty ?? false).length;
    setState(() {
      _saving = true;
      _applyingText = s.applyingPrices(applyingTo);
    });
    var applied = 0;
    var sent = 0;
    var accounts = 0;
    try {
      for (final a in agents) {
        final prices = plan.pricesByAgent[a.id];
        if (prices == null || prices.isEmpty) continue;
        final result = await _setBulkWithUnlock(prices, [a.id]);
        if (result == null) return; // backed out of the code: what was sent so far stays
        applied += result[a.id] ?? prices.length;
        sent += prices.length;
        accounts++;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(applied >= sent
              ? s.appliedPrices(sent, accounts)
              : s.appliedPricesPartial(applied, sent, accounts)),
        ));
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(sheetAnswerIsLate(e) ? s.stillApplying : friendlyError(e, context))));
      }
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _applyingText = null;
        });
      }
    }
    if (plan.belowFloor.isNotEmpty && mounted) await _showFloorErrors(s, plan.belowFloor);
  }

  /// PROD-039: a lock that ran out asks for the code and sends the same prices again. Null = backed out.
  Future<Map<String, int>?> _setBulkWithUnlock(List<Map<String, dynamic>> prices, List<String> entityIds) async {
    for (var attempt = 0;; attempt++) {
      try {
        return await _repo.setBulk(prices: prices, entityIds: entityIds, source: 'SHEET');
      } catch (e) {
        if (!mounted || attempt > 0 || !_isLocked(e)) rethrow;
        setState(() => _locked = true);
        if (!await _unlock(reload: false)) return null;
      }
    }
  }

  /// The preview: how many prices change per agent, what is left alone, and every price under its floor.
  Future<bool?> _confirmMatrix(_S s, MatrixPlan plan, List<MatrixAgent> agents, int unreadable) {
    final withChanges = [for (final a in agents) if (plan.changesFor(a.id) > 0) a];
    return showDialog<bool>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        final muted = IntesharType.sans(12, color: cs.onSurfaceVariant);
        return AlertDialog(
          key: const ValueKey('matrix-preview'),
          title: Text(s.matrixTitle),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  plan.changes.isEmpty ? s.matrixNothing : s.matrixSummary(plan.changes.length, withChanges.length),
                  style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700),
                ),
                const SizedBox(height: IntesharSpacing.sm),
                for (final a in withChanges)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(children: [
                      Expanded(child: Text(a.name, overflow: TextOverflow.ellipsis)),
                      Text('${plan.changesFor(a.id)}', style: IntesharType.mono(13, color: cs.onSurface)),
                    ]),
                  ),
                if (plan.unchanged > 0) Text(s.matrixUnchanged(plan.unchanged), style: muted),
                if (plan.skipped > 0) Text(s.matrixSkipped(plan.skipped), style: muted),
                if (unreadable > 0) Text(s.matrixUnreadable(unreadable), style: muted),
                if (plan.foreignAgents.isNotEmpty)
                  Text(s.matrixForeign(plan.foreignAgents.join('، ')),
                      style: IntesharType.sans(12, color: ctx.status.danger, w: FontWeight.w700)),
                if (plan.belowFloor.isNotEmpty) ...[
                  const SizedBox(height: IntesharSpacing.sm),
                  _floorList(ctx, s, plan.belowFloor),
                ],
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
            FilledButton(
              onPressed: plan.changes.isEmpty ? null : () => Navigator.pop(ctx, true),
              child: Text(s.apply),
            ),
          ],
        );
      },
    );
  }

  /// Every price under its floor, one line each, in the danger tone.
  Widget _floorList(BuildContext ctx, _S s, List<MatrixFloorError> errors) {
    final danger = ctx.status.danger;
    return Container(
      key: const ValueKey('matrix-below-floor'),
      width: double.infinity,
      padding: const EdgeInsets.all(IntesharSpacing.sm2),
      decoration: BoxDecoration(
        color: danger.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(IntesharRadii.sm),
        border: Border.all(color: danger.withValues(alpha: 0.5)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(s.matrixBelowFloorTitle(errors.length), style: IntesharType.sans(13, color: danger, w: FontWeight.w800)),
        const SizedBox(height: 4),
        for (final e in errors)
          Text(
            s.matrixBelowFloorLine(
                e.agentName, e.name.isEmpty ? e.sku : e.name, Formatters.iqd(e.price.round()), Formatters.iqd(e.floor.round())),
            style: IntesharType.sans(12, color: Theme.of(ctx).colorScheme.onSurface),
          ),
      ]),
    );
  }

  /// After saving: the error alert the owner asked for (30 Nov) — what was NOT saved, and why.
  Future<void> _showFloorErrors(_S s, List<MatrixFloorError> errors) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const ValueKey('matrix-floor-alert'),
          icon: Icon(Icons.error_outline, color: ctx.status.danger),
          content: SizedBox(width: 440, child: SingleChildScrollView(child: _floorList(ctx, s, errors))),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(s.ok))],
        ),
      );

  /// B-059: parse an edited price sheet and apply it — to me by default, with an
  /// optional multi-agent target. Columns: sku, name, governorate, official, your.
  Future<void> _uploadXlsx(_S s) async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
      withData: true,
    );
    final bytes = res?.files.firstOrNull?.bytes;
    if (bytes == null || !mounted) return;

    // PROD-041: the all-agents sheet (recognised by its agent-id row) goes its own way.
    final matrix = parseAgentPriceMatrix(bytes);
    if (matrix != null) return _uploadMatrix(s, matrix);

    final parsed = <Map<String, dynamic>>[];
    var sheetDataRows = 0; // rows below the header we attempted to read
    try {
      final book = Excel.decodeBytes(bytes);
      for (final table in book.tables.values) {
        sheetDataRows = (table.rows.length - 1).clamp(0, 1 << 30);
        for (var i = 1; i < table.rows.length; i++) {
          final r = table.rows[i];
          String cell(int idx) =>
              (idx < r.length ? r[idx]?.value?.toString().trim() : '') ?? '';
          final sku = cell(0);
          // B-114: the sheet now carries a readable governorate, so map it back.
          // Anything unrecognised (incl. the "all governorates" marker and older
          // sheets' blanks) means SKU-wide, which is what '' encodes.
          final gov = governorateFromAnything(cell(2)) ?? '';
          final price = sheetPrice(cell(4)); // PROD-147: whole dinars
          if (sku.isEmpty || price == null) continue;
          parsed.add({'sku': sku, 'governorate': gov, 'price': price});
        }
        break; // first sheet only
      }
    } catch (_) {
      // Fall through to the "nothing parsed" message.
    }
    if (!mounted) return;

    // B-117: the upload obeys the same scope as the view and the export. A
    // filtered screen is a working scope, so a sheet carrying other companies or
    // regions must not quietly rewrite prices the operator cannot even see.
    // Skipped rows are COUNTED and shown — silently dropping them would be the
    // same failure as silently applying them.
    // B-124: the upload is NO LONGER narrowed by the on-screen filter. B-117 tied
    // them together; the customer asked for the opposite ("الغاء رفع ملف الأسعار
    // حسب التصفية"), and with the agent picker doing the scoping (B-121) the
    // filter is a view convenience again, not a write scope. A sheet applies in
    // full to the chosen account(s), so nothing is silently held back.

    if (parsed.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.nothingParsed)));
      return;
    }
    // PROD-038: one price per category — an older sheet listing a category per governorate folds
    // into one row (the row without a governorate wins). Counted, so nothing vanishes silently.
    final one = onePricePerCategory(parsed);
    final merged = one.merged;
    parsed
      ..clear()
      ..addAll(one.rows);
    // PROD-038: Asiacell / Zain rows under the floor of the account on screen — the server skips them.
    final belowFloor = _callerIsHq ? 0 : belowFloorCount(_catalog?.rows ?? const [], parsed);

    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final myId = _myId;

    // Confirm with a PREVIEW of exactly what will change + an explicit target.
    final extraAgents = <String, String>{}; // id -> name
    // Default target follows the picker: editing a sub-agent uploads to THAT
    // agent, not silently to my own account (B-121).
    var applyToSelf = _targetId == null;
    if (_targetId != null) extraAgents[_targetId!] = _targetName;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final cs = Theme.of(ctx).colorScheme;
          final canApply = applyToSelf || extraAgents.isNotEmpty;
          return AlertDialog(
            title: Text(s.uploadXlsx),
            content: SizedBox(
              width: 420,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                // Recognized N of M — warn (error tint) when the sheet had rows we couldn't read.
                // PROD-038: "recognized" counts the sheet's readable rows, before the per-category
                // merge — merged rows were read fine and are reported on their own line below.
                Text(
                  sheetDataRows > parsed.length + merged
                      ? (ar ? 'تم التعرف على ${parsed.length + merged} من $sheetDataRows صفًا' : 'Recognized ${parsed.length + merged} of $sheetDataRows rows')
                      : (ar ? 'تم التعرف على ${parsed.length + merged} صفًا' : 'Recognized ${parsed.length + merged} rows'),
                  style: IntesharType.sans(12,
                      color: sheetDataRows > parsed.length + merged
                          ? ctx.status.danger
                          : cs.onSurfaceVariant,
                      w: FontWeight.w700),
                ),
                const SizedBox(height: IntesharSpacing.sm),
                // Preview table: SKU · governorate · new price.
                Container(
                  constraints: const BoxConstraints(maxHeight: 220),
                  decoration: BoxDecoration(
                    border: Border.all(color: cs.outlineVariant),
                    borderRadius: BorderRadius.circular(IntesharRadii.sm),
                  ),
                  child: Scrollbar(
                    child: SingleChildScrollView(
                      child: Column(children: [
                        for (final p in parsed)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: IntesharSpacing.sm2, vertical: IntesharSpacing.xs),
                            child: Row(children: [
                              Expanded(flex: 3, child: Text('${p['sku']}',
                                  style: IntesharType.mono(12, color: cs.onSurface), overflow: TextOverflow.ellipsis)),
                              Text(Formatters.iqd((p['price'] as num).round()),
                                  style: IntesharType.mono(12, color: cs.onSurface)),
                            ]),
                          ),
                      ]),
                    ),
                  ),
                ),
                if (merged > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: IntesharSpacing.xs),
                    child: Text(s.uploadMerged(merged), style: IntesharType.sans(12, color: cs.onSurfaceVariant)),
                  ),
                if (belowFloor > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: IntesharSpacing.xs),
                    child: Text(s.uploadBelowFloor(belowFloor),
                        style: IntesharType.sans(12, color: ctx.status.danger, w: FontWeight.w700)),
                  ),
                const SizedBox(height: 6),
                // Explicit target — checked by default writes MY prices. When agents
                // are added the id list becomes non-empty, so self is only included
                // if this stays checked (the API treats a non-empty list as exact).
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: applyToSelf,
                  onChanged: (v) => setD(() => applyToSelf = v ?? false),
                  title: Text(ar ? 'تطبيق على حسابي' : 'Apply to my account',
                      style: IntesharType.sans(14, color: cs.onSurface, w: IntesharWeight.semibold)),
                ),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final e in extraAgents.entries)
                    InputChip(
                      label: Text(e.value, overflow: TextOverflow.ellipsis),
                      onDeleted: () => setD(() => extraAgents.remove(e.key)),
                    ),
                ]),
                Wrap(spacing: IntesharSpacing.sm, children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showEntitySearchPicker(
                        ctx,
                        repository: EntityRepository(ref.read(apiClientProvider)),
                        title: s.alsoAgents,
                        // Sellers only — see [_loadTargets] for why a STORE is
                        // not a meaningful pricing target (UX-30).
                        types: const [EntityType.AGENT1, EntityType.AGENT2],
                      );
                      if (picked != null) setD(() => extraAgents[picked.id] = picked.label);
                    },
                    icon: const Icon(Icons.group_add, size: 16),
                    label: Text(s.alsoAgents),
                  ),
                  // B-125: 'اريد تحديد كل الوكلاء دفعة واحدة'. Picking sub-agents
                  // one at a time was the whole complaint. The count is on the
                  // button because this writes prices to every one of them.
                  if (_targets.isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: () => setD(() {
                        for (final a in _targets) {
                          extraAgents[a.id] = a.name;
                        }
                      }),
                      icon: const Icon(Icons.select_all, size: 16),
                      label: Text(s.allTargets(_targets.length, _targetsTier)),
                    ),
                  if (extraAgents.isNotEmpty)
                    TextButton(
                      onPressed: () => setD(extraAgents.clear),
                      child: Text(s.clearTargets),
                    ),
                ]),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
              FilledButton(onPressed: canApply ? () => Navigator.pop(ctx, true) : null, child: Text(s.apply)),
            ],
          );
        },
      ),
    );
    if (confirmed != true || !mounted) return;

    // Build the target list. Empty ⇒ caller only (server default). A NON-empty
    // list is treated as EXACTLY those entities, so self must be added explicitly
    // whenever we also target other agents.
    final targetIds = <String>[];
    if (extraAgents.isNotEmpty) {
      if (applyToSelf && myId.isNotEmpty) targetIds.add(myId);
      targetIds.addAll(extraAgents.keys);
    }

    setState(() {
      _saving = true;
      _applyingText = s.applyingPrices(targetIds.isEmpty ? 1 : targetIds.length);
    });
    try {
      // PROD-039: the unlock lasts 15 minutes from the last pricing call, and preparing a sheet can
      // take longer. When the server refuses (423), ask for the code and apply the SAME file — the
      // agent never has to pick it again. Bounded: a second refusal right after a fresh unlock is
      // a real failure, not a timeout, and goes to the error below.
      late Map<String, int> result;
      for (var attempt = 0;; attempt++) {
        try {
          result = await _repo.setBulk(
            prices: parsed,
            entityIds: targetIds, // empty = self only; non-empty = exactly these
            source: 'SHEET', // PROD-040: the price-change log says "Excel sheet"
          );
          break;
        } catch (e) {
          if (!mounted || attempt > 0 || !_isLocked(e)) rethrow;
          setState(() => _locked = true);
          // Backing out of the code leaves the page (as on every lock); nothing was applied.
          if (!await _unlock(reload: false)) return;
        }
      }
      if (mounted) {
        // Same convention as the grid Save: the server answers with a per-account
        // applied count, and the smallest of them is the honest headline rather
        // than the most flattering one. An empty map (self-only, older servers)
        // means "no per-account detail", so fall back to the parsed row count.
        final applied = result.values.isEmpty
            ? parsed.length
            : result.values.reduce((a, b) => a < b ? a : b);
        final accounts = result.isEmpty ? 1 : result.length;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(applied >= parsed.length
              ? s.appliedPrices(parsed.length, accounts)
              : s.appliedPricesPartial(applied, parsed.length, accounts)),
        ));
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(sheetAnswerIsLate(e) ? s.stillApplying : friendlyError(e, context))));
      }
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _applyingText = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _S.of(context);
    // UX-68: leaving the route throws away every typed price exactly like
    // switching the target did. Same prompt on both exits.
    return ValueListenableBuilder<int>(
      valueListenable: _dirtyCount,
      builder: (context, dirty, child) => PopScope<Object?>(
        canPop: _allowPop || dirty == 0,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          // Resolved before the await so the prompt's async gap can't leave us
          // reaching into a defunct element for it.
          final nav = Navigator.of(context);
          if (!await _confirmDiscard(s) || !mounted) return;
          // The guard has been answered — let this one pop through rather than
          // zeroing the dirty count, which the Save button also reads.
          setState(() => _allowPop = true);
          await nav.maybePop();
          if (mounted) setState(() => _allowPop = false);
        },
        child: child!,
      ),
      child: _scaffold(s),
    );
  }

  Widget _scaffold(_S s) {
    return MaxWidthBox(
      child: Column(
        children: [
          // UX-10: Export/Upload used to live here, above the balance card, the
          // agent picker and the filter bar — page chrome, three controls away
          // from the grid they replace. They now sit in a labelled strip
          // directly above the rows (see [_bulkStrip]).
          // PROD-043: folded, the title goes too — the slim bar above the list names the page and the account.
          if (!(_folded && _catalogShown))
            PageHeader(
              eyebrow: s.eyebrow,
              title: s.title,
              subtitle: s.subtitle,
              trailing: _catalogShown ? _foldButton(s) : null,
            ),
          Expanded(child: _body(s)),
        ],
      ),
    );
  }

  /// PROD-043: folds the top of the page away, or brings it back.
  Widget _foldButton(_S s) => Tooltip(
        message: _folded ? s.unfoldTopTip : s.foldTopTip,
        child: TextButton.icon(
          key: ValueKey(_folded ? 'pricing-unfold' : 'pricing-fold'),
          onPressed: () => _setFolded(!_folded),
          icon: Icon(_folded ? Icons.unfold_more : Icons.unfold_less, size: 18),
          label: Text(_folded ? s.unfoldTop : s.foldTop),
        ),
      );

  /// PROD-043: all that is left of the top when it is folded — whose prices these are, the filter still at
  /// work, and the way back.
  Widget _foldedBar(_S s, String loc) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Container(
        key: const ValueKey('pricing-folded-bar'),
        padding: const EdgeInsetsDirectional.fromSTEB(12, 2, 4, 2),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(IntesharRadii.md),
          border: Border.all(color: cs.outlineVariant),
        ),
        child: Row(children: [
          Icon(Icons.sell_outlined, size: 18, color: context.tones.brandInk),
          const SizedBox(width: IntesharSpacing.sm),
          Expanded(
            child: Text(
              '${s.title} — ${_targetLabel(s, loc)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700),
            ),
          ),
          if (_filter.isActive)
            Flexible(
              child: Text(
                s.scopedTo(_scopeLabel(s, loc)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: IntesharType.sans(12, color: cs.onSurfaceVariant, w: IntesharWeight.semibold),
              ),
            ),
          _foldButton(s),
        ]),
      ),
    );
  }

  /// UX-10: the spreadsheet round trip, named and placed where the work is.
  ///
  /// For "set 200 prices" this IS the fast route and the manual grid is the
  /// escape hatch, but the layout said the opposite — so admins hand-typed
  /// hundreds of fields. The strip sits immediately above the grid, says what
  /// the two buttons are FOR, and stays scoped by the filter bar just above it.
  ///
  /// PROD-043: one slim row now — the title, its two buttons, and the "what is this for" sentence as the
  /// title's tooltip — so the price list keeps the height.
  Widget _bulkStrip(_S s) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
      child: Container(
        key: const ValueKey('pricing-bulk-row'),
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(IntesharRadii.md),
          border: Border.all(color: cs.outlineVariant),
        ),
        // One line wherever it fits; on a phone the two buttons drop under the title instead of overflowing.
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: IntesharSpacing.sm,
          runSpacing: 4,
          children: [
            if (_mayEdit)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.table_chart_outlined, size: 16, color: context.tones.brandInk),
                const SizedBox(width: 6),
                Flexible(
                  child: Tooltip(
                    message: s.bulkHint,
                    child: Text(
                      s.bulkTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IntesharType.sans(13, color: cs.onSurface, w: FontWeight.w800),
                    ),
                  ),
                ),
              ]),
            Wrap(spacing: IntesharSpacing.sm, runSpacing: 4, children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 12)),
                onPressed: _saving ? null : () => _exportXlsx(s),
                icon: const Icon(Icons.download_outlined, size: 16),
                label: Text(s.exportXlsx),
              ),
              // PROD-041: every agent's prices in one sheet (the Upload button reads it back).
              if (_targets.isNotEmpty)
                Tooltip(
                  message: s.exportAllTip(_targetsTier),
                  child: OutlinedButton.icon(
                    key: const ValueKey('pricing-export-all'),
                    style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 12)),
                    onPressed: _saving ? null : () => _exportAll(s),
                    icon: const Icon(Icons.grid_on_outlined, size: 16),
                    label: Text(s.exportAll),
                  ),
                ),
              if (_mayEdit)
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 12)),
                  onPressed: _saving ? null : () => _uploadXlsx(s),
                  icon: const Icon(Icons.upload_file, size: 16),
                  label: Text(s.uploadXlsx),
                ),
              // PROD-130: what the page is doing while a sheet is applied.
              if (_applyingText != null)
                Row(key: const Key('prices-applying'), mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.hourglass_top, size: 16, color: cs.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(_applyingText!,
                        style: IntesharType.sans(12, color: cs.onSurfaceVariant, w: IntesharWeight.semibold)),
                  ),
                ]),
            ]),
          ],
        ),
      ),
    );
  }


  /// B-121: whose prices am I editing? B-126 puts each agent's governorate on the
  /// row, so the one-governorate rule is legible instead of assumed.
  ///
  /// UX-14: this was the last ad-hoc "pick an agent" control in the app — a flat
  /// `DropdownButtonFormField` over a `children(size: 200)` snapshot. It could
  /// not be typed into, it silently truncated at 200, and it only ever offered
  /// DIRECT children even though `/api/pricing/{catalog,set,set-bulk}` all accept
  /// **self or any descendant** (`PricingController.isSelfOrDescendant`). It is
  /// the shared server-searched picker now — the same one the "Also apply to
  /// agents…" button in the upload dialog on this very screen already used, so
  /// the two controls that resolve an agent here finally resolve it the same way.
  /// The account being priced, as the picker and the folded bar name it.
  String _targetLabel(_S s, String loc) {
    final r = _targetRow;
    if (r == null) return s.myOwnPrices;
    final gs = r.governorates.where((g) => g.isNotEmpty).toList();
    if (gs.isEmpty) return r.name;
    // UX-01: a SUB-agent covers exactly one governorate (B-127), but a MAIN
    // agent may span several — and HQ's picker is all main agents. Naming only
    // the first would file a multi-governorate agent under one region.
    final first = governorateLabel(gs.first, loc);
    return gs.length == 1
        ? '${r.name} — $first'
        : '${r.name} — $first +${gs.length - 1}';
  }

  Widget _agentPicker(_S s, String loc) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: _agentPickerField(s, loc, withHelper: true),
      );

  /// The picker itself. [withHelper] off where it shares one row with the search (PROD-043): the price
  /// column's own label already says whose price it is (UX-23).
  Widget _agentPickerField(_S s, String loc, {required bool withHelper}) {
    final cs = Theme.of(context).colorScheme;
    final row = _targetRow;

    // UX-68: _load() disposes and clears every controller, so an unguarded
    // switch silently threw away a screenful of typed prices. Both ways of
    // changing the target go through the same prompt; refusing it simply leaves
    // the field on the account still being edited, so nothing has to be undone.
    Future<void> retarget(EntitySummaryRow? picked) async {
      if (picked?.id == _targetId) return;
      if (!await _confirmDiscard(s) || !mounted) return;
      setState(() => _targetRow = picked);
      // Reload: the catalog IS the target's prices, so a stale list would show
      // one agent's numbers under another agent's name.
      _load();
    }

    return InkWell(
        borderRadius: BorderRadius.circular(IntesharRadii.sm),
        onTap: () async {
          final picked = await showEntitySearchPicker(
            context,
            repository: EntityRepository(ref.read(apiClientProvider)),
            title: s.pricingFor,
            // Sellers only — see [_loadTargets] for why a STORE is not a
            // meaningful pricing target (UX-30).
            types: const [EntityType.AGENT1, EntityType.AGENT2],
            // My own account is the "Clear" below, not a row in the list.
            where: (r) => r.id != _myId,
          );
          if (picked != null) await retarget(picked);
        },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: s.pricingFor,
            isDense: true,
            prefixIcon: const Icon(Icons.storefront_outlined, size: 18),
            // Dismissing the picker means "changed my mind", so going BACK to my
            // own prices needs its own control — the old dropdown had it as a
            // list row.
            suffixIcon: row == null
                ? const Icon(Icons.manage_search)
                : IconButton(
                    tooltip: s.myOwnPrices,
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => retarget(null),
                  ),
            helperText: !withHelper
                ? null
                : row == null
                    ? s.pricingForMeHint
                    : s.pricingForAgentHint(_targetType),
            helperMaxLines: 2,
            helperStyle: IntesharType.sans(11, color: cs.onSurfaceVariant),
          ),
          child: Text(
            _targetLabel(s, loc),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: IntesharText.bodyLg(color: cs.onSurface),
          ),
        ),
      );
  }
  /// B-114: search + company + governorate, beside the existing unpriced pill.
  /// The pill was the only filter, so finding one category in a multi-company
  /// catalog meant scrolling.
  Widget _filterBar(_S s, String loc, List<String> companies, List<String> govs,
      int shown, int total) {
    final filtering = _filtering;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(children: [
        _searchField(s, shown, total),
        if (companies.length > 1 || govs.isNotEmpty) ...[
          const SizedBox(height: IntesharSpacing.sm),
          Row(children: [
            if (companies.length > 1) Expanded(child: _companyField(s, companies)),
            // B-122: the governorate dropdown is gone. A sub-agent covers exactly
            // one governorate (B-127), so choosing the AGENT already chooses the
            // region — two controls for one fact just let them disagree.
            if (filtering) ...[
              const SizedBox(width: IntesharSpacing.xs),
              _clearFiltersButton(s),
            ],
          ]),
        ],
        ..._scopeNote(s, loc),
      ]),
    );
  }

  /// PROD-043: on a wide screen the picker, the search and the company share ONE row (was three stacked).
  Widget _wideControls(_S s, String loc, List<String> companies, int shown, int total) {
    return Padding(
      key: const ValueKey('pricing-controls-row'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(children: [
        Row(children: [
          if (_targets.isNotEmpty) ...[
            Expanded(flex: 4, child: _agentPickerField(s, loc, withHelper: false)),
            const SizedBox(width: IntesharSpacing.md),
          ],
          Expanded(flex: 4, child: _searchField(s, shown, total)),
          if (companies.length > 1) ...[
            const SizedBox(width: IntesharSpacing.md),
            Expanded(flex: 3, child: _companyField(s, companies)),
          ],
          if (_filtering) ...[
            const SizedBox(width: IntesharSpacing.xs),
            _clearFiltersButton(s),
          ],
        ]),
        ..._scopeNote(s, loc),
      ]),
    );
  }

  bool get _filtering => _query.isNotEmpty || _company.isNotEmpty || _gov.isNotEmpty;

  Widget _searchField(_S s, int shown, int total) => TextField(
        key: const ValueKey('pricing-search'),
        controller: _searchCtrl,
        decoration: InputDecoration(
          isDense: true,
          prefixIcon: const Icon(Icons.search, size: 18),
          hintText: s.searchHint,
          // Say what the filter DID, not just that one is on.
          suffixText: _filtering ? '$shown/$total' : null,
        ),
        onChanged: (v) => setState(() => _query = v.trim()),
      );

  Widget _companyField(_S s, List<String> companies) => DropdownButtonFormField<String>(
        key: const ValueKey('pricing-company'),
        initialValue: _company,
        isExpanded: true,
        decoration: InputDecoration(labelText: s.company, isDense: true),
        items: [
          DropdownMenuItem(value: '', child: Text(s.allCompanies)),
          for (final c in companies) DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (v) => setState(() => _company = v ?? ''),
      );

  Widget _clearFiltersButton(_S s) => IconButton(
        tooltip: s.clearFilters,
        icon: Icon(Icons.filter_alt_off_outlined, size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant),
        onPressed: () => setState(() {
          _searchCtrl.clear();
          _query = '';
          _company = '';
          _gov = '';
        }),
      );

  /// B-117: the export follows these controls, so say so — otherwise
  /// "Export" reads as "export everything" and the scoped file looks like
  /// data loss. UX-10 moved the buttons directly below this line, so the
  /// note now sits between the filters and the thing they scope.
  List<Widget> _scopeNote(_S s, String loc) => [
        if (_filter.isActive) ...[
          const SizedBox(height: 6),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              s.scopedTo(_scopeLabel(s, loc)),
              style: IntesharType.sans(12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant, w: IntesharWeight.semibold),
            ),
          ),
        ],
      ];

  /// Human description of the active scope, for the hint and the dialogs.
  String _scopeLabel(_S s, String loc) {
    final parts = <String>[
      if (_company.isNotEmpty) _company,
      if (_gov.isNotEmpty) governorateLabel(_gov, loc),
      if (_unpricedOnly) (loc == 'ar' ? 'غير المسعّرة' : 'unpriced'),
      if (_query.trim().isNotEmpty) '"${_query.trim()}"',
    ];
    return parts.isEmpty ? s.allCompanies : parts.join(' · ');
  }

  Widget _body(_S s) {
    if (!_authorized) {
      final cs = Theme.of(context).colorScheme;
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_outline, size: 48, color: cs.onSurfaceVariant),
            const SizedBox(height: IntesharSpacing.md),
            Text(
              s.unauthorized,
              style: IntesharType.sans(14, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      );
    }
    if (_locked) {
      final cs = Theme.of(context).colorScheme;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(IntesharSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline, size: 48, color: cs.onSurfaceVariant),
              const SizedBox(height: IntesharSpacing.md),
              Text(s.lockedBody,
                  textAlign: TextAlign.center,
                  style: IntesharType.sans(14, color: cs.onSurfaceVariant)),
              const SizedBox(height: IntesharSpacing.lg),
              FilledButton.icon(
                onPressed: () => _unlock(reload: _catalog == null),
                icon: const Icon(Icons.pin_outlined),
                label: Text(s.lockedButton),
              ),
            ],
          ),
        ),
      );
    }
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorState(error: _error!, onRetry: _load);
    final catalog = _catalog!;
    final cs = Theme.of(context).colorScheme;
    if (catalog.rows.isEmpty) {
      return Center(
        child: Text(
          s.empty,
          style: IntesharType.sans(14, color: cs.onSurfaceVariant),
        ),
      );
    }

    // Group rows by company, preserving the server's (company, name) order.
    // The "N unpriced" pill filters to categories still on default prices (B-080).
    final loc = Localizations.localeOf(context).languageCode;
    // B-117: the SAME filter object the export and the upload use, so what is
    // on screen and what lands in the sheet can never disagree.
    final visibleRows = _filter.apply(catalog.rows);
    final companies = <String>{
      for (final r in catalog.rows)
        if (r.companyName.isNotEmpty) r.companyName,
    }.toList()
      ..sort();
    final govs = <String>{
      for (final r in catalog.rows)
        for (final g in r.governorates)
          if (g.governorate.isNotEmpty) g.governorate,
    }.toList()
      ..sort();
    final groups = <String, List<CategoryPriceRow>>{};
    for (final row in visibleRows) {
      final key = row.companyName.isNotEmpty
          ? row.companyName
          : s.uncategorized;
      groups.putIfAbsent(key, () => []).add(row);
    }

    return Column(
      children: [
        // PROD-043: folded, one slim bar is left and the list takes the rest of the screen.
        if (_folded)
          _foldedBar(s, loc)
        else ...[
          _BalanceHeader(
            s: s,
            worth: catalog.inventoryWorth,
            unpriced: catalog.unpricedCount,
            unpricedOnly: _unpricedOnly,
            onToggleUnpriced: () => setState(() => _unpricedOnly = !_unpricedOnly),
          ),
          LayoutBuilder(
            builder: (context, box) => box.maxWidth >= _kOneRowWidth
                ? _wideControls(s, loc, companies, visibleRows.length, catalog.rows.length)
                : Column(children: [
                    if (_targets.isNotEmpty) _agentPicker(s, loc),
                    _filterBar(s, loc, companies, govs, visibleRows.length, catalog.rows.length),
                  ]),
          ),
          // UX-10: the bulk route, beside the grid it replaces.
          _bulkStrip(s),
        ],
        Expanded(
          child: visibleRows.isEmpty
              ? Center(
                  child: Text(
                    Localizations.localeOf(context).languageCode == 'ar'
                        ? 'كل الفئات مُسعّرة.'
                        : 'All categories are priced.',
                    style: IntesharType.sans(14, color: cs.onSurfaceVariant),
                  ),
                )
              : ListView(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 24),
                  children: [
                    for (final entry in groups.entries) ...[
                      SectionLabel(entry.key),
                      ...entry.value.map(
                        (row) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: IntesharSpacing.xs),
                          child: _PriceRow(
                            row: row,
                            ctrls: _ctrls,
                            original: _original,
                            s: s,
                            // UX-23: whose price this column is.
                            priceLabel: _priceLabel(s),
                            // UX-21/UX-01: "margin" is only the caller's margin
                            // when the caller is the one being priced — and only
                            // when the caller actually pays the official price,
                            // which HQ (who sets it) does not.
                            wording: _PriceWording.of(s,
                                forSelf: _targetId == null, hq: _callerIsHq),
                            enforceFloor: !_callerIsHq,
                            mayEdit: _mayEdit,
                          ),
                        ),
                      ),
                      const SizedBox(height: IntesharSpacing.sm),
                    ],
                  ],
                ),
        ),
        if (_mayEdit)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: SizedBox(
                width: double.infinity,
                // UX-69: the one Save writes every edited field, so it says how many
                // it is about to write. "Save prices" over 60 rows told the operator
                // nothing about what they had actually changed.
                child: ValueListenableBuilder<int>(
                  valueListenable: _dirtyCount,
                  builder: (context, dirty, _) => FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined, size: 18),
                    label: Text(dirty > 0 ? s.saveN(dirty) : s.save),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _BalanceHeader extends StatelessWidget {
  final _S s;
  final num worth;
  final int unpriced;
  final bool unpricedOnly;
  final VoidCallback onToggleUnpriced;
  const _BalanceHeader({
    required this.s,
    required this.worth,
    required this.unpriced,
    required this.unpricedOnly,
    required this.onToggleUnpriced,
  });

  @override
  Widget build(BuildContext context) {
    // This card is a BRAND fill, so its ink is the measured on-brand token — a
    // hardcoded `IntesharColors.ink` stayed black under a dark white-label brand.
    final onBrand = context.tones.onBrand;
    // PROD-043: about half its old height — tighter padding, and the basis sits beside the figure, not under it.
    return Container(
      key: const ValueKey('pricing-worth'),
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: context.tones.brand,
        borderRadius: BorderRadius.circular(IntesharRadii.lg),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.balanceLabel,
                  style: IntesharType.overline(
                    color: onBrand.withValues(alpha: 0.7),
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          Formatters.iqd(worth.round()),
                          // UX-127: was a hand-typed 26. `display` (24) is the step
                          // `BrandKpiStrip` paints its figures at, and this sits in a
                          // scale-down box, so the change cannot cost a digit.
                          style: IntesharText.display(color: onBrand)
                              .copyWith(height: 1),
                        ),
                      ),
                    ),
                    const SizedBox(width: IntesharSpacing.sm),
                    // UX-20: this and the dashboard's الرصيد (credited − granted out)
                    // are two large IQD figures one tap apart that never agree,
                    // because they are not the same quantity. Neither stated its
                    // basis; this one now does.
                    Flexible(
                      child: Text(
                        s.worthBasis,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IntesharType.sans(11,
                            color: onBrand.withValues(alpha: 0.75),
                            w: IntesharWeight.semibold),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: IntesharSpacing.sm),
          if (unpriced > 0)
            // Tap to filter the list to just the unpriced categories (toggle).
            InkWell(
              borderRadius: BorderRadius.circular(IntesharRadii.pill),
              onTap: onToggleUnpriced,
              // UX-154: this used to be wrapped in `Opacity(0.85)` when the
              // filter was off — and the pill is a DANGER count of categories
              // with no price, i.e. the thing on this screen most worth reading.
              // The filter's on/off state is already carried by the icon
              // swapping filled/outlined beside it, so the opacity was paying
              // contrast for a cue that was already there.
              //
              // Removing it was necessary but not sufficient. [StampPill] paints
              // a 14%-alpha tint and measures its label against
              // `cs.surface` — but this card is a BRAND FILL, so the gold came
              // through the tint and the label landed on #E19A25 at **2.60:1**
              // (2.35:1 with the old opacity). The pill needs the ground it was
              // measured against, so it gets one: an opaque `cs.surface` capsule
              // that restores the intended 4.65:1, plus an on-brand hairline so
              // the tap target still has a visible edge against the gold.
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(IntesharRadii.pill),
                    border: Border.all(color: onBrand, width: 1),
                  ),
                  child: StampPill(
                      label: s.unpriced(unpriced), color: context.status.danger),
                ),
                const SizedBox(width: IntesharSpacing.xs),
                // Was `onBrand` at 70% alpha. On the STOCK gold that measures
                // 4.58:1 and is fine — but `onBrand` is `legibleOn(brand)`, so
                // under a white-label brand it can be white with only ~4.8:1 to
                // spare, and fading white 30% toward that fill lands at ~2.98:1
                // (exactly the alert-banner failure in item 2). `onBrand` is the
                // measured token; 8.66:1 here, and safe on any brand.
                Icon(unpricedOnly ? Icons.filter_alt : Icons.filter_alt_outlined,
                    size: 16, color: onBrand),
              ]),
            ),
        ],
      ),
    );
  }
}

class _PriceRow extends StatelessWidget {
  final CategoryPriceRow row;
  final Map<String, TextEditingController> ctrls;

  /// UX-69: the loaded values, so the card can flag itself as edited.
  final Map<String, String> original;
  final _S s;

  /// UX-23: what the editable column is called — "سعرك" only when these really
  /// are the caller's own prices, otherwise the target account's name.
  final String priceLabel;

  /// UX-21/UX-01: how the official price, the computed difference and the loss
  /// warning are named for THIS caller and THIS target.
  final _PriceWording wording;

  /// PROD-038: show (and hold to) the Asiacell / Zain floor — every caller but HQ.
  final bool enforceFloor;

  /// PROD-204: false = the prices are only read.
  final bool mayEdit;
  const _PriceRow({
    required this.row,
    required this.ctrls,
    required this.original,
    required this.s,
    required this.priceLabel,
    required this.wording,
    this.enforceFloor = false,
    required this.mayEdit,
  });

  /// The field keys this card actually RENDERS (a regional row shows only its
  /// per-governorate fields, never the SKU-wide one).
  List<String> get _keys => _regionalRow(row)
      ? [for (final g in row.governorates) '${row.sku}::${g.governorate}']
      : ['${row.sku}::'];

  bool _dirty(String k) =>
      parseAmount(ctrls[k]?.text) != parseAmount(original[k]);

  @override
  Widget build(BuildContext context) {
    final listenables = [
      for (final k in _keys)
        if (ctrls[k] != null) ctrls[k]!,
    ];
    // Rebuilds only THIS card as its own fields change — the page above does not
    // rebuild per keystroke.
    return ListenableBuilder(
      listenable: Listenable.merge(listenables),
      builder: (context, _) => _card(context, _keys.any(_dirty)),
    );
  }

  Widget _card(BuildContext context, bool dirty) {
    final cs = Theme.of(context).colorScheme;
    final loc = Localizations.localeOf(context).languageCode;
    final regional = _regionalRow(row);
    return InkCard(
      // UX-135: was `all(14)`.
      ruleColor: row.priced ? context.status.success : cs.outline,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: OwnDirectionText(
                  row.name,
                  style: IntesharType.sans(
                    16,
                    color: cs.onSurface,
                    w: FontWeight.w700,
                  ),
                ),
              ),
              // UX-69: an unsaved edit is visible on the row it belongs to, so a
              // list of 60 says which 10 the bottom Save is about to write.
              if (dirty) ...[
                StampPill(
                  label: s.edited,
                  color: context.tones.brandInk,
                  icon: Icons.edit_outlined,
                  filled: false,
                ),
                const SizedBox(width: IntesharSpacing.sm),
              ],
              // UX-21: the two numbers on this card are a BUY and a SELL price
              // and nothing said which. The platform default is what this agent
              // pays, so name it that when the agent is pricing itself.
              Flexible(
                child: Text(
                  '${wording.official}: '
                  '${Formatters.iqd(row.officialPrice.round())}',
                  maxLines: 2,
                  textAlign: TextAlign.end,
                  style: IntesharType.mono(12, color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
          const SizedBox(height: IntesharSpacing.sm2),
          if (!regional) ...[
            // PROD-038: one price for the category, whatever governorate its cards carry.
            _PriceField(
              ctrl: ctrls['${row.sku}::'],
              original: original['${row.sku}::'] ?? '',
              available: row.available,
              lineValue: row.lineValue,
              officialPrice: row.officialPrice,
              priceLabel: priceLabel,
              wording: wording,
              s: s,
              mayEdit: mayEdit,
            ),
            // PROD-038: Asiacell / Zain may not go below the price from above. Said on the card,
            // and red as soon as the typed price is under it — Save refuses it too.
            if (enforceFloor && row.floor != null)
              Padding(
                padding: const EdgeInsets.only(top: IntesharSpacing.xs),
                child: Text(
                  s.floorHint(Formatters.iqd(row.floor!.round())),
                  style: IntesharType.sans(12,
                      color: (parseAmount(ctrls['${row.sku}::']?.text) ?? row.floor!) < row.floor!
                          ? cs.error
                          : cs.onSurfaceVariant),
                ),
              ),
          ] else ...[
            // Regional category: price ONLY per governorate — no global price (B-041).
            Text(
              s.byGovernorate,
              style: IntesharType.overline(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: IntesharSpacing.xs),
            ...row.governorates.map((g) {
              final label = g.governorate.isEmpty
                  ? s.untagged
                  : governorateLabel(g.governorate, loc);
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: IntesharSpacing.xs),
                child: _PriceField(
                  // The governorate is a HEADING over the field now, not the
                  // field's label — the box itself says "your price · IQD".
                  region: label,
                  ctrl: ctrls['${row.sku}::${g.governorate}'],
                  original: original['${row.sku}::${g.governorate}'] ?? '',
                  available: g.available,
                  lineValue: g.lineValue,
                  officialPrice: g.officialPrice,
                  priceLabel: priceLabel,
                  wording: wording,
                  s: s,
                  mayEdit: mayEdit,
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}

class _PriceField extends StatelessWidget {
  /// The governorate this price applies to, for a regional row. Null on a
  /// SKU-wide field. UX-69: it used to BE the field's label, which made a bare
  /// number under "بغداد" ambiguous between price, stock and value.
  final String? region;
  final TextEditingController? ctrl;

  /// The value loaded from the server — anything else means unsaved.
  final String original;
  final int available;

  /// `available × officialPrice`. UX-22: deliberately NOT a function of the price
  /// typed (B-082 — stock is valued at the platform price), which is exactly why
  /// it may not sit inside the input's row pretending to be its result.
  final num lineValue;

  /// The platform default for this SKU — the agent's cost, and the baseline the
  /// margin is measured against (UX-21).
  final num officialPrice;

  /// UX-23: the editable column's name — "سعرك", or the target account's.
  final String priceLabel;

  /// UX-21/UX-01: what to call the official price, the computed difference and
  /// the below-the-line warning for this caller/target pair.
  final _PriceWording wording;
  final _S s;
  final bool mayEdit;
  const _PriceField({
    this.region,
    required this.ctrl,
    required this.original,
    required this.available,
    required this.lineValue,
    required this.officialPrice,
    required this.priceLabel,
    required this.wording,
    required this.s,
    required this.mayEdit,
  });

  @override
  Widget build(BuildContext context) {
    final c = ctrl;
    if (c == null) return _content(context, false, null);
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: c,
      builder: (context, v, _) => _content(
        context,
        parseAmount(v.text) != parseAmount(original),
        parseAmount(v.text),
      ),
    );
  }

  /// UX-21: the one number the business runs on, computed instead of subtracted
  /// by hand once per category. Absolute + percent of cost, tinted (and worded,
  /// and iconed — never colour alone) when the agent would be selling at a loss.
  Widget _marginBlock(BuildContext context, num? typed) {
    final cs = Theme.of(context).colorScheme;
    // The currency rides on the caption, so the number itself stays short enough
    // to sit beside a 152px field on a POS handheld without ellipsizing.
    final label = Text(
      '${wording.delta} · ${s.currency}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: IntesharType.overline(color: cs.onSurfaceVariant),
    );
    if (typed == null) {
      // Empty field — no price, so no margin to state. Say nothing rather than
      // showing a margin of "−cost".
      return Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          label,
          Text('—', style: IntesharType.mono(12, color: cs.onSurfaceVariant)),
        ],
      );
    }
    final m = typed - officialPrice;
    final negative = m < 0;
    final sign = m > 0 ? '+' : (negative ? '−' : '');
    // Percent of cost. Only meaningful against a non-zero official price — an
    // unpriced SKU would otherwise divide by zero and read "∞%".
    final pct = officialPrice > 0 ? ((m / officialPrice) * 100).abs() : null;
    final pctText = pct == null ? '' : ' (${_pct(pct)}%)';
    final color = negative ? context.status.danger : cs.onSurface;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        label,
        Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (negative) ...[
              Icon(Icons.trending_down, size: 14, color: context.status.danger),
              const SizedBox(width: IntesharSpacing.xs),
            ],
            Flexible(
              child: Text(
                '$sign${Formatters.money(m.abs())}$pctText',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: IntesharType.mono(12, color: color, w: FontWeight.w800),
              ),
            ),
          ],
        ),
        // Not colour alone.
        if (negative)
          Text(
            wording.below,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: IntesharType.sans(11, color: context.status.danger, w: FontWeight.w700),
          ),
      ],
    );
  }

  Widget _content(BuildContext context, bool dirty, num? typed) {
    final cs = Theme.of(context).colorScheme;
    final brandInk = context.tones.brandInk;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (region != null)
          Padding(
            padding: const EdgeInsets.only(bottom: IntesharSpacing.xs),
            child: Row(children: [
              Icon(Icons.place_outlined,
                  size: 13, color: dirty ? brandInk : cs.onSurfaceVariant),
              const SizedBox(width: IntesharSpacing.xs),
              Flexible(
                child: Text(
                  // Not colour alone: the edited line says so in words.
                  dirty ? '${region!} · ${s.edited}' : region!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IntesharType.sans(12,
                      color: dirty ? brandInk : cs.onSurfaceVariant,
                      w: dirty ? FontWeight.w800 : IntesharWeight.semibold),
                ),
              ),
            ]),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: 152,
              child: TextField(
                controller: ctrl,
                enabled: mayEdit,
                keyboardType: TextInputType.number,
                inputFormatters: const [ThousandsInputFormatter()],
                style: IntesharType.mono(14, color: cs.onSurface),
                decoration: InputDecoration(
                  // Always says WHAT the number is, whose it is (UX-23), and in
                  // which currency.
                  labelText: priceLabel,
                  isDense: true,
                  suffixText: s.currency,
                  suffixStyle: IntesharType.sans(12, color: cs.onSurfaceVariant),
                ),
              ),
            ),
            const SizedBox(width: IntesharSpacing.md),
            // UX-21: the margin sits where the value used to — beside the field,
            // because unlike the value it IS a function of what is typed.
            Expanded(child: _marginBlock(context, typed)),
          ],
        ),
        // UX-22: stock and its value are facts about the inventory, not results
        // of this input, so they live on their own line below it and say what
        // they are priced at. In the input's row at equal weight, a value that
        // did not move when the price dropped read as "it didn't save".
        const SizedBox(height: 6),
        Wrap(
          spacing: IntesharSpacing.md,
          runSpacing: 2,
          children: [
            Text(
              '${s.available}: ${Formatters.money(available)}',
              style: IntesharType.sans(12, color: cs.onSurfaceVariant),
            ),
            Text(
              '${s.lineValue}: ${Formatters.iqd(lineValue.round())} · ${s.atOfficialPrice}',
              style: IntesharType.sans(12, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ],
    );
  }
}

/// PROD-130: whether a failed price-sheet call is only a LATE answer — the request went out and nothing came back in
/// time. The server goes on applying the sheet, so the page must not say «مشكلة في الاتصال» (the operator then uploads
/// the file a second time) but that the prices are still being applied.
@visibleForTesting
bool sheetAnswerIsLate(Object? e) =>
    e is DioException && (e.type == DioExceptionType.receiveTimeout || e.type == DioExceptionType.sendTimeout);
