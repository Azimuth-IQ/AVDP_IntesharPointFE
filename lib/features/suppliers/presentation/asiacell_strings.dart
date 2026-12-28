import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/domain/supplier_models.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_strings.dart';
import 'package:inteshar/features/suppliers/presentation/supplier_sales_strings.dart';

/// The words of Asiacell's pages (PROD-057). The page is «تعبئة آسياسيل»; what it sells are top-ups and bundles, bought
/// through Masal and sent to the customer's number, so nothing here says «card» or «code». Sentences that are the same for
/// every supplier stay in [NojoomStrings].
class AsiacellStrings extends NojoomStrings {
  const AsiacellStrings(super.ar);

  @override
  String get title => p('Asiacell top-up', 'تعبئة آسياسيل');
  @override
  String get subtitle => p('HQ\'s wallet is its inventory of top-ups and bundles. Shops pay from their normal balance.',
      'محفظة الإدارة هي مخزونها من التعبئات والباقات. المتاجر تدفع من رصيدها العادي.');
  @override
  String get off => p('Asiacell\'s top-ups are switched off on this server.', 'تعبئة آسياسيل متوقفة على هذا الخادم.');
  @override
  String get tabCompanies => p('Top-ups and bundles', 'التعبئات والباقات');

  /// How many were sold.
  @override
  String cardsN(int n) => p(n == 1 ? '1 sale' : '$n sales', '$n ${n % 100 >= 3 && n % 100 <= 10 ? 'عمليات' : 'عملية'}');

  /// Asiacell sells the same everywhere: the item's name says it all.
  @override
  String item(String name, String? governorate) => name;

  // The wallet
  @override
  String get inventory => p('Asiacell top-up inventory', 'مخزون تعبئة آسياسيل');
  @override
  String inventoryHelp(bool typed) => typed
      ? p('How much HQ can still buy through Masal. Each sale takes Masal\'s price off it; a refund puts it back.',
          'كم يمكن للإدارة أن تشتري بعد من ماسال. كل عملية بيع تخصم منه سعر ماسال، والإرجاع يعيده.')
      : p('This is our wallet at Masal. Top it up there and it changes here by itself.',
          'هذه محفظتنا لدى ماسال. عبّئها هناك وتتغيّر هنا تلقائياً.');
  @override
  String get walletUnreadable => p('Masal is not answering about the wallet. Nothing can be given until it does.',
      'ماسال لا تجيب عن المحفظة. لا يمكن منح أي مبلغ حتى تجيب.');
  @override
  String get walletGone => p('Masal no longer gives our wallet\'s amount', 'لم تعد ماسال تعطي رصيد محفظتنا');
  @override
  String walletEmpty(bool typed) => typed
      ? p('The wallet is empty. Add to it: until then nothing sells and nothing can be given.',
          'المحفظة فارغة. أضف إليها: قبل ذلك لا يُباع شيء ولا يمكن منح أي مبلغ.')
      : p('The wallet is empty. Top it up at Masal: until then nothing sells and nothing can be given.',
          'المحفظة فارغة. عبّئها لدى ماسال: قبل ذلك لا يُباع شيء ولا يمكن منح أي مبلغ.');
  @override
  String walletRefused(String when, {required bool atSupplier}) => atSupplier
      ? p('Masal refused a sale at $when: our account there could not cover it. Top it up with them.',
          'رفضت ماسال بيعاً في $when لأن حسابنا لديها لا يغطيه. عبّئه لديها.')
      : super.walletRefused(when, atSupplier: false);
  @override
  String lowAlertNone(bool typed) => typed
      ? super.lowAlertNone(true)
      : p('HQ is told when the wallet no longer covers the cheapest item on sale',
          'تُنبَّه الإدارة عندما لا تغطي المحفظة أرخص صنف معروض');
  @override
  String walletName(bool typed) => typed ? super.walletName(true) : p('Masal\'s wallet', 'محفظة ماسال');
  @override
  String get theirsNone => p('Masal gives no amount for our account', 'لا تعطي ماسال رصيداً لحسابنا');
  @override
  String get addHelp => p('How much HQ can buy through Masal: what you paid them, or agreed with them. It is added to what is left.',
      'كم يمكن للإدارة أن تشتري من ماسال: ما دفعته لها، أو ما اتفقتم عليه. يُضاف إلى المتبقي.');
  @override
  String takeOffHelp(String v) => p('To correct a figure, or when Masal gave money back. Up to $v.',
      'لتصحيح رقم، أو إذا أعادت ماسال مبلغاً. حتى $v.');
  @override
  String useTitle(bool typed) => typed ? super.useTitle(true) : p('Go by Masal\'s wallet?', 'اعتماد محفظة ماسال؟');

