import 'package:flutter/widgets.dart';
import 'package:inteshar/core/geo/governorates.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/suppliers/presentation/asiacell_strings.dart';

/// The words of Al-Rabiaa's pages (PROD-133), English and Arabic side by side like the rest of the app. Asiacell's
/// (PROD-057) are the same, but for the sentences in [AsiacellStrings].
class NojoomStrings {
  final bool ar;
  const NojoomStrings(this.ar);
  factory NojoomStrings.of(BuildContext c, Supplier supplier) =>
      NojoomStrings.forLanguage(supplier, ar: Localizations.localeOf(c).languageCode == 'ar');
  factory NojoomStrings.forLanguage(Supplier supplier, {required bool ar}) =>
      supplier == Supplier.asiacell ? AsiacellStrings(ar) : NojoomStrings(ar);
  String p(String en, String arT) => ar ? arT : en;

  // Page
  String get eyebrow => p('Catalog', 'الكتالوج');
  String get title => p('Al-Rabiaa', 'الرابعة');
  String get subtitle => p('HQ\'s wallet is its inventory of these cards. Shops pay from their normal balance.',
      'محفظة الإدارة هي مخزونها من هذه البطاقات. المتاجر تدفع من رصيدها العادي.');
  String get off => p('Al-Rabiaa\'s cards are switched off on this server.', 'بطاقات الرابعة متوقفة على هذا الخادم.');
  String get tabOverview => p('Overview', 'نظرة عامة');
  String get tabCompanies => p('Companies', 'الشركات');
  String get tabPrices => p('Prices', 'الأسعار');
  String get tabAgents => p('Main agents', 'الوكلاء الرئيسيون');
  String get tabAccounts => p('Accounts', 'الحسابات');

  // Shared
  String get save => p('Save', 'حفظ');
  String get saved => p('Saved', 'تم الحفظ');
  String get cancel => p('Cancel', 'إلغاء');
  String get choose => p('Choose', 'اختر');
  String get edit => p('Edit', 'تعديل');
  String get amountLabel => p('Amount', 'المبلغ');
  String get today => p('Today', 'اليوم');
  String get thisMonth => p('This month', 'هذا الشهر');
  String get lastMonth => p('Last month', 'الشهر الماضي');
  String get allGovernorates => p('Every governorate', 'كل المحافظات');
  String gov(String? code) =>
      (code ?? '').isEmpty ? allGovernorates : governorateLabel(code!, ar ? 'ar' : 'en');

  /// An item and where it is sold: «1 month · Basra».
  String item(String name, String? governorate) => '$name · ${gov(governorate)}';
  String cardsN(int n) => p(n == 1 ? '1 card' : '$n cards', '$n ${n % 100 >= 3 && n % 100 <= 10 ? 'بطاقات' : 'بطاقة'}');
  String typeLabel(String t) => switch (t) {
        'INTESHAR' => p('HQ', 'الإدارة'),
        'AGENT1' => p('Main agent', 'وكيل رئيسي'),
        'AGENT2' => p('Sub-agent', 'وكيل فرعي'),
        'STORE' => p('Shop', 'متجر'),
        _ => t,
      };

