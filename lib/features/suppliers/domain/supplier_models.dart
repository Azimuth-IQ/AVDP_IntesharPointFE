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

  const SupplierStatus({
    this.enabled = false,
    this.nojoomMode = 'simulator',
    this.nojoomKeySet = false,
    this.mappedOffers = 0,
    this.orders = const {},
  });

  bool get simulated => nojoomMode != 'live';
  int get needsAttention => (orders['UNKNOWN'] ?? 0) + (orders['NEEDS_REVIEW'] ?? 0);

  factory SupplierStatus.fromJson(Map<String, dynamic> j) => SupplierStatus(
        enabled: j['enabled'] == true,
        nojoomMode: j['nojoomMode'] as String? ?? 'simulator',
        nojoomKeySet: j['nojoomKeySet'] == true,
        mappedOffers: _i(j['mappedOffers']),
        orders: ((j['orders'] as Map?) ?? const {}).map((k, v) => MapEntry('$k', _i(v))),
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
    this.sku,
    this.governorate,
  });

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
  });

  /// UNKNOWN and NEEDS_REVIEW are the two HQ can settle.
  bool get needsHq => status == 'UNKNOWN' || status == 'NEEDS_REVIEW';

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
      );
}

/// The simulator's state, for the HQ test panel.
class SimulatorState {
  final String holdFault;
  final String purchaseFault;
  final int remaining;
  final int latencyMs;
  final int openHolds;
  final int sold;

  const SimulatorState({
    this.holdFault = 'NONE',
    this.purchaseFault = 'NONE',
    this.remaining = -1,
    this.latencyMs = 0,
    this.openHolds = 0,
    this.sold = 0,
  });

  factory SimulatorState.fromJson(Map<String, dynamic> j) {
    final f = ((j['faults'] as Map?) ?? const {}).cast<String, dynamic>();
    return SimulatorState(
      holdFault: f['hold'] as String? ?? 'NONE',
      purchaseFault: f['purchase'] as String? ?? 'NONE',
      remaining: _i(f['remaining']),
      latencyMs: _i(f['latencyMs']),
      openHolds: _i(j['openHolds']),
      sold: _i(j['sold']),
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

  const CreditStatement({
    required this.account,
    this.rows = const [],
    this.sales = 0,
    this.refunds = 0,
    this.payments = 0,
  });

  factory CreditStatement.fromJson(Map<String, dynamic> j) => CreditStatement(
        account: CreditAccount.fromJson(((j['account'] as Map?) ?? const {}).cast<String, dynamic>()),
        rows: ((j['rows'] as List?) ?? const [])
            .map((r) => CreditEntry.fromJson((r as Map).cast<String, dynamic>()))
            .toList(),
        sales: _d(j['sales']),
        refunds: _d(j['refunds']),
        payments: _d(j['payments']),
      );
}
