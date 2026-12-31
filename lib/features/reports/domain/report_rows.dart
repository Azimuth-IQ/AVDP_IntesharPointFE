import 'package:inteshar/core/utils/formatters.dart';

/// One row of the balance reports (#1 POS balances, #2 agent balances) from
/// `GET /api/reports/balances`. Mirrors backend `Pricing/DTOs/BalanceRosterRow`.
/// [data] as rows of [T].
///
/// The paged feeds gather their rows into a `List<dynamic>` (load-more and export
/// both walk pages into one list), and `data as List<T>?` THROWS on that list even
/// when every row is a [T] — which is how exporting the balances and transfers
/// reports crashed (field test 2026-10-29). `cast` checks the rows, not the list.
List<T> rowsOf<T>(Object? data) => data is List ? data.cast<T>() : <T>[];

class BalanceRosterRow {
  final String entityId;
  final String name;
  final String ownerName;
  final String userPhone;
  final String governorate;
  final String address;
  final String tier;
  final num available;
  final num ordersSpent;
  final num grantsOut;
  final String mainAgentName;
  final String subAgentName;
  final int storeCount;

  /// PROD-191: a retired shop. It stays in the list while its balance has not been taken back.
  final bool archived;

  /// PROD-198: the balance that ever reached a sub-agent or a shop, less what headquarters took back. Null for a main
  /// agent: its balance is the value of its stock, not something it was sent.
  num? get received => tier == 'AGENT2' || tier == 'STORE' ? available + ordersSpent + grantsOut : null;

  const BalanceRosterRow({
    this.entityId = '',
    this.name = '',
    this.ownerName = '',
    this.userPhone = '',
    this.governorate = '',
    this.address = '',
    this.tier = '',
    this.available = 0,
    this.ordersSpent = 0,
    this.grantsOut = 0,
    this.mainAgentName = '',
    this.subAgentName = '',
    this.storeCount = 0,
    this.archived = false,
  });

  factory BalanceRosterRow.fromJson(Map<String, dynamic> j) => BalanceRosterRow(
        entityId: j['entityId'] as String? ?? '',
        name: j['name'] as String? ?? '',
        ownerName: j['ownerName'] as String? ?? '',
        userPhone: j['userPhone'] as String? ?? '',
        governorate: j['governorate'] as String? ?? '',
        address: j['address'] as String? ?? '',
        tier: j['tier'] as String? ?? '',
        available: (j['available'] as num?) ?? 0,
        ordersSpent: (j['ordersSpent'] as num?) ?? 0,
        grantsOut: (j['grantsOut'] as num?) ?? 0,
        mainAgentName: j['mainAgentName'] as String? ?? '',
        subAgentName: j['subAgentName'] as String? ?? '',
        storeCount: (j['storeCount'] as num?)?.toInt() ?? 0,
        archived: j['archived'] == true,
      );
}

/// One row of the financial-transfers report (#3) from `GET /api/reports/transfers`.
/// `balanceAfter` is the running credit total for the dest (credits only). Mirrors
/// backend `Pricing/DTOs/TransferReportRow`.
class TransferRow {
  final String id;
  final String date;
  final String time;
  final String sourceId;
  final String sourceName;
  final String destId;
  final String destName;
  final num amount;
  final num balanceAfter;
  final num destAvailable;
  final String destGovernorate;
  final String destOwnerName;
  final String destPhone;
  final String mainAgentName;
  final String subAgentName;

  const TransferRow({
    this.id = '',
    this.date = '',
    this.time = '',
    this.sourceId = '',
    this.sourceName = '',
    this.destId = '',
    this.destName = '',
    this.amount = 0,
    this.balanceAfter = 0,
    this.destAvailable = 0,
    this.destGovernorate = '',
    this.destOwnerName = '',
    this.destPhone = '',
    this.mainAgentName = '',
    this.subAgentName = '',
  });

  factory TransferRow.fromJson(Map<String, dynamic> j) => TransferRow(
        id: j['id'] as String? ?? '',
        date: j['date'] as String? ?? '',
        time: j['time'] as String? ?? '',
        sourceId: j['sourceId'] as String? ?? '',
        sourceName: j['sourceName'] as String? ?? '',
        destId: j['destId'] as String? ?? '',
        destName: j['destName'] as String? ?? '',
        amount: (j['amount'] as num?) ?? 0,
        balanceAfter: (j['balanceAfter'] as num?) ?? 0,
        destAvailable: (j['destAvailable'] as num?) ?? 0,
        destGovernorate: j['destGovernorate'] as String? ?? '',
        destOwnerName: j['destOwnerName'] as String? ?? '',
        destPhone: j['destPhone'] as String? ?? '',
        mainAgentName: j['mainAgentName'] as String? ?? '',
        subAgentName: j['subAgentName'] as String? ?? '',
      );
}

