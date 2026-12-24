import 'package:flutter/widgets.dart';
import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';

/// The words of the Nojoom pages (PROD-133), Arabic and English side by side like the rest of the supplier pages.
class NojoomStrings {
  final bool ar;
  const NojoomStrings(this.ar);
  factory NojoomStrings.of(BuildContext c) => NojoomStrings(Localizations.localeOf(c).languageCode == 'ar');
  String p(String en, String arT) => ar ? arT : en;

  // Page
  String get eyebrow => p('Balance', 'الرصيد');
  String get title => p('Nojoom', 'نجوم الرابعة');
  String get subtitle => p('Nojoom cards are paid from a balance of their own, handed down from the level above',
      'بطاقات نجوم تُدفع من رصيد خاص بها، يصلك من المستوى الأعلى');
  String get off => p('Nojoom cards are switched off on this system.', 'بطاقات نجوم غير مفعّلة على هذا النظام.');
  String get tabBalance => p('Balance', 'الرصيد');
  String get tabCards => p('Cards', 'البطاقات');
  String get tabPrices => p('Prices', 'الأسعار');
  String get tabReport => p('Report', 'التقرير');

  // Own balance
  String get mine => p('Your Nojoom balance', 'رصيد نجوم لديك');
  String get available => p('Available', 'المتاح');
  String get received => p('Received', 'المستلم');
  String get gaveOut => p('Given out', 'الممنوح');
  String get spent => p('Spent on sales', 'المصروف على المبيعات');
  String get canGive => p('You can give', 'يمكنك منح');
  String get ourWallet => p('Our wallet at Nojoom', 'محفظتنا لدى نجوم');
  String get ceiling => p('Ceiling', 'السقف');
  String get heldByNetwork => p('Held by the network, unspent', 'لدى الشبكة غير مصروف');
  String get networkSpent => p('Spent by the network', 'صرفته الشبكة');
  String get setCeiling => p('Set ceiling', 'تحديد السقف');
  String get ceilingHelp => p(
      'Nojoom gives us no limited wallet, so you set how much the network may hold unspent.',
      'لا تعطينا نجوم محفظة محدودة، لذا تحدد أنت كم يمكن للشبكة أن تحمل دون صرف.');
  String get walletHelp => p(
      'What you can give follows our wallet at Nojoom, less what the network still holds.',
      'ما يمكنك منحه يتبع محفظتنا لدى نجوم، مطروحاً منه ما تحمله الشبكة.');
  String get walletUnreadable => p(
      'Nojoom is not answering about our wallet — nothing can be given until it does.',
      'نجوم لا تجيب عن محفظتنا — لا يمكن منح رصيد حتى تجيب.');
  String get moves => p('Moves', 'الحركات');
  String get noMoves => p('No moves this month.', 'لا توجد حركات هذا الشهر.');
  String get storeHelp => p('Each Nojoom card you sell is paid from this balance. Ask your agent for more.',
      'كل بطاقة نجوم تبيعها تُدفع من هذا الرصيد. اطلب المزيد من وكيلك.');

  // Accounts
  String get accounts => p('Your accounts', 'حساباتك');
  String get accountsHelp => p('Give each account Nojoom balance. It goes only to your own accounts.',
      'امنح كل حساب رصيد نجوم. يذهب الرصيد إلى حساباتك المباشرة فقط.');
  String get accountsBelow => p('Accounts under it', 'الحسابات التابعة له');
  String get none => p('No sub-accounts.', 'لا توجد حسابات تابعة.');
  String get give => p('Give', 'منح');
  String get takeBack => p('Take back', 'استرجاع');
  String get report => p('Report', 'التقرير');
  String get prices => p('Prices', 'الأسعار');
  String get back => p('Back', 'رجوع');
  String get amountLabel => p('Amount', 'المبلغ');
  String get save => p('Save', 'حفظ');
  String get cancel => p('Cancel', 'إلغاء');
  String given(String name) => p('Balance given to $name', 'تم منح الرصيد إلى $name');
  String takenBack(String name) => p('Balance taken back from $name', 'تم استرجاع الرصيد من $name');
  String takeBackHelp(String name) => p('The unspent balance goes back to the account above $name.',
      'يعود الرصيد غير المصروف إلى الحساب الأعلى من $name.');