  // HQ's inventory: the wallet
  String get inventory => p('Al-Rabiaa inventory', 'مخزون الرابعة');
  String inventoryHelp(bool typed) => typed
      ? p('How much HQ can still buy from Al-Rabiaa. Each card sold takes Al-Rabiaa\'s price off it; a refund puts it back.',
          'كم يمكن للإدارة أن تشتري بعد من الرابعة. كل بطاقة تُباع تخصم منه سعر الرابعة، والإرجاع يعيده.')
      : p('This is the wallet at Al-Rabiaa. Top it up there and it changes here by itself.',
          'هذه هي المحفظة لدى الرابعة. عبّئها هناك وتتغيّر هنا تلقائياً.');
  String get withAgents => p('With main agents', 'لدى الوكلاء الرئيسيين');
  String get canGive => p('Left to give', 'المتبقي للمنح');
  String readAt(String when) => p('Read at $when', 'قُرئ في $when');
  String get walletUnreadable => p('Al-Rabiaa is not answering about the wallet. Nothing can be given until it does.',
      'الرابعة لا تجيب عن المحفظة. لا يمكن منح أي مبلغ حتى تجيب.');
  String get walletGone => p('Al-Rabiaa no longer gives our wallet\'s amount', 'لم تعد الرابعة تعطي رصيد محفظتنا');
  String get walletGoneHelp => p('Nothing can be given until you go by the amount HQ types',
      'لا يمكن منح أي مبلغ حتى تعتمد المبلغ الذي تكتبه الإدارة');
  String unreadable(NojoomHq a) => a.walletGone ? '$walletGone. $walletGoneHelp.' : walletUnreadable;
  String walletEmpty(bool typed) => typed
      ? p('The wallet is empty. Add to it: until then no card sells and nothing can be given.',
          'المحفظة فارغة. أضف إليها: قبل ذلك لا تُباع أي بطاقة ولا يمكن منح أي مبلغ.')
      : p('The wallet is empty. Top it up at Al-Rabiaa: until then no card sells and nothing can be given.',
          'المحفظة فارغة. عبّئها لدى الرابعة: قبل ذلك لا تُباع أي بطاقة ولا يمكن منح أي مبلغ.');
  String overGiven(String v) => p('The main agents hold $v more than the wallet has. Top it up, or take some back.',
      'لدى الوكلاء أكثر مما في المحفظة بـ $v. عبّئها، أو استرجع بعض المبالغ.');
  String get walletLow => p('Low — top it up', 'منخفضة — عبّئها');
  String walletHeld(int cards, String amount) =>
      p('Reserved right now: ${cardsN(cards)}, $amount', 'محجوز الآن: ${cardsN(cards)}، $amount');
  String walletRefused(String when, {required bool atSupplier}) => atSupplier
      ? p('Al-Rabiaa refused a sale at $when: our account there could not cover it. Top it up with them.',
          'رفضت الرابعة بيعاً في $when لأن حسابنا لديها لا يغطيه. عبّئه لديها.')
      : p('A sale was refused at $when because the wallet could not cover it.', 'رُفض بيع في $when لأن المحفظة لا تغطيه.');
  String get emptyRemoves => p('Leave it empty to remove it.', 'اتركه فارغاً لإزالته.');
  String get lowAlert => p('Low-wallet alert', 'تنبيه انخفاض المحفظة');
  String lowAlertAt(String v) => p('HQ is told when the wallet falls below $v', 'تُنبَّه الإدارة عندما تنزل المحفظة عن $v');
  String lowAlertNone(bool typed) => typed
      ? p('HQ is told when less than a tenth of the last amount is left', 'تُنبَّه الإدارة عندما يبقى أقل من عُشر آخر مبلغ')
      : p('HQ is told when Al-Rabiaa says the wallet is low', 'تُنبَّه الإدارة عندما تقول الرابعة إن المحفظة منخفضة');

  // The two wallets: the amount HQ types, and ours at Al-Rabiaa. HQ chooses the one that counts.
  String get whichWallet => p('The wallet that counts', 'المحفظة المعتمدة');
  String walletName(bool typed) =>
      typed ? p('The amount HQ types', 'المبلغ الذي تكتبه الإدارة') : p('Al-Rabiaa\'s wallet', 'محفظة الرابعة');
  String get theirsNone => p('Al-Rabiaa gives no amount for our account', 'لا تعطي الرابعة رصيداً لحسابنا');
  String get theirsOpen =>
      p('It has no limit, so it does not say how much can be sold', 'لا حد لها، فلا تقول كم يمكن البيع منها');
  String get add => p('Add', 'إضافة');
  String get takeOff => p('Take off', 'خصم');
  String get addTitle => p('Add to the amount', 'إضافة إلى المبلغ');
  String get addHelp => p(
      'How much HQ can buy from Al-Rabiaa: what you paid them, or agreed with them. It is added to what is left.',
      'كم يمكن للإدارة أن تشتري من الرابعة: ما دفعته لها، أو ما اتفقتم عليه. يُضاف إلى المتبقي.');
  String get takeOffTitle => p('Take off the amount', 'خصم من المبلغ');
  String takeOffHelp(String v) => p('To correct a figure, or when Al-Rabiaa gave money back. Up to $v.',
      'لتصحيح رقم، أو إذا أعادت الرابعة مبلغاً. حتى $v.');
  String added(String v) => p('$v added', 'أُضيف $v');
  String tookOff(String v) => p('$v taken off', 'خُصم $v');
  String useTitle(bool typed) => typed
      ? p('Go by the amount HQ types?', 'اعتماد مبلغ الإدارة؟')
      : p('Go by Al-Rabiaa\'s wallet?', 'اعتماد محفظة الرابعة؟');
  String useBody(String worth) => p(
      'HQ\'s inventory becomes $worth. The other amount stays as it is, and you can return to it at any time.',
      'يصبح مخزون الإدارة $worth. يبقى المبلغ الآخر كما هو، ويمكنك الرجوع إليه في أي وقت.');
  String useShort(String held, String missing) => p(
      'The main agents hold $held, which is $missing more than that. Top it up, or take some back.',
      'لدى الوكلاء الرئيسيين $held، أي أكثر من ذلك بـ $missing. عبّئها، أو استرجع بعض المبالغ.');
  String get useIt => p('Use it', 'اعتماد');