  // The connection
  @override
  String get testSupplier => p('Masal\'s test system', 'نظام ماسال التجريبي');
  @override
  String get answering => p('Masal is answering', 'ماسال تجيب');
  @override
  String notAnswering(String since) => p('Masal has not answered since $since', 'ماسال لا تجيب منذ $since');
  @override
  String get notAnsweringHelp =>
      p('Top-ups and bundles are refused, and nothing is charged.', 'تُرفض التعبئات والباقات، ولا يُخصم أي مبلغ.');
  @override
  String get noKey => p('The server has no key for Masal.', 'لا يوجد مفتاح ربط مع ماسال على الخادم.');
  @override
  String get testOk => p('Masal answered', 'أجابت ماسال');
  @override
  String get testFailed => p('Masal did not answer', 'لم تجب ماسال');
  @override
  String get connectTitle => p('Connect to Masal?', 'الاتصال بماسال؟');
  @override
  String get connectBody => p('Shops see Asiacell\'s top-ups and bundles again, with the same prices and amounts.',
      'تعود تعبئات آسياسيل وباقاتها إلى المتاجر، بنفس الأسعار والمبالغ.');
  @override
  String get disconnectTitle => p('Disconnect from Masal?', 'فصل الاتصال بماسال؟');
  @override
  String get disconnectBody => p(
      'Asiacell\'s top-ups and bundles disappear from the shops at once; its uploaded cards stay. Amounts, prices and reports stay too, and you can connect again at any time.',
      'تختفي تعبئات آسياسيل وباقاتها من المتاجر فوراً، وتبقى بطاقاتها المرفوعة. تبقى أيضاً المبالغ والأسعار والتقارير، ويمكنك الاتصال من جديد في أي وقت.');
  @override
  String disconnectedBy(String who, String when) => p('Disconnected by $who at $when. $disconnectedHelp', 'فصله $who في $when. $disconnectedHelp');
  @override
  String get disconnectedHelp => p('Shops do not see the top-ups and bundles.', 'لا ترى المتاجر التعبئات والباقات.');

  // How selling goes
  @override
  String get cardsOnSale => p('Items on sale', 'أصناف معروضة');
  @override
  String get soldLastDay => p('Sold in 24 hours', 'المبيعات في 24 ساعة');
  @override
  String get failedLastDay => p('Failed in 24 hours', 'الفاشلة في 24 ساعة');