  String typeLabel(String t) => switch (t) {
        'INTESHAR' => p('HQ', 'الإدارة'),
        'AGENT1' => p('Main agent', 'وكيل رئيسي'),
        'AGENT2' => p('Sub-agent', 'وكيل فرعي'),
        'STORE' => p('Shop', 'متجر'),
        _ => t,
      };

  String move(String type, String direction, String? other) {
    final o = (other == null || other.isEmpty) ? '' : ' · $other';
    return switch ((type, direction)) {
      ('GRANT', 'OUT') => p('Given$o', 'منح$o'),
      ('GRANT', _) => p('Received$o', 'استلام$o'),
      ('TAKE_BACK', 'OUT') => p('Taken back by HQ$o', 'استرجعته الإدارة$o'),
      ('TAKE_BACK', _) => p('Came back$o', 'عاد إليك$o'),
      ('SALE', _) => p('Card sold', 'بيع بطاقة'),
      ('REFUND', _) => p('Sale refunded', 'إرجاع بيع'),
      ('CEILING', _) => p('Ceiling set', 'تحديد السقف'),
      _ => type,
    };
  }

  // Prices
  String get pricesHelpHq => p(
      'What a shop pays: its sub-agent\'s price, else its main agent\'s, else this one. Empty = Nojoom\'s public price.',
      'ما يدفعه المتجر: سعر وكيله الفرعي، وإلا سعر وكيله الرئيسي، وإلا هذا السعر. الحقل الفارغ = سعر نجوم العام.');
  String get pricesHelpAccount => p(
      'What every shop under this account pays, except under a sub-agent with its own price. Empty = follows the level above.',
      'ما يدفعه كل متجر تحت هذا الحساب، إلا من كان لوكيله الفرعي سعر خاص. الحقل الفارغ = يتبع المستوى الأعلى.');
  String get hqPriceHelp => p('Paid by every shop whose agents have no price of their own.',
      'يدفعه كل متجر ليس لوكلائه سعر خاص.');
  String get followsNojoom => p('Nojoom\'s public prices', 'أسعار نجوم العامة');
  String get edit => p('Edit', 'تعديل');
  String get agentPrices => p('Agents\' prices', 'أسعار الوكلاء');
  String get agentPricesHelp => p(
      'Open an agent and give the card a price. Everyone under it follows, except a sub-agent with its own price.',
      'افتح وكيلاً وحدد له سعر البطاقة. يتبعه كل من تحته، إلا وكيلاً فرعياً له سعر خاص.');
  String get searchAgent => p('Search for an agent', 'ابحث عن وكيل');
  String get noAgents => p('No agents yet.', 'لا يوجد وكلاء بعد.');
  String get noMatch => p('No agent by this name.', 'لا يوجد وكيل بهذا الاسم.');
  String get followsHq => p('Follows the HQ price', 'يتبع سعر الإدارة');
  String followsOf(String name) => p('Follows $name', 'يتبع $name');
  String subAgents(int n) => p('Sub-agents ($n)', 'الوكلاء الفرعيون ($n)');
  String get allGovernorates => p('Every governorate', 'كل المحافظات');
  String get byGovernorate => p('By governorate', 'حسب المحافظة');
  String get perGovernorate => p('A different price per governorate', 'سعر مختلف لكل محافظة');
  String pays(String v) => p('Pays $v', 'يدفع $v');
  String get abovePublic => p('Above the public price', 'أعلى من السعر العام');
  String get publicPrice => p('Public', 'العام');
  String get ourCost => p('Our cost', 'كلفتنا');
  String get follows => p('Follows', 'يتبع');
  String get own => p('Own price', 'سعر خاص');
  String get notPriced => p('No price yet', 'بلا سعر');
  String get followAll => p('Follow the level above', 'اتباع المستوى الأعلى');
  String get followNojoom => p('Follow Nojoom\'s public prices', 'اتباع أسعار نجوم العامة');
  String get followConfirmTitle => p('Drop every own price?', 'حذف كل الأسعار الخاصة؟');
  String get followConfirmBody => p('Every card goes back to following the level above.',
      'تعود كل البطاقات إلى اتباع المستوى الأعلى.');
  String get synced => p('Follows the level above on every card', 'يتبع المستوى الأعلى في كل البطاقات');
  String get unsynced => p('Has its own prices', 'له أسعار خاصة');
  String get belowCost => p('Below our cost', 'أقل من كلفتنا');
  String belowCostSaved(int n) => p('$n price(s) are below what Nojoom charges us — saved anyway.',
      '$n من الأسعار أقل مما تأخذه نجوم منا — حُفظت مع ذلك.');
  String get pricesSaved => p('Prices saved', 'تم حفظ الأسعار');
  String get noChanges => p('Nothing changed', 'لا توجد تغييرات');
  String get notPublishedShort => p('Not on sale', 'غير معروضة');
  String get noCards => p('No Nojoom cards yet.', 'لا توجد بطاقات نجوم بعد.');