  // Connection
  String get connection => p('Connection', 'الاتصال');
  String get connected => p('Connected', 'متصل');
  String get disconnected => p('Disconnected', 'مفصول');
  String get testSupplier => p('Test supplier', 'مورّد تجريبي');
  String get answering => p('Al-Rabiaa is answering', 'الرابعة تجيب');
  String notAnswering(String since) => p('Al-Rabiaa has not answered since $since', 'الرابعة لا تجيب منذ $since');
  String get notAnsweringHelp =>
      p('Sales of these cards are refused, and nothing is charged.', 'يُرفض بيع هذه البطاقات، ولا يُخصم أي مبلغ.');
  String get neverAsked => p('Not asked yet', 'لم تُسأل بعد');
  String asked(String when, int? ms) => p('Last asked at $when${ms == null ? '' : ', answered in $ms ms'}',
      'آخر سؤال في $when${ms == null ? '' : '، والجواب خلال $ms ملّي ثانية'}');
  String get noKey => p('The server has no API key for Al-Rabiaa.', 'لا يوجد مفتاح ربط مع الرابعة على الخادم.');
  String key(String prefix) => p('Our key: $prefix…', 'مفتاحنا: $prefix…');
  String get test => p('Test the connection', 'اختبار الاتصال');
  String get testOk => p('Al-Rabiaa answered', 'أجابت الرابعة');
  String get testFailed => p('Al-Rabiaa did not answer', 'لم تجب الرابعة');
  String get connect => p('Connect', 'اتصال');
  String get disconnect => p('Disconnect', 'فصل');
  String get connectTitle => p('Connect to Al-Rabiaa?', 'الاتصال بالرابعة؟');
  String get connectBody => p('Shops see its cards again, with the same companies, prices and amounts.',
      'تعود بطاقاتها إلى المتاجر، بنفس الشركات والأسعار والمبالغ.');
  String get disconnectTitle => p('Disconnect from Al-Rabiaa?', 'فصل الاتصال بالرابعة؟');
  String get disconnectBody => p(
      'Its cards disappear from the shops at once. Amounts, prices and reports stay, and you can connect again at any time.',
      'تختفي بطاقاتها من المتاجر فوراً. تبقى المبالغ والأسعار والتقارير، ويمكنك الاتصال من جديد في أي وقت.');
  String disconnectedBy(String who, String when) =>
      p('Disconnected by $who at $when. Shops do not see these cards.', 'فصله $who في $when. لا ترى المتاجر هذه البطاقات.');
  String get disconnectedHelp => p('Shops do not see these cards.', 'لا ترى المتاجر هذه البطاقات.');

  // How selling goes
  String get cardsOnSale => p('Cards on sale', 'بطاقات معروضة');
  String get soldLastDay => p('Sold in 24 hours', 'مباعة في 24 ساعة');
  String get failedLastDay => p('Failed in 24 hours', 'فاشلة في 24 ساعة');
  String lastFailure(String when, String? why) {
    final said = why == null ? '' : ': ${ended(why)}';
    return p('Last failure at $when$said', 'آخر فشل في $when$said');
  }

