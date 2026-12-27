/// Wire models for HQ's side of the supplier (`/api/supplier/**`): the connection and its health, the sales that need
/// HQ, the monthly check and the test supplier. Amounts, prices, companies and reports (`/api/nojoom/**`) are in
/// `nojoom_models.dart`. Hand-written like the rest of the app; amounts are numbers on these endpoints.
library;

import 'package:inteshar/features/suppliers/domain/nojoom_models.dart';

double _d(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
int _i(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
DateTime? _t(Object? v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();

/// The connection to Al-Rabiaa as HQ sees it (`GET /api/supplier/status`): HQ's own switch, whether the API answers,
/// the wallet, and how selling goes.
class SupplierStatus {
  /// The server's setting. While it is off there is nothing here but [orders].
  final bool enabled;
  final String mode; // simulator | live | sandbox (Asiacell: Masal's own test system)
  final bool keySet;

  /// HQ's switch. Off = no shop sees these cards; every amount and price stays.
  final bool connected;
  final DateTime? connectionChangedAt;
  final String? connectionChangedBy;

  final DateTime? checkedAt;
  final DateTime? okAt;

  /// Since when Al-Rabiaa has not answered; null = it answered the last time we asked.
  final DateTime? downSince;
  final int? latencyMs;
  final String? lastError;

  /// The start of our API key and when it was last used — only in the answer to «Test the connection».
  final String? keyPrefix;
  final DateTime? keyLastUsedAt;

  final NojoomHq amount;
  final double? walletHeld; // in Al-Rabiaa's wallet: taken by cards reserved right now, already out of the balance
  final int? walletHeldCards;
  final bool walletLow;

  /// HQ is told when the wallet falls below this; null = at the usual mark.
  final double? lowBelow;
  final DateTime? walletEmptyAt; // when a sale was last refused because the wallet could not cover it

  /// That sale was refused by Al-Rabiaa: our account there could not cover it. Otherwise the amount HQ typed did not.
  final bool emptyAtSupplier;

  final int offers;
  final int cardsOnSale;
  final DateTime? catalogAt;

  /// How many prices lose money now.
  final int losses;
  final Map<String, int> orders;
  final int soldLastDay;
  final int failedLastDay;
  final DateTime? lastFailedAt;
  final String? lastFailure;

  const SupplierStatus({
    this.enabled = false,
    this.mode = 'simulator',
    this.keySet = false,
    this.connected = true,
    this.connectionChangedAt,
    this.connectionChangedBy,
    this.checkedAt,
    this.okAt,
    this.downSince,
    this.latencyMs,
    this.lastError,
    this.keyPrefix,
    this.keyLastUsedAt,
    this.amount = const NojoomHq(),
    this.walletHeld,
    this.walletHeldCards,
    this.walletLow = false,
    this.lowBelow,
    this.walletEmptyAt,
    this.emptyAtSupplier = false,
    this.offers = 0,
    this.cardsOnSale = 0,
    this.catalogAt,
    this.losses = 0,
    this.orders = const {},
    this.soldLastDay = 0,
    this.failedLastDay = 0,
    this.lastFailedAt,
    this.lastFailure,
  });

  /// Our own stand-in for the supplier: no key, and HQ makes it fail on purpose.
  bool get simulated => mode == 'simulator';

  /// Nothing sold here is real: our stand-in, or the supplier's test system.
  bool get testing => mode != 'live';
  bool get down => downSince != null;

  /// Nothing left in the wallet HQ goes by: no shop can sell these cards.
  bool get walletStopsSales => connected && amount.isEmpty;

  /// Sales Al-Rabiaa has not answered about: the server asks again every minute, HQ need not act.
  int get waiting => orders['UNKNOWN'] ?? 0;

  /// Sales only HQ can settle: Al-Rabiaa charged us and the code never arrived. For Asiacell also a sale that went
  /// through after its money had gone back.
  int get needsHq => (orders['NEEDS_REVIEW'] ?? 0) + (orders['LATE'] ?? 0);

  factory SupplierStatus.fromJson(Map<String, dynamic> j) {
    final key = ((j['key'] as Map?) ?? const {}).cast<String, dynamic>();
    return SupplierStatus(
      enabled: j['enabled'] == true,
      mode: j['mode'] as String? ?? 'simulator',
      keySet: j['keySet'] == true,
      connected: j['connected'] != false,
      connectionChangedAt: _t(j['connectionChangedAt']),
      connectionChangedBy: j['connectionChangedBy'] as String?,
      checkedAt: _t(j['checkedAt']),
      okAt: _t(j['okAt']),
      downSince: _t(j['downSince']),
      latencyMs: j['latencyMs'] == null ? null : _i(j['latencyMs']),
      lastError: j['lastError'] as String?,
      keyPrefix: key['apiKeyPrefix'] as String?,
      keyLastUsedAt: _t(key['lastUsedAt']),
      amount: NojoomHq.fromJson(((j['amount'] as Map?) ?? const {}).cast<String, dynamic>()),
      walletHeld: j['walletHeld'] == null ? null : _d(j['walletHeld']),
      walletHeldCards: j['walletHeldCards'] == null ? null : _i(j['walletHeldCards']),
      walletLow: j['walletLow'] == true,
      lowBelow: j['lowBelow'] == null ? null : _d(j['lowBelow']),
      walletEmptyAt: _t(j['walletEmptyAt']),
      emptyAtSupplier: j['emptyAtSupplier'] == true,
      offers: _i(j['offers']),
      cardsOnSale: _i(j['cardsOnSale']),
      catalogAt: _t(j['catalogAt']),
      losses: _i(j['losses']),
      orders: ((j['orders'] as Map?) ?? const {}).map((k, v) => MapEntry('$k', _i(v))),
      soldLastDay: _i(j['soldLastDay']),
      failedLastDay: _i(j['failedLastDay']),
      lastFailedAt: _t(j['lastFailedAt']),
      lastFailure: j['lastFailure'] as String?,
    );
  }
}

/// What asking Al-Rabiaa again about the unconfirmed sales led to (`POST /api/supplier/reconcile`).
class SupplierCheck {
  /// The shop has its code now.
  final int completed;

  /// Not sold after all: the shop has its money back.
  final int refunded;

  /// Al-Rabiaa charged us but the code never arrived: HQ settles these.
  final int needsHq;

  const SupplierCheck({this.completed = 0, this.refunded = 0, this.needsHq = 0});

  factory SupplierCheck.fromJson(Map<String, dynamic> j) => SupplierCheck(
        completed: _i(j['recovered']),
        refunded: _i(j['refunded']) + _i(j['unsentFailed']),
        needsHq: _i(j['needsReview']),
      );
}

/// One sale of a supplier's card, as HQ sees it.
class SupplierOrder {
  final String id;
  final String status;
  final String sku;
  final String? governorate;
  final String sellerId;
  final String? sellerName;
  final String? operatorPhone;
  final String? cardId;
  final String? serialNumber;
  final double? vendorPrice;
  final String? responseMessage;
  final String? resolution;
  /// What the sale took: the price from the shop's balance first, then the same from its main agent's amount.
  final List<({String entityId, String creditorId, double amount})> charges;
  final DateTime? createdAt;

  /// premium = a BeIN Connect subscription; [beinStatus] success | failed | pending.
  final String? packageType;
  final String? beinStatus;

  /// Masked (+9647•••••1234): the full number is never shown here.
  final String? subscriberPhone;

  /// The supplier's own number for the sale.
  final String? transactionId;

  /// Asiacell: the sale went through at this moment, after the shop had its money back. Until HQ settled it.
  final DateTime? lateSaleAt;
  final String? lateSettledBy;

  const SupplierOrder({
    required this.id,
    required this.status,
    this.sku = '',
    this.governorate,
    this.sellerId = '',
    this.sellerName,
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
    this.transactionId,
    this.lateSaleAt,
    this.lateSettledBy,
  });

  /// UNKNOWN, NEEDS_REVIEW and a [late] sale are what HQ can settle.
  bool get needsHq => status == 'UNKNOWN' || status == 'NEEDS_REVIEW' || late;

  /// The customer has it and the shop has its money too: HQ puts it right with the shop.
  bool get late => lateSaleAt != null && lateSettledBy == null;

  /// Al-Rabiaa has not answered about it yet; the server asks again every minute.
  bool get waiting => status == 'UNKNOWN';

  /// A sold card whose price HQ can still give back once the supplier refunded it.
  bool get canPassRefundDown => status == 'SUCCEEDED';

  /// What the shop paid.
  double get sellerCharge => charges.isEmpty ? 0 : charges.first.amount;

  factory SupplierOrder.fromJson(Map<String, dynamic> j) => SupplierOrder(
        id: j['id'] as String? ?? '',
        status: j['status'] as String? ?? '',
        sku: j['sku'] as String? ?? '',
        governorate: j['governorate'] as String?,
        sellerId: j['sellerId'] as String? ?? '',
        sellerName: j['sellerName'] as String?,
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
        transactionId: j['transactionId'] as String?,
        lateSaleAt: _t(j['lateSaleAt']),
        lateSettledBy: j['lateSettledBy'] as String?,
      );
}

/// HQ's month with Al-Rabiaa (`GET /api/supplier/statement`): our sales against their list. [cost] = what they charged
/// HQ, [income] = what the shops paid, [margin] = the difference.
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

  /// Cards bought after Al-Rabiaa's list was last read: it cannot show them yet.
  final int soldSinceList;
  final double soldSinceListCost;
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
    this.soldSinceList = 0,
    this.soldSinceListCost = 0,
    this.daysInPeriod = 0,
    this.daysSynced = 0,
    this.daysMissing = const [],
    this.supplierSyncedAt,
    this.syncing = false,
    this.differences = const [],
    this.differenceCount = 0,
  });

  /// Every day of the month so far has been read from Al-Rabiaa.
  bool get complete => daysMissing.isEmpty;

  /// Our figure for the invoice minus theirs, for the time their list covers; 0 when they agree.
  double get gap => owedToSupplier - soldSinceListCost - supplierNet;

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
        soldSinceList: _i(j['soldSinceList']),
        soldSinceListCost: _d(j['soldSinceListCost']),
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

  /// Sold by HQ itself, not counted in [cards] and [cost].
  final int direct;
  final double directCost;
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
    this.directCost = 0,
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
        directCost: _d(j['directCost']),
        refunded: _i(j['refunded']),
      );
}

/// A card our records and Al-Rabiaa's disagree on, or that still needs HQ. [kind] is one of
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

  /// Al-Rabiaa refunded a card we still count as sold: HQ can pass the refund down.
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

  /// The test supplier answers nothing at all.
  final bool down;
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
    this.down = false,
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
      down: f['down'] == true,
      remaining: _i(f['remaining']),
      latencyMs: _i(f['latencyMs']),
      openHolds: _i(j['openHolds']),
      sold: _i(j['sold']),
      walletType: (j['wallet'] as Map?)?['type'] as String?,
      walletBalance: _d((j['wallet'] as Map?)?['balance']),
    );
  }
}