  // Cards
  String get cardsHelp => p(
      'New Nojoom cards are added here by themselves and wait for you to put them on sale. Price, stock and picture follow Nojoom.',
      'تُضاف بطاقات نجوم الجديدة هنا تلقائياً وتنتظر أن تعرضها للبيع. السعر والتوفر والصورة تتبع نجوم.');
  String lastSync(String when) => p('Last checked with Nojoom: $when', 'آخر تحديث من نجوم: $when');
  String get syncNow => p('Check now', 'تحديث الآن');
  String synced2(int n) => p('Nojoom checked · $n offer(s)', 'تم التحديث من نجوم · $n عرض');
  String get onSale => p('On sale', 'معروضة للبيع');
  String get waiting => p('Not on sale yet', 'بانتظار العرض للبيع');
  String get addedBySync => p('Added by Nojoom', 'أضافتها نجوم');
  String get publish => p('Put on sale', 'عرض للبيع');
  String get unpublish => p('Take off sale', 'إيقاف البيع');
  String publishConfirm(String name) => p('Put «$name» on sale for every shop?', 'عرض «$name» للبيع في كل المتاجر؟');
  String unpublishConfirm(String name) => p('Take «$name» off sale? Shops stop seeing it.', 'إيقاف بيع «$name»؟ لن تراها المتاجر.');
  String get inStock => p('In stock', 'متوفرة');
  String get outOfStock => p('Out of stock at Nojoom', 'نفدت لدى نجوم');
  String get hqPrice => p('HQ price', 'سعر الإدارة');
  String get price => p('Price', 'السعر');
  String get unfiled => p('Not sold in our shops', 'لا تُباع في متاجرنا');
  String get unfiledHelp => p('Nojoom has these too. To sell one, open the Suppliers page.',
      'لدى نجوم هذه أيضاً. لبيع أي منها افتح صفحة «الموردون».');

  /// Why our shops do not sell an offer of Nojoom's.
  String notSoldBecause(NojoomUnfiled u) => u.hqTookOff
      ? p('Taken off by HQ', 'أزالتها الإدارة')
      : u.isReceiver
          ? p('Receiver — not a card', 'جهاز استقبال — ليست بطاقة')
          : u.isPremium
              ? p('BeIN — added by hand', 'BeIN — تُضاف يدوياً')
              : p('Governorate not recognised', 'محافظة غير معروفة');