  /// Why a sale ended as it did. The server keeps it in English; what HQ typed with it («… — text») and Al-Rabiaa's own
  /// words stay as they are.
  String ended(String text) {
    const notSold = 'Not sold by the supplier: ';
    if (text.startsWith(notSold)) {
      final why = text.substring(notSold.length);
      return p('Al-Rabiaa did not sell it: $why', 'لم تبعها الرابعة: $why');
    }
    final cut = text.indexOf(' — ');
    final head = cut < 0 ? text : text.substring(0, cut);
    return switch (head) {
          'Code entered by HQ' => p(head, 'أدخلت الإدارة الكود'),
          'Refunded by HQ' => p(head, 'أعادت الإدارة المبلغ'),
          'Not charged by the supplier' => p('Al-Rabiaa did not charge us for it', 'لم تحتسبها الرابعة علينا'),
          'Never sent to the supplier' => p('It never reached Al-Rabiaa', 'لم تصل إلى الرابعة'),
          'Nojoom charged the card; the code never reached us' =>
            p('Al-Rabiaa charged us; the code never arrived', 'احتسبتها الرابعة علينا ولم يصل الكود'),
          _ => head,
        } +
        (cut < 0 ? '' : text.substring(cut));
  }
  String losing(int n) => p(n == 1 ? '1 price loses money' : '$n prices lose money', 'أسعار خاسرة: $n');
  String get seePrices => p('See the prices', 'عرض الأسعار');

  // On HQ's home page
  String get homeTile => p('Al-Rabiaa', 'رصيد الرابعة');
  String get homeNow => p('balance now', 'الآن');
  String get homeUnread => p('Not answering', 'لا تجيب');
  String get homeGone => p('No amount given', 'لا تعطي رصيداً');
  String get homeEmpty => p('The wallet for Al-Rabiaa\'s cards is empty', 'محفظة بطاقات الرابعة فارغة');
  String get homeEmptyHelp => p('They do not sell until it is topped up', 'لا تُباع حتى تُعبّأ');
  String homeLow(String v) => p('The wallet for Al-Rabiaa\'s cards is low: $v', 'محفظة بطاقات الرابعة منخفضة: $v');
  String get homeLowHelp => p('Top it up before it runs out', 'عبّئها قبل أن تنفد');
  String homeNeedsHq(int n) => p(n == 1 ? '1 Al-Rabiaa sale needs you' : '$n Al-Rabiaa sales need you', 'مبيعات من الرابعة تحتاج قرارك: $n');
  String get homeNeedsHqHelp => p('Al-Rabiaa charged us, but the code never arrived', 'احتسبتها الرابعة علينا ولم يصل الكود');
  String homeLosing(int n) => p(n == 1 ? '1 Al-Rabiaa price loses money' : '$n Al-Rabiaa prices lose money', 'أسعار خاسرة على بطاقات الرابعة: $n');

  // Main agents
  String get agentsHelp => p(
      'Give a main agent an amount of the wallet, the way you upload cards to it. Its shops sell until it runs out.',
      'امنح الوكيل الرئيسي مبلغاً من المحفظة كما ترفع له البطاقات. تبيع متاجره حتى ينفد.');
  String get noMainAgents => p('No main agents yet.', 'لا يوجد وكلاء رئيسيون بعد.');
  String get searchAgent => p('Search for an agent', 'ابحث عن وكيل');
  String get noMatch => p('No agent by this name.', 'لا يوجد وكيل بهذا الاسم.');
  String get left => p('Left', 'المتبقي');
  String get givenTotal => p('Given', 'الممنوح');
  String get used => p('Used by sales', 'استهلكته المبيعات');
  String get handDown => p('Balance it can still hand down', 'رصيد يمكنه توزيعه');
  String get give => p('Give', 'منح');
  String get takeBack => p('Take back', 'استرجاع');
  String get report => p('Report', 'التقرير');
  String get prices => p('Prices', 'الأسعار');
  String giveTo(String name) => p('Give to $name', 'منح إلى $name');
  String giveHelp(String v) => p(
      'Up to $v. It becomes the agent\'s Al-Rabiaa inventory and adds the same to the balance it can hand down.',
      'حتى $v. يصبح مخزون الوكيل من الرابعة، ويزيد الرصيد الذي يمكنه توزيعه بالمقدار نفسه.');
  String takeBackFrom(String name) => p('Take back from $name', 'استرجاع من $name');
  String takeBackHelp(String v) => p('Unused: $v. The balance it can hand down falls by the same.',
      'غير المستعمل: $v. ينقص الرصيد الذي يمكنه توزيعه بالمقدار نفسه.');
  String given(String v, String name) => p('$v given to $name', 'مُنح $name مبلغ $v');
  String takenBack(String v, String name) => p('$v taken back from $name', 'استُرجع $v من $name');
  String get whole => p('Sells from the whole wallet', 'يبيع من المحفظة كلها');
  String get wholeHelp => p('No amount to give: its shops sell as long as the wallet covers the card.',
      'لا حاجة إلى منح مبلغ: تبيع متاجره ما دامت المحفظة تغطي البطاقة.');
  String wholeOnTitle(String name) => p('Let $name sell from the whole wallet?', 'السماح لـ $name بالبيع من المحفظة كلها؟');
  String wholeOffTitle(String name) => p('Limit $name to the amount you give?', 'حصر $name بالمبلغ الذي تمنحه؟');
  String get wholeOffBody => p('Its shops sell only what is left of its amount.', 'تبيع متاجره ما تبقّى من مبلغه فقط.');
  String get turnOn => p('Turn on', 'تفعيل');
  String get turnOff => p('Turn off', 'إيقاف');

