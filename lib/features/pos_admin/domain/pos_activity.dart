/// PROD-059 (client, 3 Dec; approved spec «وكيل رئيسي» A6): one line of a shop's «سجل الحركة».
///
/// [kind] is an account event (LOGIN, PIN_UNLOCK, LOGOUT, PASSWORD_CHANGED, PIN_CHANGED, PASSWORD_RESET, PIN_RESET,
/// LOCK_OFF, LOCK_ON, STOPPED, STARTED), BALANCE_IN / BALANCE_OUT (balance given / taken back), SALE (a card drawn) or REFUND (its price
/// given back, PROD-133). Money lines carry a signed [amount] and the shop's [balanceAfter].
class PosActivityRow {
  final String kind;
  final DateTime? at;
  final num? amount;
  final num? balanceAfter;
  final String? detail;
  final String? sku;
  final String? serial;
  final String? by;
  final bool fromRequestLog;

  const PosActivityRow({
    required this.kind,
    this.at,
    this.amount,
    this.balanceAfter,
    this.detail,
    this.sku,
    this.serial,
    this.by,
    this.fromRequestLog = false,
  });

  bool get isMoney => const {'BALANCE_IN', 'BALANCE_OUT', 'SALE', 'REFUND'}.contains(kind);

  factory PosActivityRow.fromJson(Map<String, dynamic> j) => PosActivityRow(
        kind: (j['kind'] as String?) ?? '',
        at: j['at'] == null ? null : DateTime.tryParse(j['at'].toString()),
        amount: j['amount'] as num?,
        balanceAfter: j['balanceAfter'] as num?,
        detail: j['detail'] as String?,
        sku: j['sku'] as String?,
        serial: j['serial'] as String?,
        by: j['by'] as String?,
        fromRequestLog: j['source'] == 'log',
      );
}

/// A page of the timeline, newest first, with the shop's balance now.
class PosActivityPage {
  final List<PosActivityRow> items;
  final bool hasMore;
  final num? currentBalance;
  final DateTime? accountLogSince;

  const PosActivityPage({this.items = const [], this.hasMore = false, this.currentBalance, this.accountLogSince});

  factory PosActivityPage.fromJson(Map<String, dynamic> j) => PosActivityPage(
        items: ((j['items'] as List?) ?? const [])
            .map((e) => PosActivityRow.fromJson(e as Map<String, dynamic>))
            .toList(),
        hasMore: j['hasMore'] as bool? ?? false,
        currentBalance: j['currentBalance'] as num?,
        accountLogSince: j['accountLogSince'] == null ? null : DateTime.tryParse(j['accountLogSince'].toString()),
      );
}