  // Nojoom's catalogue (on the Suppliers page)
  String get catalogue => p('Nojoom\'s catalogue', 'كتالوج نجوم');
  String get catalogueHelp => p(
      'The cards Nojoom sells us: what each one costs us, Nojoom\'s public price, and whether Nojoom still has any. Read from Nojoom every 15 minutes.',
      'البطاقات التي تبيعها لنا نجوم: كلفة كل بطاقة علينا، وسعر نجوم العام، وهل ما زالت متوفرة لديها. تُقرأ من نجوم كل 15 دقيقة.');
  String get catalogueEmpty => p('Nothing read from Nojoom yet. Press «Check now».', 'لم يُقرأ شيء من نجوم بعد. اضغط «تحديث الآن».');
  String get governorate => p('Governorate', 'المحافظة');
  String get publicPriceColumn => p('Public price', 'السعر العام');
  String get stock => p('Stock', 'التوفر');
  String get soldOut => p('Sold out', 'نفدت');
  String get nowhere => p('Not sold in any governorate.', 'لا تُباع في أي محافظة.');
  String get options => p('Options', 'خيارات');
  String get openCards => p('Put cards on sale or take them off', 'عرض البطاقات للبيع أو إيقافها');
  String get openPrices => p('Set what shops pay', 'تحديد ما تدفعه المتاجر');
  String stopIn(String gov) => p('Stop selling in: $gov', 'إيقاف البيع في: $gov');
  String get stop => p('Stop selling', 'إيقاف البيع');
  String stopConfirm(String card, String gov) => p(
      'Shops stop seeing «$card» in: $gov. You can put it back later from «$unfiled».',
      'لن ترى المتاجر «$card» في: $gov. يمكنك إعادتها لاحقاً من «$unfiled».');
  String stopped(String card, String gov) => p('«$card» is no longer sold in: $gov', 'توقف بيع «$card» في: $gov');
  String get unfiledHere => p('Nojoom has these too, but our shops do not see them.', 'لدى نجوم هذه أيضاً، لكن متاجرنا لا تراها.');
  String get sellIt => p('Sell in our shops', 'بيعها في متاجرنا');
  String get sellAs => p('Sell it as this card', 'تُباع كهذه البطاقة');
  String get sellWhere => p('In this governorate', 'في هذه المحافظة');
  String get choose => p('Choose', 'اختر');
  String sold(String card, String gov) => p('«$card» is now sold in: $gov', '«$card» تُباع الآن في: $gov');
  String soldWaiting(String card) => p('Added to «$card». Put that card on sale so shops see it.',
      'أُضيفت إلى «$card». اعرض هذه البطاقة للبيع لتراها المتاجر.');
  String get noCardToSellAs => p(
      'To sell one of these, first set a card to «bought from Nojoom» in the catalog.',
      'لبيع أي منها، اضبط أولاً بطاقة على «تُشترى من نجوم» في الكتالوج.');
  String showAll(int n) => p('Show all ($n)', 'عرض الكل ($n)');

  // Report
  String get today => p('Today', 'اليوم');
  String get thisMonth => p('This month', 'هذا الشهر');
  String get lastMonth => p('Last month', 'الشهر الماضي');
  String get cardsSold => p('Cards sold', 'البطاقات المباعة');
  String get paid => p('Paid by shops', 'ما دفعته المتاجر');
  String get soldByYou => p('Sold by you', 'بعتها أنت');
  String get soldUnder => p('Sold under you', 'بيعت تحتك');
  String get cost => p('Paid to Nojoom', 'المدفوع لنجوم');
  String get margin => p('Margin', 'الربح');
  String get inDoubt => p('Waiting for Nojoom', 'بانتظار نجوم');
  String get needsReview => p('Need HQ review', 'تحتاج مراجعة الإدارة');
  String get refunded => p('Refunded', 'مُرجعة');
  String get byCard => p('By card', 'حسب البطاقة');
  String get byAccount => p('By account', 'حسب الحساب');
  String get balanceMoves => p('Balance in the period', 'الرصيد خلال الفترة');
  String get tookBack => p('Taken back', 'مسترجع');
  String get noSales => p('No Nojoom sales in this period.', 'لا توجد مبيعات نجوم في هذه الفترة.');
  String cardsN(int n) => p('$n card(s)', '$n بطاقة');
}