  // Moves
  String get moves => p('Moves', 'الحركات');
  String get noMoves => p('No moves in this period.', 'لا توجد حركات في هذه الفترة.');
  String leftAfter(String v) => p('Left after it: $v', 'المتبقي بعدها: $v');

  /// A line of the moves: with the main agent's name ([named]), or — [mine] — as that agent reads it.
  String move(NojoomMove m, {bool named = false, bool mine = false}) {
    final who = !named || (m.agentName ?? '').isEmpty ? '' : ' · ${m.agentName}';
    return switch (m.type) {
      'GIVE' => mine ? p('Given by HQ', 'منحة من الإدارة') : p('Given$who', 'منح$who'),
      'TAKE_BACK' => mine ? p('Taken back by HQ', 'استرجعته الإدارة') : p('Taken back$who', 'استرجاع$who'),
      'WHOLE_ON' => p('Sells from the whole wallet$who', 'يبيع من المحفظة كلها$who'),
      'WHOLE_OFF' => p('Sells only its amount$who', 'يبيع من مبلغه فقط$who'),
      'WALLET_ADD' => p('Added to HQ\'s amount', 'إضافة إلى مبلغ الإدارة'),
      'WALLET_OFF' => p('Taken off HQ\'s amount', 'خصم من مبلغ الإدارة'),
      'USE_TYPED' || 'USE_SUPPLIER' => '$whichWallet: ${walletName(m.type == 'USE_TYPED')}',
      _ => m.type,
    };
  }

  // Companies and cards
  String get companiesHelp => p(
      'Al-Rabiaa can carry several companies. A new one stays closed until you open it, for every main agent or for some.',
      'قد تضم الرابعة عدة شركات. تبقى الشركة الجديدة مغلقة حتى تفتحها، لكل الوكلاء الرئيسيين أو لبعضهم.');
  String get noCompanies => p('Nothing read from Al-Rabiaa yet. Press «Check now».', 'لم يُقرأ شيء من الرابعة بعد. اضغط «تحديث الآن».');
  String lastSync(String when) => p('Read from Al-Rabiaa at $when', 'قُرئت من الرابعة في $when');
  String get everyQuarter => p('It is read again every 15 minutes.', 'تُقرأ من جديد كل 15 دقيقة.');
  String get syncNow => p('Check now', 'تحديث الآن');
  String synced(int n) => p('Al-Rabiaa answered: $n offers', 'أجابت الرابعة: $n عرض');
  String get noCompanyName => p('Cards with no company name', 'بطاقات بلا اسم شركة');
  String inApi(String name) => p('Al-Rabiaa calls it: $name', 'اسمها لدى الرابعة: $name');
  String get byHand => p('Set by HQ', 'حددتها الإدارة');
  String get closed => p('Closed', 'مغلقة');
  String get openToAll => p('Open to every main agent', 'مفتوحة لكل الوكلاء الرئيسيين');
  String openToSome(int n) => p(n == 1 ? 'Open to 1 main agent' : 'Open to $n main agents', 'مفتوحة لـ $n من الوكلاء الرئيسيين');
  String get open => p('Open', 'فتح');
  String get change => p('Change', 'تغيير');
  String get close => p('Close', 'إغلاق');
  String openTitle(String name) => p('Open $name', 'فتح $name');
  String closeTitle(String name) => p('Close $name?', 'إغلاق $name؟');
  String get closeBody => p('Its cards disappear from the shops at once. Prices and reports stay.',
      'تختفي بطاقاتها من المتاجر فوراً. تبقى الأسعار والتقارير.');
  String get shownUnder => p('Shops see its cards under', 'ترى المتاجر بطاقاتها تحت');
  String get newCompany => p('A new company', 'شركة جديدة');
  String get newCompanyName => p('Name of the new company', 'اسم الشركة الجديدة');
  String get whoSells => p('Who sells them', 'من يبيعها');
  String get everyMainAgent => p('Every main agent', 'كل الوكلاء الرئيسيين');
  String get someMainAgents => p('Only these', 'هؤلاء فقط');
  String get onlyInTheirGovernorates => p('A main agent\'s shops see a card only where Al-Rabiaa sells it.',
      'ترى متاجر الوكيل البطاقة فقط حيث تبيعها الرابعة.');