  @override
  String ended(String text) {
    for (final (start, en, arT) in const [
      ('Not sold by the supplier: ', 'It did not go through', 'لم تتم'),
      ('Asiacell did not accept it: ', 'Asiacell did not accept it', 'لم تقبلها آسياسيل'),
      ('Masal\'s sale under this number is not the one we asked for: ', 'Masal\'s record is not of this sale', 'سجل ماسال لا يطابق هذه العملية'),
    ]) {
      if (text.startsWith(start)) return '${p(en, arT)}: ${_other(text.substring(start.length))}';
    }
    const code = 'Masal: ';
    if (text.startsWith(code)) return _code(text.substring(code.length));
    final cut = text.indexOf(' — ');
    final head = cut < 0 ? text : text.substring(0, cut);
    final said = switch (head) {
      'Asiacell did not accept it' => p(head, 'لم تقبلها آسياسيل'),
      'Masal has not ended this sale yet' => p('Masal has not finished it yet', 'لم تنهها ماسال بعد'),
      'Confirmed by HQ' => p(head, 'أكدتها الإدارة'),
      'Settled with the shop by HQ' => p(head, 'سوّتها الإدارة مع المتجر'),
      'Never sent to the supplier' => p('It never reached Masal', 'لم تصل إلى ماسال'),
      'Not charged by the supplier' => p('Masal did not charge us for it', 'لم تحتسبها ماسال علينا'),
      'No answer from Masal' => p(head, 'لم تجب ماسال'),
      'Masal cannot be reached' => p(head, 'لا يمكن الوصول إلى ماسال'),
      'Masal\'s answer could not be read' => p(head, 'جواب ماسال غير مفهوم'),
      _ => null,
    };
    return said == null ? super.ended(text) : '$said${cut < 0 ? '' : text.substring(cut)}';
  }

  /// Masal answers a sale it does not make with a code. The ones it documents are said in words; any other is shown as
  /// it came, for HQ to ask Masal about.
  String _code(String code) => switch (code) {
        'INSUFFICIENT_BALANCE' || 'INSUFFICIENT_FUNDS' => p('Our wallet at Masal did not cover it', 'لم تغطّها محفظتنا لدى ماسال'),
        'PRICE_CHANGED' || 'PRODUCT_PRICE_CHANGED' => p('Its price at Masal has changed', 'تغيّر سعرها لدى ماسال'),
        'PRODUCT_UNAVAILABLE' || 'BUNDLE_PAUSED' => p('Masal does not offer it now', 'لا تعرضها ماسال الآن'),
        'NOT_ELIGIBLE' || 'INVALID_MSISDN' => p('Asiacell does not accept it for this number', 'لا تقبلها آسياسيل لهذا الرقم'),
        'IP_NOT_ALLOWED' || 'LAUNCH_REQUIRED' || 'HTTP 401' || 'HTTP 403' =>
          p('Masal does not allow our account to sell', 'لا تسمح ماسال لحسابنا بالبيع'),
        _ => p('Masal answered with the code $code', 'أجابت ماسال بالرمز $code'),
      };

  /// What differs in Masal's record, as the server names it. Asiacell's own reasons stay as they are.
  String _other(String what) => switch (what) {
        'another reference' => p(what, 'مرجع آخر'),
        'another item' => p(what, 'صنف آخر'),
        'another amount' => p(what, 'مبلغ آخر'),
        'another currency' => p(what, 'عملة أخرى'),
        _ => what,
      };

  // On HQ's home page
  @override
  String get homeTile => p('Asiacell top-up', 'تعبئة آسياسيل');
  @override
  String get homeEmpty => p('The wallet for Asiacell\'s top-ups is empty', 'محفظة تعبئة آسياسيل فارغة');
  @override
  String get homeEmptyHelp => p('Nothing sells until it is topped up', 'لا يُباع شيء حتى تُعبّأ');
  @override
  String homeLow(String v) => p('The wallet for Asiacell\'s top-ups is low: $v', 'محفظة تعبئة آسياسيل منخفضة: $v');
  @override
  String homeNeedsHq(int n) => p(n == 1 ? '1 Asiacell top-up needs you' : '$n Asiacell top-ups need you', 'عمليات تعبئة آسياسيل تحتاج قرارك: $n');
  @override
  String get homeNeedsHqHelp => p('See «Unconfirmed sales»', 'راجع «مبيعات غير مؤكدة»');
  @override
  String homeLosing(int n) =>
      p(n == 1 ? '1 Asiacell top-up price loses money' : '$n Asiacell top-up prices lose money', 'أسعار خاسرة على تعبئة آسياسيل: $n');

