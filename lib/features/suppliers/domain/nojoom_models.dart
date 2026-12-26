/// Wire models for Al-Rabiaa's cards (`/api/nojoom/**`, PROD-133 — the owner's model of 25 and 26 Dec 2026): HQ's
/// wallet is its inventory of these cards, HQ gives main agents amounts of it, a shop pays from its normal balance, and
/// only HQ sets the prices. Hand-written like the rest of the app; amounts are numbers on these endpoints.
library;

double _d(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
double? _dn(Object? v) => v == null ? null : (v is num ? v.toDouble() : double.tryParse('$v'));
int _i(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
DateTime? _t(Object? v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();
Map<String, dynamic> _m(Object? v) => ((v as Map?) ?? const {}).cast<String, dynamic>();
List<String> _s(Object? v) => ((v as List?) ?? const []).map((e) => '$e').toList();
List<T> _l<T>(Object? v, T Function(Map<String, dynamic>) f) =>
    ((v as List?) ?? const []).map((e) => f((e as Map).cast<String, dynamic>())).toList();

// ── Amounts ─────────────────────────────────────────────────────────────────

/// HQ's wallet: its inventory of these cards. Our account at Al-Rabiaa may give no amount, so HQ types what it has
/// there; where they do give one, HQ may go by that instead. Only HQ ever changes which one counts.
class NojoomHq {
  /// HQ goes by the amount it types; false = by our wallet at Al-Rabiaa.
  final bool typed;

  /// What is left of the amount HQ typed, whether it goes by it or not.
  final double typedLeft;

  /// Our wallet at Al-Rabiaa: limited | open; null = they give no amount for our account.
  final String? walletType;
  final double? walletBalance;

  /// When Al-Rabiaa last answered about it; null = never.
  final DateTime? walletReadAt;

  /// HQ goes by Al-Rabiaa's wallet and what is left in it is not known: nothing can be given meanwhile.
  final bool walletUnreadable;

  /// What the wallet HQ goes by can still pay for.
  final double worth;

  /// Given to main agents and not sold yet.
  final double withAgents;

  /// What HQ may still give. Below zero when the wallet has less in it than the main agents hold.
  final double canGive;

  const NojoomHq({
    this.typed = true,
    this.typedLeft = 0,
    this.walletType,
    this.walletBalance,
    this.walletReadAt,
    this.walletUnreadable = false,
    this.worth = 0,
    this.withAgents = 0,
    this.canGive = 0,
  });

  /// Al-Rabiaa's wallet says how much can be sold, so HQ can go by it. An `open` one never refuses (below zero it is
  /// what we owe), so it would be no limit at all.
  bool get isLimited => walletType == 'limited';

  /// HQ goes by Al-Rabiaa's wallet and they stopped giving its amount. [walletUnreadable] without this = no answer.
  bool get walletGone => !typed && walletUnreadable && !isLimited;

  /// Nothing left: no card can be bought and nothing given until it is topped up.
  bool get isEmpty => !walletUnreadable && worth <= 0;

  factory NojoomHq.fromJson(Map<String, dynamic> j) => NojoomHq(
        typed: j['typed'] != false,
        typedLeft: _d(j['typedLeft']),
        walletType: j['walletType'] as String?,
        walletBalance: _dn(j['walletBalance']),
        walletReadAt: _t(j['walletReadAt']),
        walletUnreadable: j['walletUnreadable'] == true,
        worth: _d(j['worth']),
        withAgents: _d(j['withAgents']),
        canGive: _d(j['canGive']),
      );
}

/// A main agent's part of HQ's wallet: given − used = [left], what its shops can still sell. With [wholeWallet] they
/// sell from the whole wallet and no amount stops them.
class NojoomAmount {
  final String entityId;
  final double given;
  final double used;
  final double left;
  final bool wholeWallet;

  const NojoomAmount({this.entityId = '', this.given = 0, this.used = 0, this.left = 0, this.wholeWallet = false});

  factory NojoomAmount.fromJson(Map<String, dynamic> j) => NojoomAmount(
        entityId: j['entityId'] as String? ?? '',
        given: _d(j['given']),
        used: _d(j['used']),
        left: _d(j['left']),
        wholeWallet: j['wholeWallet'] == true,
      );
}

/// Whether these cards are switched on, and the caller's part: [hq] for HQ, [agent] for a main agent, neither for the
/// accounts below it (they pay from their normal balance).
class NojoomMe {
  final bool enabled;
  final String type;
  final NojoomHq? hq;
  final NojoomAmount? agent;

  const NojoomMe({this.enabled = false, this.type = '', this.hq, this.agent});

  factory NojoomMe.fromJson(Map<String, dynamic> j) => NojoomMe(
        enabled: j['enabled'] == true,
        type: j['type'] as String? ?? '',
        hq: j['hq'] is Map ? NojoomHq.fromJson(_m(j['hq'])) : null,
        agent: j['agent'] is Map ? NojoomAmount.fromJson(_m(j['agent'])) : null,
      );
}

/// A main agent on HQ's list. [handDown] = the normal balance it can still give its accounts.
class NojoomAgent {
  final String entityId;
  final String name;
  final List<String> governorates;
  final NojoomAmount amount;
  final double handDown;

  const NojoomAgent({
    required this.entityId,
    this.name = '',
    this.governorates = const [],
    this.amount = const NojoomAmount(),
    this.handDown = 0,
  });

  String get title => name.isEmpty ? entityId : name;

  NojoomAgent withAmount(NojoomAmount a) =>
      NojoomAgent(entityId: entityId, name: name, governorates: governorates, amount: a, handDown: handDown);

  factory NojoomAgent.fromJson(Map<String, dynamic> j) => NojoomAgent(
        entityId: j['entityId'] as String? ?? '',
        name: j['name'] as String? ?? '',
        governorates: _s(j['governorates']),
        amount: NojoomAmount.fromJson(_m(j['amount'])),
        handDown: _d(j['handDown']),
      );
}

/// What HQ did with its wallet. [type] GIVE | TAKE_BACK | WHOLE_ON | WHOLE_OFF: with [agentName]'s amount, of which
/// [leftAfter] was left. WALLET_ADD | WALLET_OFF (the amount HQ types) | USE_TYPED | USE_SUPPLIER (which wallet counts):
/// with the wallet itself, in which [leftAfter] was left.
class NojoomMove {
  final String id;
  final String type;
  final String? agentId;
  final String? agentName;
  final double? amount;
  final double? leftAfter;
  final String? byPhone;
  final DateTime? at;

  const NojoomMove({
    this.id = '',
    this.type = '',
    this.agentId,
    this.agentName,
    this.amount,
    this.leftAfter,
    this.byPhone,
    this.at,
  });

  factory NojoomMove.fromJson(Map<String, dynamic> j) => NojoomMove(
        id: j['id'] as String? ?? '',
        type: j['type'] as String? ?? '',
        agentId: j['agentId'] as String?,
        agentName: j['agentName'] as String?,
        amount: _dn(j['amount']),
        leftAfter: _dn(j['leftAfter']),
        byPhone: j['byPhone'] as String?,
        at: _t(j['at']),
      );
}

// ── Prices ──────────────────────────────────────────────────────────────────

/// Which of a card's two prices: what a main agent pays HQ, or what the shops pay.
enum NojoomSide {
  cost('COST'),
  price('PRICE');

  final String wire;
  const NojoomSide(this.wire);
}

/// One of a card's two prices for one account in one governorate. [own] = its number for this governorate alone (it
/// wins); [ownAll] = its number for every governorate; with neither it follows [inherited], the number of the agent
/// named [from] — or, with no name, HQ's number for everyone, else the public price.
class NojoomPriceSide {
  final double? own;
  final double? ownAll;
  final double? inherited;
  final String? from;

  /// What is paid today.
  final double? now;

  const NojoomPriceSide({this.own, this.ownAll, this.inherited, this.from, this.now});

  factory NojoomPriceSide.fromJson(Map<String, dynamic> j) => NojoomPriceSide(
        own: _dn(j['own']),
        ownAll: _dn(j['ownAll']),
        inherited: _dn(j['inherited']),
        from: j['from'] as String?,
        now: _dn(j['now']),
      );
}

/// One card in one governorate on an account's price page.
class NojoomPriceRow {
  final String sku;
  final String name;
  final String? company;
  final String? governorate;
  final double? publicPrice;

  /// Al-Rabiaa's price to HQ. Only HQ ever reads this page.
  final double? vendorPrice;
  final NojoomPriceSide cost;
  final NojoomPriceSide price;
  final bool costBelowVendor;
  final bool priceBelowCost;
  final bool published;
  final bool inStock;

  const NojoomPriceRow({
    required this.sku,
    this.name = '',
    this.company,
    this.governorate,
    this.publicPrice,
    this.vendorPrice,
    this.cost = const NojoomPriceSide(),
    this.price = const NojoomPriceSide(),
    this.costBelowVendor = false,
    this.priceBelowCost = false,
    this.published = true,
    this.inStock = false,
  });

  NojoomPriceSide side(NojoomSide s) => s == NojoomSide.cost ? cost : price;

  factory NojoomPriceRow.fromJson(Map<String, dynamic> j) => NojoomPriceRow(
        sku: j['sku'] as String? ?? '',
        name: j['name'] as String? ?? '',
        company: j['company'] as String?,
        governorate: j['governorate'] as String?,
        publicPrice: _dn(j['publicPrice']),
        vendorPrice: _dn(j['vendorPrice']),
        cost: NojoomPriceSide.fromJson(_m(j['cost'])),
        price: NojoomPriceSide.fromJson(_m(j['price'])),
        costBelowVendor: j['costBelowVendor'] == true,
        priceBelowCost: j['priceBelowCost'] == true,
        published: j['published'] != false,
        inStock: j['inStock'] == true,
      );
}

class NojoomPricePage {
  final String entityId;
  final String entityType;
  final String name;

  /// No number of its own on any card.
  final bool follows;
  final List<NojoomPriceRow> rows;

  const NojoomPricePage({
    this.entityId = '',
    this.entityType = '',
    this.name = '',
    this.follows = true,
    this.rows = const [],
  });

  /// HQ's own page: the numbers for everyone, one per governorate.
  bool get isHq => entityType == 'INTESHAR';

  /// The prices set on this page: a sub-agent pays HQ nothing, so it has only the one its shops pay.
  List<NojoomSide> get sides => entityType == 'AGENT2' ? const [NojoomSide.price] : NojoomSide.values;

  /// How many of its prices lose money now.
  int get losing => rows.where((r) => r.costBelowVendor || r.priceBelowCost).length;

  factory NojoomPricePage.fromJson(Map<String, dynamic> j) => NojoomPricePage(
        entityId: j['entityId'] as String? ?? '',
        entityType: j['entityType'] as String? ?? '',
        name: j['name'] as String? ?? '',
        follows: j['follows'] != false,
        rows: _l(j['rows'], NojoomPriceRow.fromJson),
      );
}

/// The prices HQ gave one agent for a card. [governorate] null = everywhere it sells.
class NojoomOwnPrice {
  final String sku;
  final String name;
  final String? governorate;
  final double? cost;
  final double? price;

  const NojoomOwnPrice({required this.sku, this.name = '', this.governorate, this.cost, this.price});

  factory NojoomOwnPrice.fromJson(Map<String, dynamic> j) => NojoomOwnPrice(
        sku: j['sku'] as String? ?? '',
        name: j['name'] as String? ?? '',
        governorate: j['governorate'] as String?,
        cost: _dn(j['cost']),
        price: _dn(j['price']),
      );
}

/// A main agent or sub-agent on HQ's price list. No [own] prices = it follows the level above.
class NojoomPricedAccount {
  final String entityId;
  final String name;
  final String type;
  final String? parentId;
  final List<NojoomOwnPrice> own;

  const NojoomPricedAccount({required this.entityId, this.name = '', this.type = '', this.parentId, this.own = const []});

  factory NojoomPricedAccount.fromJson(Map<String, dynamic> j) => NojoomPricedAccount(
        entityId: j['entityId'] as String? ?? '',
        name: j['name'] as String? ?? '',
        type: j['type'] as String? ?? '',
        parentId: j['parentId'] as String?,
        own: _l(j['own'], NojoomOwnPrice.fromJson),
      );
}

/// A price that loses money: [entityId] (null = everyone who follows HQ's numbers) pays [pays] for a card that costs
/// [costs].
class NojoomLoss {
  final bool hqLoses; // COST_BELOW_VENDOR: a main agent pays HQ less than HQ pays; else a main agent loses
  final String sku;
  final String name;
  final String? governorate;
  final String? entityId;
  final String? entityName;
  final double pays;
  final double costs;

  const NojoomLoss({
    this.hqLoses = false,
    this.sku = '',
    this.name = '',
    this.governorate,
    this.entityId,
    this.entityName,
    this.pays = 0,
    this.costs = 0,
  });

  factory NojoomLoss.fromJson(Map<String, dynamic> j) => NojoomLoss(
        hqLoses: j['kind'] == 'COST_BELOW_VENDOR',
        sku: j['sku'] as String? ?? '',
        name: j['name'] as String? ?? '',
        governorate: j['governorate'] as String?,
        entityId: j['entityId'] as String?,
        entityName: j['entityName'] as String?,
        pays: _d(j['pays']),
        costs: _d(j['costs']),
      );
}

/// One price HQ types; [value] null = back to following the level above. For an agent, [governorate] [everywhere] is
/// its price in every governorate it sells in.
class NojoomPriceIn {
  static const everywhere = '*';

  final String sku;
  final String? governorate;
  final NojoomSide side;
  final double? value;
  const NojoomPriceIn(this.sku, this.governorate, this.side, this.value);

  Map<String, dynamic> toJson() => {'sku': sku, 'governorate': governorate, 'side': side.wire, 'value': value};
}

/// A main agent's own view: what it pays HQ for a card, and what its shops pay.
class NojoomMyPrice {
  final String sku;
  final String name;
  final String? governorate;
  final double? cost;
  final double? price;
  final bool inStock;

  const NojoomMyPrice({required this.sku, this.name = '', this.governorate, this.cost, this.price, this.inStock = false});

  /// What the main agent earns on one card; null while a price is missing.
  double? get profit => cost == null || price == null ? null : price! - cost!;

  factory NojoomMyPrice.fromJson(Map<String, dynamic> j) => NojoomMyPrice(
        sku: j['sku'] as String? ?? '',
        name: j['name'] as String? ?? '',
        governorate: j['governorate'] as String?,
        cost: _dn(j['cost']),
        price: _dn(j['price']),
        inStock: j['inStock'] == true,
      );
}

// ── Companies and cards ─────────────────────────────────────────────────────

/// A company the API's cards come under ([key] '' = the cards it gives no company). HQ shows it under one of ours
/// ([companyId]) and opens it to every main agent, to some of them, or to none.
class NojoomCompany {
  final String key;
  final String? name;
  final bool byHand;
  final String? companyId;
  final String? companyName;
  final String? companyLogoUrl;
  final String open; // NONE | ALL | SOME
  final List<String> agentIds;
  final int cards;
  final int published;
  final DateTime? firstSeenAt;
  final DateTime? lastSeenAt;

  const NojoomCompany({
    this.key = '',
    this.name,
    this.byHand = false,
    this.companyId,
    this.companyName,
    this.companyLogoUrl,
    this.open = 'NONE',
    this.agentIds = const [],
    this.cards = 0,
    this.published = 0,
    this.firstSeenAt,
    this.lastSeenAt,
  });

  bool get isOpen => open != 'NONE';
  bool get openToAll => open == 'ALL';

  factory NojoomCompany.fromJson(Map<String, dynamic> j) => NojoomCompany(
        key: j['key'] as String? ?? '',
        name: j['name'] as String?,
        byHand: j['byHand'] == true,
        companyId: j['companyId'] as String?,
        companyName: j['companyName'] as String?,
        companyLogoUrl: j['companyLogoUrl'] as String?,
        open: j['open'] as String? ?? 'NONE',
        agentIds: _s(j['agentIds']),
        cards: _i(j['cards']),
        published: _i(j['published']),
        firstSeenAt: _t(j['firstSeenAt']),
        lastSeenAt: _t(j['lastSeenAt']),
      );
}

class NojoomCardOffer {
  final String offerId;
  final String catalogId;
  final String? governorate;
  final String? provinceName;
  final double? publicPrice;
  final double? vendorPrice;
  final bool inStock;
  final bool autoMapped;

  const NojoomCardOffer({
    required this.offerId,
    this.catalogId = '',
    this.governorate,
    this.provinceName,
    this.publicPrice,
    this.vendorPrice,
    this.inStock = false,
    this.autoMapped = false,
  });

  factory NojoomCardOffer.fromJson(Map<String, dynamic> j) => NojoomCardOffer(
        offerId: j['offerId'] as String? ?? '',
        catalogId: j['catalogId'] as String? ?? '',
        governorate: j['governorate'] as String?,
        provinceName: j['provinceName'] as String?,
        publicPrice: _dn(j['publicPrice']),
        vendorPrice: _dn(j['vendorPrice']),
        inStock: j['inStock'] == true,
        autoMapped: j['autoMapped'] == true,
      );
}

/// A card of ours that is bought from Al-Rabiaa. [published] = HQ's own switch on the card; [onSale] = shops can see
/// it now (published, and its company is open to someone). [stockSku] = our uploaded card that sells first.
class NojoomCard {
  final String sku;
  final String name;
  final String? imageUrl;

  /// The [NojoomCompany] it is opened with; null = none yet.
  final String? companyKey;
  final String? companyName;
  final bool published;
  final bool onSale;
  final String? stockSku;
  final String? stockName;
  final List<NojoomCardOffer> offers;

  const NojoomCard({
    required this.sku,
    this.name = '',
    this.imageUrl,
    this.companyKey,
    this.companyName,
    this.published = true,
    this.onSale = false,
    this.stockSku,
    this.stockName,
    this.offers = const [],
  });

  String get title => name.isEmpty ? sku : name;

  factory NojoomCard.fromJson(Map<String, dynamic> j) => NojoomCard(
        sku: j['sku'] as String? ?? '',
        name: j['name'] as String? ?? '',
        imageUrl: j['imageUrl'] as String?,
        companyKey: j['companyKey'] as String?,
        companyName: j['companyName'] as String?,
        published: j['published'] != false,
        onSale: j['onSale'] == true,
        stockSku: j['stockSku'] as String?,
        stockName: j['stockName'] as String?,
        offers: _l(j['offers'], NojoomCardOffer.fromJson),
      );
}

/// An offer of Al-Rabiaa's that our shops do not sell ([hqTookOff]: HQ took it off).
class NojoomUnfiled {
  final String offerId;
  final String title;
  final String? provinceName;

  /// Ours for [provinceName], when the server can tell.
  final String? governorate;
  final String? category;
  final String? packageType;
  final double? publicPrice;
  final double? vendorPrice;
  final bool inStock;
  final bool hqTookOff;

  const NojoomUnfiled({
    required this.offerId,
    this.title = '',
    this.provinceName,
    this.governorate,
    this.category,
    this.packageType,
    this.publicPrice,
    this.vendorPrice,
    this.inStock = false,
    this.hqTookOff = false,
  });

  /// A satellite receiver: nothing a POS could print.
  bool get isReceiver => (category ?? '').toLowerCase() == 'device';
  bool get isPremium => (packageType ?? '').toLowerCase() == 'premium';

  factory NojoomUnfiled.fromJson(Map<String, dynamic> j) => NojoomUnfiled(
        offerId: j['offerId'] as String? ?? '',
        title: (j['title'] as String? ?? '').trim(),
        provinceName: j['provinceName'] as String?,
        governorate: j['governorate'] as String?,
        category: j['category'] as String?,
        packageType: j['packageType'] as String?,
        publicPrice: _dn(j['publicPrice']),
        vendorPrice: _dn(j['vendorPrice']),
        inStock: j['inStock'] == true,
        hqTookOff: j['hqTookOff'] == true,
      );
}

class NojoomCards {
  final List<NojoomCard> cards;
  final List<NojoomUnfiled> unfiled;
  final DateTime? lastSyncedAt;

  const NojoomCards({this.cards = const [], this.unfiled = const [], this.lastSyncedAt});

  factory NojoomCards.fromJson(Map<String, dynamic> j) => NojoomCards(
        cards: _l(j['cards'], NojoomCard.fromJson),
        unfiled: _l(j['unfiled'], NojoomUnfiled.fromJson),
        lastSyncedAt: _t(j['lastSyncedAt']),
      );
}

// ── Reports ─────────────────────────────────────────────────────────────────

/// One line of a report: a card in a governorate, or (with [entityId]) an account. The three amounts of a sale:
/// [paid] by the shops, [toHq] by the main agents, [vendor] to Al-Rabiaa (HQ's report only).
class NojoomReportLine {
  final String entityId;
  final String type;
  final String sku;
  final String name;
  final String? governorate;
  final int cards;
  final double paid;
  final double toHq;
  final double? vendor;
  final double profit;

  const NojoomReportLine({
    this.entityId = '',
    this.type = '',
    this.sku = '',
    this.name = '',
    this.governorate,
    this.cards = 0,
    this.paid = 0,
    this.toHq = 0,
    this.vendor,
    this.profit = 0,
  });

  String get title => name.isNotEmpty ? name : (sku.isNotEmpty ? sku : entityId);

  factory NojoomReportLine.fromJson(Map<String, dynamic> j) => NojoomReportLine(
        entityId: j['entityId'] as String? ?? '',
        type: j['type'] as String? ?? '',
        sku: j['sku'] as String? ?? '',
        name: j['name'] as String? ?? '',
        governorate: j['governorate'] as String?,
        cards: _i(j['cards']),
        paid: _d(j['paid']),
        toHq: _d(j['toHq']),
        vendor: _dn(j['vendor']),
        profit: _d(j['profit']),
      );
}

/// HQ's report (profit = what the main agents paid − what Al-Rabiaa took) or a main agent's (profit = what its shops
/// paid − what it paid HQ). [vendor] is HQ's only.
class NojoomReport {
  final String entityId;
  final String name;
  final String type;
  final int cards;
  final double paid;
  final double toHq;
  final double? vendor;
  final double profit;
  final int inDoubt;
  final int needsReview;
  final int refunded;
  final List<NojoomReportLine> lines;
  final List<NojoomReportLine> accounts;

  const NojoomReport({
    this.entityId = '',
    this.name = '',
    this.type = '',
    this.cards = 0,
    this.paid = 0,
    this.toHq = 0,
    this.vendor,
    this.profit = 0,
    this.inDoubt = 0,
    this.needsReview = 0,
    this.refunded = 0,
    this.lines = const [],
    this.accounts = const [],
  });

  bool get isHq => type == 'INTESHAR';

  factory NojoomReport.fromJson(Map<String, dynamic> j) => NojoomReport(
        entityId: j['entityId'] as String? ?? '',
        name: j['name'] as String? ?? '',
        type: j['type'] as String? ?? '',
        cards: _i(j['cards']),
        paid: _d(j['paid']),
        toHq: _d(j['toHq']),
        vendor: _dn(j['vendor']),
        profit: _d(j['profit']),
        inDoubt: _i(j['inDoubt']),
        needsReview: _i(j['needsReview']),
        refunded: _i(j['refunded']),
        lines: _l(j['lines'], NojoomReportLine.fromJson),
        accounts: _l(j['accounts'], NojoomReportLine.fromJson),
      );
}