  /// The last line HQ reads before it opens a company.
  String get openNote => onlyInTheirGovernorates;
  String get onSale => p('On sale', 'معروضة للبيع');
  String get companyClosed => p('Company closed', 'الشركة مغلقة');
  String get noGovernorate => p('Not sold in any governorate.', 'لا تُباع في أي محافظة.');
  String get governorate => p('Governorate', 'المحافظة');
  String get publicPrice => p('Public', 'العام');
  String get publicPriceColumn => p('Public price', 'السعر العام');
  String get ourCost => p('Our cost', 'كلفتنا');
  String get stock => p('Stock', 'التوفر');
  String get inStock => p('In stock', 'متوفرة');
  String get soldOut => p('Sold out', 'نفدت');
  String get options => p('Options', 'خيارات');
  String get showCard => p('Put on sale', 'عرض للبيع');
  String get hideCard => p('Hide from the shops', 'إخفاء عن المتاجر');
  String hideBody(String name) => p('Shops stop seeing «$name».', 'لن ترى المتاجر «$name».');
  String showBody(String name) => p('Shops see «$name» wherever its company is open.', 'ترى المتاجر «$name» حيث شركتها مفتوحة.');
  String get noCompanyYet => p('Cards waiting for a company', 'بطاقات تنتظر شركة');
  String get noCompanyYetHelp => p('Shops do not see them until they have one.', 'لا تراها المتاجر حتى تُحدَّد لها شركة.');
  String get moveCard => p('Move to another company', 'نقل إلى شركة أخرى');
  String moveCardHelp(String name) => p('«$name» is opened and closed with the company you choose.',
      'تُفتح «$name» وتُغلق مع الشركة التي تختارها.');
  String get moveIt => p('Move', 'نقل');
  String get stockFirst => p('Sell uploaded cards first', 'بيع البطاقات المرفوعة أولاً');
  String get stockFirstHelp => p('Shops sell the uploaded card until it runs out, then this one is bought from Al-Rabiaa.',
      'تبيع المتاجر البطاقة المرفوعة حتى تنفد، ثم تُشترى هذه من الرابعة.');
  String get searchCard => p('Search for a card', 'ابحث عن بطاقة');
  String get none => p('None', 'لا شيء');
  String sellsFirst(String name) => p('Sells first: $name (uploaded)', 'تُباع أولاً: $name (مرفوعة)');
  String stopIn(String gov) => p('Stop selling in: $gov', 'إيقاف البيع في: $gov');
  String get stop => p('Stop selling', 'إيقاف البيع');
  String stopConfirm(String card, String gov) => p(
      'Shops stop seeing «$card» in: $gov. You can put it back later from «$unfiled».',
      'لن ترى المتاجر «$card» في: $gov. يمكنك إعادتها لاحقاً من «$unfiled».');
  String stopped(String card, String gov) => p('«$card» is no longer sold in: $gov', 'توقف بيع «$card» في: $gov');
  String get unfiled => p('Not sold in our shops', 'لا تُباع في متاجرنا');
  String get unfiledHelp => p('Al-Rabiaa has these too, but our shops do not see them.', 'لدى الرابعة هذه أيضاً، لكن متاجرنا لا تراها.');
  String get noCardToSellAs => p(
      'To sell one of these, first set a card to «bought from Al-Rabiaa» in the catalog.',
      'لبيع أي منها، اضبط أولاً بطاقة على «تُشترى من الرابعة» في الكتالوج.');
  String get sellIt => p('Sell in our shops', 'بيعها في متاجرنا');
  String get sellAs => p('Sell it as this card', 'تُباع كهذه البطاقة');
  String get sellWhere => p('In this governorate', 'في هذه المحافظة');
  String sold(String card, String gov) => p('«$card» is now sold in: $gov', '«$card» تُباع الآن في: $gov');
  String soldLater(String card, String gov) => p('Saved. Shops see it in: $gov once «$card» is on sale.',
      'تم الحفظ. تراها المتاجر في: $gov عندما تُعرض «$card» للبيع.');
  String showAll(int n) => p('Show all ($n)', 'عرض الكل ($n)');

