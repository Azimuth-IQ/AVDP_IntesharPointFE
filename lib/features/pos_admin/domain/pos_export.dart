import 'package:inteshar/core/files/report_export.dart';
import 'package:inteshar/core/geo/governorates.dart';
import 'package:inteshar/core/utils/formatters.dart';

/// PROD-091 (client, 9 Dec): «سحب اكسل بكل نقاط البيع ويمكن تخصيصه ايضا لكل وكيل، يتضمن كل معلومات نقطة البيع» — HQ's
/// Excel of every shop (or one agent's), one row per shop with everything known about it.
class PosExportRow {
  final String shopId;
  final String shopName;
  final String ownerName;
  final String representative; // PROD-200
  final String phone;
  final String address;
  final String governorate;
  final String agentName;
  final String agentType; // AGENT1 | AGENT2
  final String mainAgentName;
  final String status; // ACTIVE | STOPPED | ARCHIVED
  final bool locationPinned;
  final double? latitude;
  final double? longitude;
  final String createdAt; // ISO, server UTC
  final num balance;
  final int cardsSold;
  final String lastSaleAt; // ISO, server UTC

  const PosExportRow({
    required this.shopId,
    this.shopName = '',
    this.ownerName = '',
    this.representative = '',
    this.phone = '',
    this.address = '',
    this.governorate = '',
    this.agentName = '',
    this.agentType = '',
    this.mainAgentName = '',
    this.status = 'ACTIVE',
    this.locationPinned = false,
    this.latitude,
    this.longitude,
    this.createdAt = '',
    this.balance = 0,
    this.cardsSold = 0,
    this.lastSaleAt = '',
  });

  factory PosExportRow.fromJson(Map<String, dynamic> j) => PosExportRow(
        shopId: j['shopId'] as String? ?? '',
        shopName: j['shopName'] as String? ?? '',
        ownerName: j['ownerName'] as String? ?? '',
        representative: j['representative'] as String? ?? '',
        phone: j['phone'] as String? ?? '',
        address: j['address'] as String? ?? '',
        governorate: j['governorate'] as String? ?? '',
        agentName: j['agentName'] as String? ?? '',
        agentType: j['agentType'] as String? ?? '',
        mainAgentName: j['mainAgentName'] as String? ?? '',
        status: j['status'] as String? ?? 'ACTIVE',
        locationPinned: j['locationPinned'] as bool? ?? false,
        latitude: (j['latitude'] as num?)?.toDouble(),
        longitude: (j['longitude'] as num?)?.toDouble(),
        createdAt: j['createdAt']?.toString() ?? '',
        balance: (j['balance'] as num?) ?? 0,
        cardsSold: (j['cardsSold'] as num?)?.toInt() ?? 0,
        lastSaleAt: j['lastSaleAt']?.toString() ?? '',
      );
}

List<String> posExportHeaders({required bool ar}) => ar
    ? const ['اسم النقطة', 'صاحب النقطة', 'المندوب', 'رقم الدخول', 'العنوان', 'المحافظة', 'الوكيل', 'نوع الوكيل', 'الوكيل الرئيسي',
        'الحالة', 'الموقع مثبت', 'خط العرض', 'خط الطول', 'تاريخ الإضافة', 'الرصيد', 'الكروت المباعة', 'آخر بيع', 'المعرّف']
    : const ['Shop', 'Owner', 'Representative', 'Login phone', 'Address', 'Governorate', 'Agent', 'Agent type', 'Main agent', 'Status',
        'Location pinned', 'Latitude', 'Longitude', 'Added', 'Balance', 'Cards sold', 'Last sale', 'Id'];

/// One Excel row — numbers stay numbers; times in Baghdad.
List<XlsxCell> posExportCells(PosExportRow r, {required bool ar}) {
  String status() => switch (r.status) {
        'STOPPED' => ar ? 'موقوفة' : 'Stopped',
        'ARCHIVED' => ar ? 'مؤرشفة' : 'Archived',
        _ => ar ? 'فعّالة' : 'Active',
      };
  final govs = r.governorate.split(',').map((g) => g.trim()).where((g) => g.isNotEmpty);
  return [
    r.shopName,
    r.ownerName,
    r.representative,
    r.phone,
    r.address,
    govs.map((g) => governorateLabel(g, ar ? 'ar' : 'en')).join('، '),
    r.agentName,
    r.agentType == 'AGENT1' ? (ar ? 'رئيسي' : 'Main') : r.agentType == 'AGENT2' ? (ar ? 'فرعي' : 'Sub') : r.agentType,
    r.mainAgentName,
    status(),
    r.locationPinned ? (ar ? 'نعم' : 'Yes') : (ar ? 'لا' : 'No'),
    r.latitude ?? '',
    r.longitude ?? '',
    r.createdAt.isEmpty ? '' : Formatters.baghdadIso(r.createdAt),
    r.balance,
    r.cardsSold,
    r.lastSaleAt.isEmpty ? '' : Formatters.baghdadIso(r.lastSaleAt),
    r.shopId,
  ];
}

/// Saves [rows] as Excel; [scope] names the agent (empty = every shop).
Future<String?> exportShopsXlsx(List<PosExportRow> rows, {required bool ar, String scope = ''}) {
  final stamp = Formatters.date(Formatters.baghdad(DateTime.now()));
  return exportRowsToXlsx(
    fileName: scope.isEmpty ? 'pos-all-$stamp' : 'pos-$stamp',
    sheetName: ar ? 'نقاط البيع' : 'POS',
    headers: posExportHeaders(ar: ar),
    rows: [for (final r in rows) posExportCells(r, ar: ar)],
    provenance: [
      (ar ? 'التقرير' : 'Report', ar ? 'نقاط البيع' : 'Points of sale'),
      (ar ? 'الوكيل' : 'Agent', scope.isEmpty ? (ar ? 'كل الوكلاء' : 'All agents') : scope),
      (ar ? 'عدد النقاط' : 'Shops', '${rows.length}'),
      (ar ? 'وقت التصدير (بغداد)' : 'Exported (Baghdad)', Formatters.dateTime(Formatters.baghdad(DateTime.now()))),
    ],
  );
}
