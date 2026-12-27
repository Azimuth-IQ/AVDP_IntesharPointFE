/// A recorded voucher reveal/print ("sale") at a store — the searchable record behind
/// the Print-Operations screen. Carries a per-store sequential [receiptNo] and the
/// voucher [serialNumber] (the operation reference). No PIN is ever included.
class PrintOperation {
  final String id;
  final int receiptNo;
  final String storeId;
  final String storeName;
  final String productId;
  final String serialNumber;
  final String sku;
  final String productName;
  final String? expiryDate;
  final String? governorate;
  final String? agentLogoUrl;
  final String? companyLogoUrl;
  final String? operatorPhone;
  final String createdAt;
  // B-054: the price this store's wallet was debited (null pre-B054 / self-sale)
  // and whether the app confirmed the physical print.
  final double? soldPrice;
  final bool printed;

  /// PROD-074: how the sold code left the shop once confirmed — 'PRINT' or 'COPY'
  /// («بيع ونسخ»). Null on sales recorded before it.
  final String? deliveredVia;

  /// The PINs were copied/shared as text rather than printed.
  bool get copied => printed && deliveredVia == 'COPY';

  /// PROD-057: `recharge` or `bundle` = sold to the customer's number, [sentTo] (masked: +9647•••••1234), with no card
  /// behind it. Null = a card; a BeIN card has its subscriber's number there.
  final String? kind;
  final String? sentTo;

  bool get byNumber => kind != null;

  /// Bought from a supplier at the moment of sale: PENDING, UNKNOWN or REVIEW until it is known whether it went through.
  final String? liveStatus;

  /// This sale's own key: a [waiting] sale has no card yet, so it is asked about by this.
  final String? clientRef;

  /// The supplier has not answered for certain: the money is held, and there is nothing to print yet.
  bool get waiting => liveStatus == 'PENDING' || liveStatus == 'UNKNOWN' || liveStatus == 'REVIEW';

  const PrintOperation({
    required this.id,
    required this.receiptNo,
    required this.storeId,
    this.storeName = '',
    this.productId = '',
    this.serialNumber = '',
    this.sku = '',
    this.productName = '',
    this.expiryDate,
    this.governorate,
    this.agentLogoUrl,
    this.companyLogoUrl,
    this.operatorPhone,
    this.createdAt = '',
    this.soldPrice,
    this.printed = false,
    this.deliveredVia,
    this.kind,
    this.sentTo,
    this.liveStatus,
    this.clientRef,
  });

  factory PrintOperation.fromJson(Map<String, dynamic> j) => PrintOperation(
        id: j['id'] as String? ?? '',
        receiptNo: (j['receiptNo'] as num?)?.toInt() ?? 0,
        storeId: j['storeId'] as String? ?? '',
        storeName: j['storeName'] as String? ?? '',
        productId: j['productId'] as String? ?? '',
        serialNumber: j['serialNumber'] as String? ?? '',
        sku: j['sku'] as String? ?? '',
        productName: j['productName'] as String? ?? '',
        expiryDate: j['expiryDate'] as String?,
        governorate: j['governorate'] as String?,
        agentLogoUrl: j['agentLogoUrl'] as String?,
        companyLogoUrl: j['companyLogoUrl'] as String?,
        operatorPhone: j['operatorPhone'] as String?,
        createdAt: j['createdAt']?.toString() ?? '',
        soldPrice: (j['soldPrice'] as num?)?.toDouble(),
        printed: j['printed'] as bool? ?? false,
        deliveredVia: j['deliveredVia'] as String?,
        kind: j['kind'] as String?,
        sentTo: j['sentTo'] as String?,
        liveStatus: j['liveStatus'] as String?,
        clientRef: j['idempotencyKey'] as String?,
      );
}