  /// Why our shops do not sell an offer of Al-Rabiaa's.
  String notSoldBecause(NojoomUnfiled u) => u.hqTookOff
      ? p('Taken off by HQ', 'أزالتها الإدارة')
      : u.isReceiver
          ? p('Receiver — not a card', 'جهاز استقبال — ليست بطاقة')
          : u.isPremium
              ? p('BeIN — added by hand', 'BeIN — تُضاف يدوياً')
              : p('Governorate not recognised', 'محافظة غير معروفة');

  // Prices
  String get onlyHq => p('Only HQ sets these prices. A price left empty follows the one above it.',
      'الإدارة وحدها تحدد هذه الأسعار. السعر الفارغ يتبع السعر الأعلى منه.');
  String get price => p('Price', 'السعر');
  String get forEveryone => p('Prices for everyone', 'الأسعار للجميع');
  String get forEveryoneHelp => p('They hold for every agent without a price of its own.', 'تسري على كل وكيل ليس له سعر خاص.');
  String get publicPrices => p('Al-Rabiaa\'s public prices', 'أسعار الرابعة العامة');
  String get own => p('Own price', 'سعر خاص');
  String get follows => p('Follows', 'يتبع');
  String get agentPrices => p('Agents\' prices', 'أسعار الوكلاء');
  String get agentPricesHelp => p(
      'Open an agent to give it a price. Everyone under it follows, except a sub-agent with a price of its own.',
      'افتح وكيلاً لتحدد له سعراً. يتبعه كل من تحته، إلا وكيلاً فرعياً له سعر خاص.');
  String get noAgents => p('No agents yet.', 'لا يوجد وكلاء بعد.');
  String get followsEveryone => p('Follows the prices for everyone', 'يتبع الأسعار للجميع');
  String followsOf(String name) => p('Follows $name', 'يتبع $name');
  String subAgents(int n) => p('Sub-agents ($n)', 'الوكلاء الفرعيون ($n)');
  String get byGovernorate => p('By governorate', 'حسب المحافظة');
  String get perGovernorate => p('A different price per governorate', 'سعر مختلف لكل محافظة');
  String get notPriced => p('No price', 'بلا سعر');

