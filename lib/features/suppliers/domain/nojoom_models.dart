/// Wire models for the Nojoom balance (`/api/nojoom/**`, PROD-133 — the money model of 22 Dec 2026): balance handed
/// down the network, HQ's room to give, HQ's Nojoom prices, the self-building card list and every account's report.
/// Hand-written like the rest of the app; amounts are numbers on these endpoints.
library;

double _d(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
double? _dn(Object? v) => v == null ? null : (v is num ? v.toDouble() : double.tryParse('$v'));
int _i(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
DateTime? _t(Object? v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();
Map<String, dynamic> _m(Object? v) => ((v as Map?) ?? const {}).cast<String, dynamic>();
List<T> _l<T>(Object? v, T Function(Map<String, dynamic>) f) =>
    ((v as List?) ?? const []).map((e) => f((e as Map).cast<String, dynamic>())).toList();

/// A non-HQ account: available = received − given out − spent.
class NojoomAccount {
  final String entityId;
  final double received;
  final double grantedOut;
  final double spent;
  final double available;

  const NojoomAccount({this.entityId = '', this.received = 0, this.grantedOut = 0, this.spent = 0, this.available = 0});

  factory NojoomAccount.fromJson(Map<String, dynamic> j) => NojoomAccount(
        entityId: j['entityId'] as String? ?? '',
        received: _d(j['received']),
        grantedOut: _d(j['grantedOut']),
        spent: _d(j['spent']),
        available: _d(j['available']),
      );
}

/// HQ: what it may still give. [mode] WALLET = our limited wallet at Nojoom is the base; CEILING = the ceiling HQ
/// typed (no limited wallet). [outstanding] = handed out and not yet spent.
class NojoomHqAccount {
  final String mode;
  final String? walletType;
  final double? walletBalance;
  final bool walletUnreadable;
  final double ceiling;
  final double base;
  final double grantedOut;
  final double networkSpent;
  final double outstanding;
  final double canGive;

  const NojoomHqAccount({
    this.mode = 'CEILING',
    this.walletType,
    this.walletBalance,
    this.walletUnreadable = false,
    this.ceiling = 0,
    this.base = 0,
    this.grantedOut = 0,
    this.networkSpent = 0,
    this.outstanding = 0,
    this.canGive = 0,
  });

  bool get usesWallet => mode == 'WALLET';

  factory NojoomHqAccount.fromJson(Map<String, dynamic> j) => NojoomHqAccount(
        mode: j['mode'] as String? ?? 'CEILING',
        walletType: j['walletType'] as String?,
        walletBalance: _dn(j['walletBalance']),
        walletUnreadable: j['walletUnreadable'] == true,
        ceiling: _d(j['ceiling']),
        base: _d(j['base']),
        grantedOut: _d(j['grantedOut']),
        networkSpent: _d(j['networkSpent']),
        outstanding: _d(j['outstanding']),
        canGive: _d(j['canGive']),
      );
}

/// Whether Nojoom is on, and the caller's own balance (HQ: [hq]).
class NojoomMe {
  final bool enabled;
  final String entityId;
  final String type;
  final NojoomAccount? account;
  final NojoomHqAccount? hq;

  const NojoomMe({this.enabled = false, this.entityId = '', this.type = '', this.account, this.hq});

  factory NojoomMe.fromJson(Map<String, dynamic> j) => NojoomMe(
        enabled: j['enabled'] == true,
        entityId: j['entityId'] as String? ?? '',
        type: j['type'] as String? ?? '',
        account: j['account'] is Map ? NojoomAccount.fromJson(_m(j['account'])) : null,
        hq: j['hq'] is Map ? NojoomHqAccount.fromJson(_m(j['hq'])) : null,
      );
}

/// A direct sub-account with its Nojoom balance.
class NojoomChild {
  final String entityId;
  final String name;
  final String type;
  final NojoomAccount account;

  const NojoomChild({required this.entityId, this.name = '', this.type = '', this.account = const NojoomAccount()});

  factory NojoomChild.fromJson(Map<String, dynamic> j) => NojoomChild(
        entityId: j['entityId'] as String? ?? '',
        name: j['name'] as String? ?? '',
        type: j['type'] as String? ?? '',
        account: NojoomAccount.fromJson(_m(j['account'])),
      );
}

/// One movement of an account's balance. [type] GRANT | TAKE_BACK | SALE | REFUND | CEILING; [direction] IN | OUT.
class NojoomMoveRow {
  final String id;
  final String type;
  final String direction;
  final String? otherName;
  final double amount;
  final String? byPhone;
  final DateTime? at;

  const NojoomMoveRow({this.id = '', this.type = '', this.direction = '', this.otherName, this.amount = 0, this.byPhone, this.at});

  factory NojoomMoveRow.fromJson(Map<String, dynamic> j) => NojoomMoveRow(
        id: j['id'] as String? ?? '',
        type: j['type'] as String? ?? '',
        direction: j['direction'] as String? ?? '',
        otherName: j['otherName'] as String?,
        amount: _d(j['amount']),
        byPhone: j['byPhone'] as String?,
        at: _t(j['at']),
      );
}

/// One card × province on an account's price page. [ownAll] = the account's price for the card in every governorate it
/// sells in, [own] = its price for this governorate alone (it wins); with neither it follows the level above:
/// [inherited], the price of the agent named [inheritedFrom] (null = HQ's).
class NojoomPriceRow {
  final String sku;
  final String name;
  final String? governorate;
  final double? publicPrice;
  final double? vendorPrice;
  final double? inherited;
  final String? inheritedFrom;
  final double? own;
  final double? ownAll;
  final double? price;
  final bool belowVendorPrice;
  final bool published;

  const NojoomPriceRow({
    required this.sku,
    this.name = '',
    this.governorate,
    this.publicPrice,
    this.vendorPrice,
    this.inherited,
    this.inheritedFrom,
    this.own,
    this.ownAll,
    this.price,
    this.belowVendorPrice = false,
    this.published = true,
  });

  factory NojoomPriceRow.fromJson(Map<String, dynamic> j) => NojoomPriceRow(
        sku: j['sku'] as String? ?? '',
        name: j['name'] as String? ?? '',
        governorate: j['governorate'] as String?,
        publicPrice: _dn(j['publicPrice']),
        vendorPrice: _dn(j['vendorPrice']),
        inherited: _dn(j['inherited']),
        inheritedFrom: j['inheritedFrom'] as String?,
        own: _dn(j['own']),
        ownAll: _dn(j['ownAll']),
        price: _dn(j['price']),
        belowVendorPrice: j['belowVendorPrice'] == true,
        published: j['published'] != false,
      );
}

class NojoomPricePage {
  final String entityId;
  final String entityType;
  final bool synced;
  final List<NojoomPriceRow> rows;

  const NojoomPricePage({this.entityId = '', this.entityType = '', this.synced = true, this.rows = const []});

  factory NojoomPricePage.fromJson(Map<String, dynamic> j) => NojoomPricePage(
        entityId: j['entityId'] as String? ?? '',
        entityType: j['entityType'] as String? ?? '',
        synced: j['synced'] != false,
        rows: _l(j['rows'], NojoomPriceRow.fromJson),
      );
}

/// A price HQ gave one agent. [governorate] null = everywhere it sells.
class NojoomOwnPrice {
  final String sku;
  final String name;
  final String? governorate;
  final double price;

  const NojoomOwnPrice({required this.sku, this.name = '', this.governorate, this.price = 0});

  factory NojoomOwnPrice.fromJson(Map<String, dynamic> j) => NojoomOwnPrice(
        sku: j['sku'] as String? ?? '',
        name: j['name'] as String? ?? '',
        governorate: j['governorate'] as String?,
        price: _d(j['price']),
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

/// One price HQ types; [price] null = back to following the level above. For an agent, [governorate] [everywhere] is
/// the card's price in every governorate it sells in.
class NojoomPriceIn {
  static const everywhere = '*';

  final String sku;
  final String? governorate;
  final double? price;
  const NojoomPriceIn(this.sku, this.governorate, this.price);

  Map<String, dynamic> toJson() => {'sku': sku, 'governorate': governorate, 'price': price};
}

class NojoomCardOffer {
  final String offerId;
  final String catalogId;
  final String? governorate;
  final String? provinceName;
  final double? publicPrice;
  final double? vendorPrice;
  final double? hqPrice;
  final double? price;
  final bool inStock;
  final bool autoMapped;

  const NojoomCardOffer({
    required this.offerId,
    this.catalogId = '',
    this.governorate,
    this.provinceName,
    this.publicPrice,
    this.vendorPrice,
    this.hqPrice,
    this.price,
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
        hqPrice: _dn(j['hqPrice']),
        price: _dn(j['price']),
        inStock: j['inStock'] == true,
        autoMapped: j['autoMapped'] == true,
      );
}

class NojoomCard {
  final String sku;
  final String name;
  final String? imageUrl;
  final bool published;
  final bool addedBySync;
  final List<NojoomCardOffer> offers;

  const NojoomCard({required this.sku, this.name = '', this.imageUrl, this.published = true, this.addedBySync = false, this.offers = const []});

  String get title => name.isEmpty ? sku : name;

  factory NojoomCard.fromJson(Map<String, dynamic> j) => NojoomCard(
        sku: j['sku'] as String? ?? '',
        name: j['name'] as String? ?? '',
        imageUrl: j['imageUrl'] as String?,
        published: j['published'] != false,
        addedBySync: j['addedBySync'] == true,
        offers: _l(j['offers'], NojoomCardOffer.fromJson),
      );
}

/// An offer of Nojoom's that our shops do not sell ([hqTookOff]: HQ took it off).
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

class NojoomReportLine {
  final String sku;
  final String name;
  final String? governorate;
  final int cards;
  final double paid;
  final double? cost;
  final double? margin;

  const NojoomReportLine({required this.sku, this.name = '', this.governorate, this.cards = 0, this.paid = 0, this.cost, this.margin});

  factory NojoomReportLine.fromJson(Map<String, dynamic> j) => NojoomReportLine(
        sku: j['sku'] as String? ?? '',
        name: j['name'] as String? ?? '',
        governorate: j['governorate'] as String?,
        cards: _i(j['cards']),
        paid: _d(j['paid']),
        cost: _dn(j['cost']),
        margin: _dn(j['margin']),
      );
}

class NojoomReportChild {
  final String entityId;
  final String name;
  final String type;
  final int cards;
  final double paid;
  final double? cost;
  final double? margin;

  const NojoomReportChild({required this.entityId, this.name = '', this.type = '', this.cards = 0, this.paid = 0, this.cost, this.margin});

  factory NojoomReportChild.fromJson(Map<String, dynamic> j) => NojoomReportChild(
        entityId: j['entityId'] as String? ?? '',
        name: j['name'] as String? ?? '',
        type: j['type'] as String? ?? '',
        cards: _i(j['cards']),
        paid: _d(j['paid']),
        cost: _dn(j['cost']),
        margin: _dn(j['margin']),
      );
}

class NojoomReportMoves {
  final double received;
  final double gaveOut;
  final double takenBackFromMe;
  final double tookBack;
  final double spent;
  final double refunded;

  const NojoomReportMoves({this.received = 0, this.gaveOut = 0, this.takenBackFromMe = 0, this.tookBack = 0, this.spent = 0, this.refunded = 0});

  factory NojoomReportMoves.fromJson(Map<String, dynamic> j) => NojoomReportMoves(
        received: _d(j['received']),
        gaveOut: _d(j['gaveOut']),
        takenBackFromMe: _d(j['takenBackFromMe']),
        tookBack: _d(j['tookBack']),
        spent: _d(j['spent']),
        refunded: _d(j['refunded']),
      );
}

/// One account's Nojoom report for a period. [cost] / [margin] are HQ's only ([showsCost]).
class NojoomReport {
  final String entityId;
  final String name;
  final String type;
  final bool showsCost;
  final int ownCards;
  final double ownPaid;
  final int networkCards;
  final double networkPaid;
  final double? cost;
  final double? margin;
  final int inDoubt;
  final int needsReview;
  final int refunded;
  final List<NojoomReportLine> lines;
  final List<NojoomReportChild> children;
  final NojoomReportMoves moves;
  final NojoomAccount? balance;

  const NojoomReport({
    this.entityId = '',
    this.name = '',
    this.type = '',
    this.showsCost = false,
    this.ownCards = 0,
    this.ownPaid = 0,
    this.networkCards = 0,
    this.networkPaid = 0,
    this.cost,
    this.margin,
    this.inDoubt = 0,
    this.needsReview = 0,
    this.refunded = 0,
    this.lines = const [],
    this.children = const [],
    this.moves = const NojoomReportMoves(),
    this.balance,
  });

  int get cards => ownCards + networkCards;
  double get paid => ownPaid + networkPaid;

  factory NojoomReport.fromJson(Map<String, dynamic> j) => NojoomReport(
        entityId: j['entityId'] as String? ?? '',
        name: j['name'] as String? ?? '',
        type: j['type'] as String? ?? '',
        showsCost: j['showsCost'] == true,
        ownCards: _i(j['ownCards']),
        ownPaid: _d(j['ownPaid']),
        networkCards: _i(j['networkCards']),
        networkPaid: _d(j['networkPaid']),
        cost: _dn(j['cost']),
        margin: _dn(j['margin']),
        inDoubt: _i(j['inDoubt']),
        needsReview: _i(j['needsReview']),
        refunded: _i(j['refunded']),
        lines: _l(j['lines'], NojoomReportLine.fromJson),
        children: _l(j['children'], NojoomReportChild.fromJson),
        moves: NojoomReportMoves.fromJson(_m(j['moves'])),
        balance: j['balance'] is Map ? NojoomAccount.fromJson(_m(j['balance'])) : null,
      );
}