  // Main agents
  @override
  String get agentsHelp => p('Give a main agent an amount of the wallet. Its shops sell until it runs out.',
      'امنح الوكيل الرئيسي مبلغاً من المحفظة. تبيع متاجره حتى ينفد.');
  @override
  String giveHelp(String v) => p(
      'Up to $v. It becomes the agent\'s Asiacell top-up inventory and adds the same to the balance it can hand down.',
      'حتى $v. يصبح مخزون الوكيل من تعبئة آسياسيل، ويزيد الرصيد الذي يمكنه توزيعه بالمقدار نفسه.');
  @override
  String get wholeHelp => p('No amount to give: its shops sell as long as the wallet covers the sale.',
      'لا حاجة إلى منح مبلغ: تبيع متاجره ما دامت المحفظة تغطي البيع.');

  // Top-ups and bundles
  @override
  String get companiesHelp => p(
      'They come from Masal by themselves. Shops see an item once Asiacell is open, the item is on sale, and it has a price.',
      'تأتي من ماسال تلقائياً. ترى المتاجر الصنف عندما تكون آسياسيل مفتوحة، والصنف معروضاً للبيع، وله سعر.');
  @override
  String get noCompanies => p('Nothing read from Masal yet. Press «Check now».', 'لم يُقرأ شيء من ماسال بعد. اضغط «تحديث الآن».');
  @override
  String lastSync(String when) => p('Read from Masal at $when', 'قُرئت من ماسال في $when');
  @override
  String synced(int n) => p('Masal answered: $n on its list', 'أجابت ماسال: في قائمتها $n');
  @override
  String get closeBody => p('Its top-ups and bundles disappear from the shops at once; its uploaded cards stay. Prices and reports stay too.',
      'تختفي تعبئاتها وباقاتها من المتاجر فوراً، وتبقى بطاقاتها المرفوعة. تبقى أيضاً الأسعار والتقارير.');
  @override
  String get shownUnder => p('Shops see them under', 'تراها المتاجر تحت');
  @override
  String get openNote => p('Shops see only what has a price. Set it under «$tabPrices».', 'لا ترى المتاجر إلا ما له سعر. حدده في «$tabPrices».');
  @override
  String showBody(String name) => p('Shops see «$name» once it has a price.', 'ترى المتاجر «$name» عندما يكون لها سعر.');

  String get topUps => p('Top-ups', 'تعبئة الرصيد');
  String get otherBundles => p('Other bundles', 'باقات أخرى');
  String onSaleOf(int n, int of) => p('On sale: $n of $of', 'معروض للبيع: $n من $of');
  String itemsN(int n) => p(n == 1 ? '1 item' : '$n items', '$n ${n % 100 >= 3 && n % 100 <= 10 ? 'أصناف' : 'صنف'}');

  /// An agent with a price of its own sells an item that has none for everyone.
  String unpricedOnSale(int n) => p(
      n == 1
          ? '1 item on sale has no price under «$forEveryone». Only agents with their own price sell it.'
          : '$n items on sale have no price under «$forEveryone». Only agents with their own price sell them.',
      'أصناف معروضة بلا سعر في «$forEveryone»، فلا يبيعها إلا وكيل له سعر خاص: $n');
  String get noneForEveryone => p('No price for everyone', 'بلا سعر للجميع');
  String noneForEveryoneN(int n) => '$noneForEveryone: $n';
  String get paused => p('Stopped by Asiacell', 'أوقفتها آسياسيل');
  String get itemsHelp => p('An item\'s name is changed in the catalog.', 'لتغيير اسم صنف افتح «الكتالوج».');
  String get family => p('Group', 'المجموعة');
  String get familyName => p('Name in the shops', 'الاسم في المتاجر');
  String familyNameHelp(String theirs) => p('Empty = Masal\'s name: $theirs', 'فارغ = الاسم لدى ماسال: $theirs');
  String get familyPlace => p('Place in the list', 'الترتيب في القائمة');