/// One row of the sold-cards report (#4) from `GET /api/reports/sales`, per
/// (store × company × category × governorate). The FE rolls these up to #5
/// (total sold). Mirrors backend `Pricing/DTOs/SalesReportRow`.
class SalesRow {
  final String storeId;
  final String storeName;
  final String ownerName;
  final String userPhone;
  final String operatorPhone;
  final String governorate;
  final String companyName;
  final String category;
  final String sku;
  final String mainAgentName;
  final String subAgentName;
  final int count;

  const SalesRow({
    this.storeId = '',
    this.storeName = '',
    this.ownerName = '',
    this.userPhone = '',
    this.operatorPhone = '',
    this.governorate = '',
    this.companyName = '',
    this.category = '',
    this.sku = '',
    this.mainAgentName = '',
    this.subAgentName = '',
    this.count = 0,
  });

  /// PROD-178 (Ammar, 29 Dec): which shop this line belongs to. Shops are counted by their account, because many carry the
  /// same name; the name stands in only when a server sends no account.
  String get shopKey => storeId.isNotEmpty ? storeId : storeName;

  factory SalesRow.fromJson(Map<String, dynamic> j) => SalesRow(
        storeId: j['storeId'] as String? ?? '',
        storeName: j['storeName'] as String? ?? '',
        ownerName: j['ownerName'] as String? ?? '',
        userPhone: j['userPhone'] as String? ?? '',
        operatorPhone: j['operatorPhone'] as String? ?? '',
        governorate: j['governorate'] as String? ?? '',
        companyName: j['companyName'] as String? ?? '',
        category: j['category'] as String? ?? '',
        sku: j['sku'] as String? ?? '',
        mainAgentName: j['mainAgentName'] as String? ?? '',
        subAgentName: j['subAgentName'] as String? ?? '',
        count: (j['count'] as num?)?.toInt() ?? 0,
      );
}

/// One row of the uploaded-cards report (#6). PROD-045: from `GET /api/reports/uploads/batches` it is ONE
/// upload (one uploaded file) with its [at] date and time; from the older `GET /api/reports/uploads` (a server
/// from before) it is a sum per (main agent × company × category × governorate) and [at] is null.
class UploadsRow {
  final String batchId;
  final DateTime? at;
  final String agentId;
  final String agentName;
  final String governorate;
  final String companyName;
  final String category;
  final String sku;
  final int count;

  const UploadsRow({
    this.batchId = '',
    this.at,
    this.agentId = '',
    this.agentName = '',
    this.governorate = '',
    this.companyName = '',
    this.category = '',
    this.sku = '',
    this.count = 0,
  });

  factory UploadsRow.fromJson(Map<String, dynamic> j) => UploadsRow(
        batchId: j['batchId'] as String? ?? '',
        at: _uploadTime(j['at']),
        agentId: j['agentId'] as String? ?? '',
        agentName: j['agentName'] as String? ?? '',
        governorate: j['governorate'] as String? ?? '',
        companyName: j['companyName'] as String? ?? '',
        category: j['category'] as String? ?? '',
        sku: j['sku'] as String? ?? '',
        count: (j['count'] as num?)?.toInt() ?? 0,
      );
}

/// PROD-045: an upload's date, in Baghdad time (the server's report days are Baghdad days). '' when unknown.
String uploadDate(DateTime? at) => at == null ? '' : Formatters.date(Formatters.baghdad(at));

/// PROD-045: an upload's time, in Baghdad time. '' when unknown.
String uploadTime(DateTime? at) => at == null ? '' : Formatters.time(Formatters.baghdad(at));

/// PROD-045: the uploaded-cards Excel sheet. One line per upload with its date and its time (Baghdad) as two
/// columns, so Excel can filter by day; a server from before sends sums with no time, and the two columns are
/// left out. Counts are numbers, so they total in Excel (UX-42).
({List<String> headers, List<List<Object>> rows}) uploadsSheet(
  List<UploadsRow> list, {
  required String date,
  required String time,
  required String mainAgent,
  required String governorate,
  required String company,
  required String category,
  required String cards,
  required String Function(String) gov,
}) {
  final perUpload = list.any((r) => r.at != null);
  return (
    headers: [if (perUpload) ...[date, time], mainAgent, governorate, company, category, cards],
    rows: [
      for (final r in list)
        [
          if (perUpload) ...[uploadDate(r.at), uploadTime(r.at)],
          r.agentName, gov(r.governorate), r.companyName, r.category, r.count,
        ],
    ],
  );
}

/// The server writes an Instant as ISO text or as epoch seconds (with a fraction); shown in local time.
DateTime? _uploadTime(dynamic v) {
  if (v == null) return null;
  if (v is num) return DateTime.fromMillisecondsSinceEpoch((v * 1000).round()).toLocal();
  return DateTime.tryParse(v.toString())?.toLocal();
}
