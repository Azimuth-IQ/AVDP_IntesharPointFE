/// Wire models for the supplier desk (`/api/supplier/**`, HQ) and post-paid credit
/// (`/api/credit/**`). Hand-written like the rest of the app; amounts are numbers on
/// these endpoints.
library;

double _d(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
int _i(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
DateTime? _t(Object? v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();

/// HQ's overview: the switches as deployed and how many orders sit in each state.
class SupplierStatus {
  final bool enabled;
  final String nojoomMode; // simulator | live
  final bool nojoomKeySet;
  final int mappedOffers;
  final Map<String, int> orders;

  /// PROD-133: Inteshar's prepaid wallet at Nojoom. The price of a card is taken from it when the card is reserved;
  /// a `limited` wallet that cannot cover a card refuses the sale. [walletType] null = the account has no wallet
  /// (sales are then not limited by a balance) or it could not be read ([walletUnreadable]).
  final String? walletType; // limited | open
  final double? walletBalance;
  final double? walletHeld; // taken by cards reserved right now; already out of the balance
  final int? walletHeldCards;
  final bool walletLow;
  final bool walletUnreadable;
  final DateTime? walletEmptyAt; // when a sale was last refused because the wallet could not cover it

  const SupplierStatus({
    this.enabled = false,
    this.nojoomMode = 'simulator',
    this.nojoomKeySet = false,
    this.mappedOffers = 0,
    this.orders = const {},
    this.walletType,
    this.walletBalance,
    this.walletHeld,
    this.walletHeldCards,
    this.walletLow = false,
    this.walletUnreadable = false,
    this.walletEmptyAt,
  });

  bool get hasWallet => walletType != null && walletType!.isNotEmpty;

  /// The wallet stops sales: a limited one with nothing in it. (An open one never refuses.)
  bool get walletStopsSales => walletType == 'limited' && (walletBalance ?? 0) <= 0;

  bool get simulated => nojoomMode != 'live';
  int get needsAttention => (orders['UNKNOWN'] ?? 0) + (orders['NEEDS_REVIEW'] ?? 0);

  factory SupplierStatus.fromJson(Map<String, dynamic> j) => SupplierStatus(
        enabled: j['enabled'] == true,
        nojoomMode: j['nojoomMode'] as String? ?? 'simulator',
        nojoomKeySet: j['nojoomKeySet'] == true,
        mappedOffers: _i(j['mappedOffers']),
        orders: ((j['orders'] as Map?) ?? const {}).map((k, v) => MapEntry('$k', _i(v))),
        walletType: j['walletType'] as String?,
        walletBalance: j['walletBalance'] == null ? null : _d(j['walletBalance']),
        walletHeld: j['walletHeld'] == null ? null : _d(j['walletHeld']),
        walletHeldCards: j['walletHeldCards'] == null ? null : _i(j['walletHeldCards']),
        walletLow: j['walletLow'] == true,
        walletUnreadable: j['walletUnreadable'] == true,
        walletEmptyAt: _t(j['walletEmptyAt']),
      );
}

/// One supplier catalog item and HQ's mapping of it onto a category (sku + governorate).
class SupplierOffer {
  final String id;
  final String externalRef;
  final String provinceName;
  final String title;
  final String packageType;
  final double publicPrice;
  final double vendorPrice;
  final bool inStock;
  final String brandName; // the supplier's brand of the product (e.g. Nojoom); '' when it has none
  final String? sku;
  final String? governorate;

  const SupplierOffer({
    required this.id,
    this.externalRef = '',
    this.provinceName = '',
    this.title = '',
    this.packageType = '',
    this.publicPrice = 0,
    this.vendorPrice = 0,
    this.inStock = false,
    this.brandName = '',
    this.sku,
    this.governorate,
  });

  /// «Nojoom · إنترنت شهر واحد · بغداد» — brand and province only when the supplier gave them.
  String get label => [if (brandName.isNotEmpty) brandName, title, if (provinceName.isNotEmpty) provinceName].join(' · ');

  bool get mapped => sku != null && sku!.isNotEmpty;

  factory SupplierOffer.fromJson(Map<String, dynamic> j) => SupplierOffer(
        id: j['id'] as String? ?? '',
        externalRef: j['externalRef'] as String? ?? '',
        provinceName: j['provinceName'] as String? ?? '',
        title: j['title'] as String? ?? '',
        packageType: j['packageType'] as String? ?? '',
        publicPrice: _d(j['publicPrice']),
        vendorPrice: _d(j['vendorPrice']),
        inStock: j['inStock'] == true,
        brandName: j['brandName'] as String? ?? '',
        sku: j['sku'] as String?,
        governorate: j['governorate'] as String?,
      );
}

/// One live sale as the supplier desk sees it.
class SupplierOrder {
  final String id;
  final String status;
  final String sku;
  final String? governorate;
  final String sellerId;
  final String? operatorPhone;
  final String? cardId;
  final String? serialNumber;
  final double? vendorPrice;
  final String? responseMessage;
  final String? resolution;
  final List<({String entityId, String creditorId, double amount})> charges;
  final DateTime? createdAt;

  /// premium = a BeIN Connect subscription; [beinStatus] success | failed | pending.
  final String? packageType;
  final String? beinStatus;

  /// Masked (+9647•••••1234): the full number is never stored.
  final String? subscriberPhone;

  const SupplierOrder({
    required this.id,
    required this.status,
    this.sku = '',
    this.governorate,
    this.sellerId = '',
    this.operatorPhone,
    this.cardId,
    this.serialNumber,
    this.vendorPrice,
    this.responseMessage,
    this.resolution,
    this.charges = const [],
    this.createdAt,
    this.packageType,
    this.beinStatus,
    this.subscriberPhone,
  });

  /// UNKNOWN and NEEDS_REVIEW are the two HQ can settle.
  bool get needsHq => status == 'UNKNOWN' || status == 'NEEDS_REVIEW';

  /// A sold card HQ can still refund down the chain once the supplier refunded it.
  bool get canPassRefundDown => status == 'SUCCEEDED';

  /// What the shop was charged (the first level of the chain).
  double get sellerCharge => charges.isEmpty ? 0 : charges.first.amount;

  factory SupplierOrder.fromJson(Map<String, dynamic> j) => SupplierOrder(
        id: j['id'] as String? ?? '',
        status: j['status'] as String? ?? '',
        sku: j['sku'] as String? ?? '',
        governorate: j['governorate'] as String?,
        sellerId: j['sellerId'] as String? ?? '',
        operatorPhone: j['operatorPhone'] as String?,
        cardId: j['cardId'] as String?,
        serialNumber: j['serialNumber'] as String?,
        vendorPrice: j['vendorPrice'] == null ? null : _d(j['vendorPrice']),
        responseMessage: j['responseMessage'] as String?,
        resolution: j['resolution'] as String?,
        charges: ((j['charges'] as List?) ?? const [])
            .map((c) => (c as Map).cast<String, dynamic>())
            .map((c) => (
                  entityId: c['entityId'] as String? ?? '',
                  creditorId: c['creditorId'] as String? ?? '',
                  amount: _d(c['amount']),
                ))
            .toList(),
        createdAt: _t(j['createdAt']),
        packageType: j['packageType'] as String?,
        beinStatus: j['beinStatus'] as String?,
        subscriberPhone: j['subscriberPhone'] as String?,
      );
}

/// HQ's month with Nojoom (`GET /api/supplier/statement`): our sales against their list.
class SupplierStatement {
  final String month;
  final int cards;
  final double cost;
  final double income;
  final double margin;
  final int directCards;
  final double directCost;
  final int refundedCards;
  final double refundedCost;
  final int inDoubt;
  final double inDoubtCost;
  final List<StatementLine> lines;
  final int supplierPurchases;
  final double supplierCharged;
  final int supplierRefunds;
  final double supplierRefunded;
  final double supplierNet;
  final double owedToSupplier;
  final int daysInPeriod;
  final int daysSynced;
  final List<String> daysMissing;
  final DateTime? supplierSyncedAt;
  final bool syncing;
  final List<StatementDifference> differences;
  final int differenceCount;

  const SupplierStatement({
    this.month = '',
    this.cards = 0,
    this.cost = 0,
    this.income = 0,
    this.margin = 0,
    this.directCards = 0,
    this.directCost = 0,
    this.refundedCards = 0,
    this.refundedCost = 0,
    this.inDoubt = 0,
    this.inDoubtCost = 0,
    this.lines = const [],
    this.supplierPurchases = 0,
    this.supplierCharged = 0,
    this.supplierRefunds = 0,
    this.supplierRefunded = 0,
    this.supplierNet = 0,
    this.owedToSupplier = 0,
    this.daysInPeriod = 0,
    this.daysSynced = 0,
    this.daysMissing = const [],
    this.supplierSyncedAt,
    this.syncing = false,
    this.differences = const [],
    this.differenceCount = 0,
  });

  /// Every day of the month so far has been read from Nojoom.
  bool get complete => daysMissing.isEmpty;

  /// Our figure for the invoice minus theirs; 0 when they agree.
  double get gap => owedToSupplier - supplierNet;

  factory SupplierStatement.fromJson(Map<String, dynamic> j) => SupplierStatement(
        month: j['month'] as String? ?? '',
        cards: _i(j['cards']),
        cost: _d(j['cost']),
        income: _d(j['income']),
        margin: _d(j['margin']),
        directCards: _i(j['directCards']),
        directCost: _d(j['directCost']),
        refundedCards: _i(j['refundedCards']),
        refundedCost: _d(j['refundedCost']),
        inDoubt: _i(j['inDoubt']),
        inDoubtCost: _d(j['inDoubtCost']),
        lines: ((j['lines'] as List?) ?? const [])
            .map((e) => StatementLine.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        supplierPurchases: _i(j['supplierPurchases']),
        supplierCharged: _d(j['supplierCharged']),
        supplierRefunds: _i(j['supplierRefunds']),
        supplierRefunded: _d(j['supplierRefunded']),
        supplierNet: _d(j['supplierNet']),
        owedToSupplier: _d(j['owedToSupplier']),
        daysInPeriod: _i(j['daysInPeriod']),
        daysSynced: _i(j['daysSynced']),
        daysMissing: ((j['daysMissing'] as List?) ?? const []).map((e) => '$e').toList(),
        supplierSyncedAt: _t(j['supplierSyncedAt']),
        syncing: j['syncing'] == true,
        differences: ((j['differences'] as List?) ?? const [])
            .map((e) => StatementDifference.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        differenceCount: _i(j['differenceCount']),
      );
}

class StatementLine {
  final String sku;
  final String category;
  final String? governorate;
  final int cards;
  final double cost;
  final double income;
  final double margin;
  final int direct;
  final int refunded;

  const StatementLine({
    this.sku = '',
    this.category = '',
    this.governorate,
    this.cards = 0,
    this.cost = 0,
    this.income = 0,
    this.margin = 0,
    this.direct = 0,
    this.refunded = 0,
  });

  factory StatementLine.fromJson(Map<String, dynamic> j) => StatementLine(
        sku: j['sku'] as String? ?? '',
        category: j['category'] as String? ?? '',
        governorate: j['governorate'] as String?,
        cards: _i(j['cards']),
        cost: _d(j['cost']),
        income: _d(j['income']),
        margin: _d(j['margin']),
        direct: _i(j['direct']),
        refunded: _i(j['refunded']),
      );
}

/// A card our records and Nojoom's disagree on, or that still needs HQ. [kind] is one of
/// CHARGED_BUT_REFUNDED, NOT_OURS, MISSING_AT_SUPPLIER, SUPPLIER_REFUND,
/// REFUND_NOT_AT_SUPPLIER, PRICE_DIFF, BEIN_FAILED, IN_DOUBT (worst first).
class StatementDifference {
  final String kind;
  final String? orderId;
  final String? cardId;
  final String? sku;
  final String? governorate;
  final String? status;
  final double? ourPrice;
  final double? theirPrice;
  final DateTime? at;
  final String? note;

  const StatementDifference({
    required this.kind,
    this.orderId,
    this.cardId,
    this.sku,
    this.governorate,
    this.status,
    this.ourPrice,
    this.theirPrice,
    this.at,
    this.note,
  });

  /// Nojoom refunded a card we still count as sold: HQ can pass the refund down.
  bool get canPassRefundDown => kind == 'SUPPLIER_REFUND' && status == 'SUCCEEDED' && orderId != null;

  factory StatementDifference.fromJson(Map<String, dynamic> j) => StatementDifference(
        kind: j['kind'] as String? ?? '',
        orderId: j['orderId'] as String?,
        cardId: j['cardId'] as String?,
        sku: j['sku'] as String?,
        governorate: j['governorate'] as String?,
        status: j['status'] as String?,
        ourPrice: j['ourPrice'] == null ? null : _d(j['ourPrice']),
        theirPrice: j['theirPrice'] == null ? null : _d(j['theirPrice']),
        at: _t(j['at']),
        note: j['note'] as String?,
      );
}

/// The simulator's state, for the HQ test panel.
class SimulatorState {
  final String holdFault;
  final String purchaseFault;
  final String beinFault;
  final int remaining;
  final int latencyMs;
  final int openHolds;
  final int sold;
  final String? walletType; // null = the test account has no wallet
  final double walletBalance;

  const SimulatorState({
    this.holdFault = 'NONE',
    this.purchaseFault = 'NONE',
    this.beinFault = 'NONE',
    this.remaining = -1,
    this.latencyMs = 0,
    this.openHolds = 0,
    this.sold = 0,
    this.walletType,
    this.walletBalance = 0,
  });

  factory SimulatorState.fromJson(Map<String, dynamic> j) {
    final f = ((j['faults'] as Map?) ?? const {}).cast<String, dynamic>();
    return SimulatorState(
      holdFault: f['hold'] as String? ?? 'NONE',
      purchaseFault: f['purchase'] as String? ?? 'NONE',
      beinFault: f['bein'] as String? ?? 'NONE',
      remaining: _i(f['remaining']),
      latencyMs: _i(f['latencyMs']),
      openHolds: _i(j['openHolds']),
      sold: _i(j['sold']),
      walletType: (j['wallet'] as Map?)?['type'] as String?,
      walletBalance: _d((j['wallet'] as Map?)?['balance']),
    );
  }
}

/// An account's position in a post-paid pocket.
class CreditAccount {
  final String entityId;
  final String entityName;
  final String entityType;
  final double limit;
  final double owed;
  final double available;

  const CreditAccount({
    required this.entityId,
    this.entityName = '',
    this.entityType = '',
    this.limit = 0,
    this.owed = 0,
    this.available = 0,
  });

  factory CreditAccount.fromJson(Map<String, dynamic> j) => CreditAccount(
        entityId: j['entityId'] as String? ?? '',
        entityName: j['entityName'] as String? ?? '',
        entityType: j['entityType'] as String? ?? '',
        limit: _d(j['limit']),
        owed: _d(j['owed']),
        available: _d(j['available']),
      );
}

/// One ledger row: SALE (+), REFUND (−), PAYMENT (−), LIMIT (the new limit).
class CreditEntry {
  final String type;
  final double amount;
  final String? sku;
  final String? note;
  final DateTime? at;

  const CreditEntry({required this.type, this.amount = 0, this.sku, this.note, this.at});

  factory CreditEntry.fromJson(Map<String, dynamic> j) => CreditEntry(
        type: j['type'] as String? ?? '',
        amount: _d(j['amount']),
        sku: j['sku'] as String?,
        note: j['note'] as String?,
        at: _t(j['at']),
      );
}

class CreditStatement {
  final CreditAccount account;
  final List<CreditEntry> rows;
  final double sales;
  final double refunds;
  final double payments;

  /// An agent's side: what its sub-accounts owe it for the period's sales, and what it
  /// keeps after paying its own parent for them. Null for a shop; HQ has no [margin] here
  /// (its cost is Nojoom's price, on the supplier statement).
  final double? earned;
  final double? margin;

  const CreditStatement({
    required this.account,
    this.rows = const [],
    this.sales = 0,
    this.refunds = 0,
    this.payments = 0,
    this.earned,
    this.margin,
  });

  factory CreditStatement.fromJson(Map<String, dynamic> j) => CreditStatement(
        account: CreditAccount.fromJson(((j['account'] as Map?) ?? const {}).cast<String, dynamic>()),
        rows: ((j['rows'] as List?) ?? const [])
            .map((r) => CreditEntry.fromJson((r as Map).cast<String, dynamic>()))
            .toList(),
        sales: _d(j['sales']),
        refunds: _d(j['refunds']),
        payments: _d(j['payments']),
        earned: j['earned'] == null ? null : _d(j['earned']),
        margin: j['margin'] == null ? null : _d(j['margin']),
      );
}