  /// Under an empty price that follows nothing.
  String get noPriceHint => follows;
  String get editorHelpHq => p(
      'What the shops pay in each governorate. The same comes off the main agent\'s amount. Empty = Al-Rabiaa\'s public price.',
      'ما يدفعه المتجر في كل محافظة، وهو نفسه ما يُخصم من مبلغ الوكيل الرئيسي. الحقل الفارغ = سعر الرابعة العام.');
  String get editorHelpMain => p(
      'What this main agent\'s shops pay. The same comes off its amount. Empty = the prices for everyone.',
      'ما تدفعه متاجر هذا الوكيل، وهو نفسه ما يُخصم من مبلغه. الحقل الفارغ = الأسعار للجميع.');
  String get editorHelpSub => p(
      'What this sub-agent\'s shops pay. The same comes off its main agent\'s amount. Empty = its main agent\'s price.',
      'ما تدفعه متاجر هذا الوكيل الفرعي، وهو نفسه ما يُخصم من مبلغ وكيله الرئيسي. الحقل الفارغ = سعر وكيله الرئيسي.');
  String get followAll => p('Follow the level above', 'اتباع المستوى الأعلى');
  String get followPublic => p('Follow the public prices', 'اتباع الأسعار العامة');
  String get followConfirmTitle => p('Drop every own price?', 'حذف كل الأسعار الخاصة؟');
  String get followConfirmBody => p('Every card goes back to following the level above.',
      'تعود كل البطاقات إلى اتباع المستوى الأعلى.');
  String get hasOwn => p('Has its own prices', 'له أسعار خاصة');
  String get followsAbove => p('Follows the level above on every card', 'يتبع المستوى الأعلى في كل البطاقات');
  String get belowCost => p('HQ loses here', 'الإدارة تخسر هنا');
  String get abovePublic => p('Above the public price', 'أعلى من السعر العام');
  String savedLosing(int n) => p('Saved, but $n of the prices lose money. They are marked in red.',
      'حُفظت، لكن $n من الأسعار خاسرة. وهي معلّمة بالأحمر.');
  String get pricesSaved => p('Prices saved', 'تم حفظ الأسعار');
  String get noChanges => p('Nothing changed', 'لا توجد تغييرات');
  String get notOnSale => p('Not on sale', 'غير معروضة');
  String get noCards => p('No Al-Rabiaa cards yet.', 'لا توجد بطاقات للرابعة بعد.');
  String get lossesTitle => p('Prices that lose money', 'أسعار خاسرة');
  String loss(NojoomLoss l, String price, String cost) =>
      p('${lossWho(l)}: price $price, our cost $cost', '${lossWho(l)}: السعر $price، وكلفتنا $cost');
  String lossWho(NojoomLoss l) => (l.entityName ?? '').isEmpty ? p('Everyone', 'الجميع') : l.entityName!;

  // Accounts
  String get cardsSold => p('Cards sold', 'البطاقات المباعة');
  String get paidByShops => p('Paid by the shops', 'دفعته المتاجر');
  String get paidToVendor => p('Paid to Al-Rabiaa', 'دُفع للرابعة');
  String get difference => p('Difference', 'الفرق');
  String get differenceHelp => p(
      'What the shops paid, less what was paid to Al-Rabiaa. HQ settles it with the main agent outside the system.',
      'ما دفعته المتاجر ناقص ما دُفع للرابعة. تسوّيه الإدارة مع الوكيل الرئيسي خارج النظام.');

  /// «5 cards × 3,000 = 15,000».
  String times(int cards, String each, String total) => '${cardsN(cards)} × $each = $total';
  String get inDoubt => p('Waiting for Al-Rabiaa', 'بانتظار الرابعة');
  String get needsReview => p('Need HQ', 'تحتاج الإدارة');
  String get refunded => p('Refunded', 'مُرجعة');
  String get byCard => p('By card', 'حسب البطاقة');
  String get byAccount => p('By account', 'حسب الحساب');
  String get byMainAgent => p('By main agent', 'حسب الوكيل الرئيسي');
  String get noSales => p('No sales in this period.', 'لا توجد مبيعات في هذه الفترة.');

  // A main agent's own page
  String get mineSubtitle => p('HQ gives you an amount of these cards and sets every price',
      'تمنحك الإدارة مبلغاً من هذه البطاقات وتحدد كل الأسعار');
  String get mineLeft => p('Left for your shops to sell', 'المتبقي لتبيعه متاجرك');
  String get mineWhole => p('Your shops sell from HQ\'s whole wallet', 'تبيع متاجرك من محفظة الإدارة كلها');
  String get mineHelp => p(
      'Each sale takes the card\'s price off this amount. The shop pays the same price from its normal balance.',
      'كل بيع يخصم سعر البطاقة من هذا المبلغ. ويدفع المتجر السعر نفسه من رصيده العادي.');
  String get minePrices => p('Prices', 'الأسعار');
  String get notOpened => p('HQ has not opened any of these cards for you yet.', 'لم تفتح لك الإدارة أياً من هذه البطاقات بعد.');
}