  // Prices
  @override
  String get onlyHq => p('Only HQ sets these prices. What has no price is not sold.',
      'الإدارة وحدها تحدد هذه الأسعار. ما لا سعر له لا يُباع.');
  @override
  String get publicPrice => p('Official', 'الرسمي');
  @override
  String get noPriceHint => p('Not sold', 'لا يُباع');
  String get allPriced => p('Every item has a price', 'لكل صنف سعر');
  String unpriced(int n) => p('Without a price: $n', 'بلا سعر: $n');
  String pricedOf(int n, int of) => p('With a price: $n of $of', 'له سعر: $n من $of');
  String ownOf(int n, int of) => p('Own price: $n of $of', 'سعر خاص: $n من $of');
  @override
  String get followConfirmBody =>
      p('Every item goes back to following the level above.', 'تعود كل الأصناف إلى اتباع المستوى الأعلى.');
  @override
  String get followsAbove => p('Follows the level above on every item', 'يتبع المستوى الأعلى في كل الأصناف');
  @override
  String get editorHelpHq => p('What the shops pay. The same comes off the main agent\'s amount. What has no price is not sold.',
      'ما يدفعه المتجر، وهو نفسه ما يُخصم من مبلغ الوكيل الرئيسي. ما لا سعر له لا يُباع.');
  @override
  String get noCards => p('No top-ups or bundles yet.', 'لا توجد تعبئات أو باقات بعد.');

  // Accounts
  @override
  String get cardsSold => p('Sales', 'المبيعات');
  @override
  String get paidToVendor => p('Paid to Masal', 'دُفع لماسال');
  @override
  String get differenceHelp => p(
      'What the shops paid, less what was paid to Masal. HQ settles it with the main agent outside the system.',
      'ما دفعته المتاجر ناقص ما دُفع لماسال. تسوّيه الإدارة مع الوكيل الرئيسي خارج النظام.');
  @override
  String get inDoubt => p('Waiting for Masal', 'بانتظار ماسال');
  @override
  String get byCard => p('By item', 'حسب الصنف');

  // A main agent's own page
  @override
  String get mineSubtitle => p('HQ gives you an amount for Asiacell\'s top-ups and bundles and sets every price',
      'تمنحك الإدارة مبلغاً لتعبئات آسياسيل وباقاتها وتحدد كل الأسعار');
  @override
  String get mineHelp => p('Each sale takes its price off this amount. The shop pays the same price from its normal balance.',
      'كل بيع يخصم سعره من هذا المبلغ. ويدفع المتجر السعر نفسه من رصيده العادي.');
  @override
  String get notOpened => p('HQ has not opened Asiacell\'s top-ups for you yet.', 'لم تفتح لك الإدارة تعبئة آسياسيل بعد.');
}

/// The words of Asiacell's sales that need HQ.
class AsiacellSalesStrings extends SupplierSalesStrings {
  const AsiacellSalesStrings(super.ar);

  @override
  String get unconfirmedHelp => p(
      'If Masal\'s answer to a sale does not reach us, the sale waits here and its price stays held. The system asks again every minute, until the number has it or the shop gets its money back.',
      'إذا لم يصلنا رد ماسال على عملية بيع، تنتظر العملية هنا ويبقى سعرها محجوزاً. يعيد النظام السؤال كل دقيقة حتى تصل إلى الرقم أو يعود المبلغ إلى المتجر.');
  @override
  String get askNow => p('Ask Masal now', 'اسأل ماسال الآن');
  @override
  String get askNowHelp => p('Asks right away instead of waiting for the next minute. It never sends it a second time.',
      'يسأل فوراً دون انتظار الدقيقة التالية. لا يرسلها مرة ثانية أبداً.');
  @override
  String get stillWaiting =>
      p('Masal has not answered yet. The system asks again every minute.', 'لم تُجب ماسال بعد. يعيد النظام السؤال كل دقيقة.');
  @override
  String completed(int n) => p('Completed: $n', 'اكتملت: $n');
  @override
  String get waitingHelp => p('Waiting for Masal\'s answer. Settle it yourself only if Masal told you what happened.',
      'بانتظار رد ماسال. لا تحسمها بنفسك إلا إذا أخبرتك ماسال بما حدث.');
  @override
  String get needsYouHelp => p(
      'Masal\'s record does not match this sale, so its price stays held. Ask Masal, then say whether the number got it or give the shop its money back.',
      'سجل ماسال لا يطابق هذه العملية، فبقي سعرها محجوزاً. اسأل ماسال، ثم أكّد أنها وصلت إلى الرقم أو أعد المبلغ إلى المتجر.');
  @override
  String get deliver => p('The number got it', 'وصلت إلى الرقم');
  @override
  String get codeLabel => p('Masal\'s number for the sale', 'رقم العملية لدى ماسال');
  @override
  String get delivered => p('Confirmed. The shop can print its receipt.', 'تم التأكيد. يمكن للمتجر طباعة وصلها.');
  @override
  String get refundBody => p('The shop gets its money back. Only do this once Masal told you that the number did not get it.',
      'يعود المبلغ إلى المتجر. افعل ذلك فقط بعد أن تخبرك ماسال بأنها لم تصل إلى الرقم.');
  @override
  String status(SupplierOrder o) => switch (o.status) {
        'FAILED' when o.lateSaleAt != null => p('Went through after the refund', 'تمّت بعد إرجاع المبلغ'),
        'UNKNOWN' => p('Waiting for Masal', 'بانتظار ماسال'),
        'REFUNDED' => p('Sold · refunded by Masal', 'مُباعة · أرجعتها ماسال'),
        _ => super.status(o),
      };

  String get arrivedTitle => p('Did the number get it?', 'هل وصلت إلى الرقم؟');
  String get arrivedBody => p('The sale ends as done and the shop pays its price. Only do this once Masal told you so.',
      'تكتمل العملية ويدفع المتجر سعرها. افعل ذلك فقط بعد أن تؤكد لك ماسال وصولها.');

  String get lateHelp => p(
      'The number got it after the shop had its money back. Settle its price with the shop, then press «$settled».',
      'وصلت إلى الرقم بعد أن عاد المبلغ إلى المتجر. سوِّ سعرها مع المتجر، ثم اضغط «$settled».');
  String get settled => p('Settled', 'تمت التسوية');
  String get settledTitle => p('Settled with the shop?', 'هل سُوّيت مع المتجر؟');
  String get settledBody => p('It leaves this list. No balance changes.', 'تخرج من هذه القائمة. لا يتغيّر أي رصيد.');

  /// What to give Masal when asking about a sale: its own number once it gave one, else ours.
  String reference(String id) => p('Reference for Masal: $id', 'المرجع لدى ماسال: $id');
}

/// A part of Asiacell's list as the shops see it. No [group] = the top-ups, or bundles of no family.
typedef AsiacellSection<T> = ({String key, String title, NojoomGroup? group, List<T> items});

/// Asiacell's list as the shops see it: the top-ups by amount, then each family of bundles in HQ's order, its bundles by
/// amount too, and last the bundles of a family that is not on the list any more. Empty parts are left out.
List<AsiacellSection<T>> asiacellSections<T>(
  Iterable<T> items, {
  required NojoomKind Function(T) kindOf,
  required List<NojoomGroup> groups,
  required AsiacellStrings words,
}) {
  final known = {for (final g in groups) g.key};
  final byAmount = items.toList()..sort((a, b) => (kindOf(a).amount ?? 0).compareTo(kindOf(b).amount ?? 0));
  List<T> where(bool Function(NojoomKind) test) => [for (final i in byAmount) if (test(kindOf(i))) i];
  return [
    (key: 'top-ups', title: words.topUps, group: null, items: where((k) => k.isTopUp)),
    for (final g in groups)
      (key: g.key, title: g.title, group: g, items: where((k) => k.isBundle && k.group == g.key)),
    (key: 'other', title: words.otherBundles, group: null, items: where((k) => !k.isTopUp && !known.contains(k.group))),
  ].where((s) => s.items.isNotEmpty).toList();
}
