import 'package:flutter/material.dart';
import 'package:inteshar/core/files/report_export.dart';
import 'package:inteshar/core/geo/governorates.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/inventory/domain/voucher_batch.dart';

/// PROD-083 / PROD-085 (client, 7–8 Dec): «الدفعات» filtered by date and exported to Excel for the daily
/// reconciliation — on HQ's batches list and on the main agent's own list of the batches uploaded for him.

/// The batch's upload moment in Baghdad wall time, or null for a legacy batch without one.
DateTime? batchUploadedAt(VoucherBatch b) {
  final s = b.createdAt.trim();
  if (s.isEmpty) return null;
  final zoned = RegExp(r'(Z|[+-]\d\d:?\d\d)$').hasMatch(s);
  final parsed = DateTime.tryParse(zoned ? s : '${s}Z');
  return parsed == null ? null : Formatters.baghdad(parsed);
}

/// Whether [b] was uploaded on a Baghdad day inside [range] (both ends included). No range = every batch; a batch
/// with no upload time only shows when there is no range.
bool batchInRange(VoucherBatch b, DateTimeRange? range) {
  if (range == null) return true;
  final at = batchUploadedAt(b);
  if (at == null) return false;
  final day = DateTime(at.year, at.month, at.day);
  final from = DateTime(range.start.year, range.start.month, range.start.day);
  final to = DateTime(range.end.year, range.end.month, range.end.day);
  return !day.isBefore(from) && !day.isAfter(to);
}

/// A short label for [range]: «2026-12-08» for one day, «2026-12-01 → 2026-12-08» otherwise.
String batchRangeLabel(DateTimeRange range) {
  final a = Formatters.date(range.start), b = Formatters.date(range.end);
  return a == b ? a : '$a → $b';
}

/// The columns of the export, in the screen's language.
List<String> batchExportHeaders({required bool ar}) => ar
    ? const ['التاريخ', 'الوقت', 'الفئة', 'رمز المنتج', 'الوكيل', 'المحافظة', 'النوع', 'الحالة',
        'المرفوع', 'المتاح', 'المباع', 'منتهي الصلاحية', 'أقرب انتهاء', 'أبعد انتهاء', 'رقم الدفعة']
    : const ['Date', 'Time', 'Category', 'Product code', 'Agent', 'Governorate', 'Type', 'Status',
        'Uploaded', 'Available', 'Sold', 'Expired', 'Earliest expiry', 'Latest expiry', 'Batch id'];

/// One export row per batch — numbers stay numbers so Excel can sum them.
List<XlsxCell> batchExportRow(VoucherBatch b, {required bool ar}) {
  final at = batchUploadedAt(b);
  final gov = (b.governorate ?? '').trim();
  return [
    at == null ? '' : Formatters.date(at),
    at == null ? '' : Formatters.time(at),
    b.productName.isEmpty ? b.sku : b.productName,
    b.sku,
    b.ownerName ?? b.ownerId,
    gov.isEmpty ? (ar ? 'كل العراق' : 'All Iraq') : governorateLabel(gov, ar ? 'ar' : 'en'),
    b.type,
    b.paused ? (ar ? 'موقوفة' : 'Paused') : (ar ? 'نشطة' : 'Active'),
    b.totalCount,
    b.availableCount,
    b.printedCount,
    b.expiredCount,
    b.minExpiryDate ?? '',
    b.maxExpiryDate ?? '',
    b.id,
  ];
}

/// Saves [rows] as an Excel file (a download on the web, the save dialog on the phone). Returns the saved name, or
/// null when nothing was written.
Future<String?> exportBatchesXlsx(
  List<VoucherBatch> rows, {
  required bool ar,
  DateTimeRange? range,
  String scope = '',
}) {
  final stamp = range == null ? 'all' : batchRangeLabel(range).replaceAll(' → ', '_');
  return exportRowsToXlsx(
    fileName: 'batches-$stamp',
    sheetName: ar ? 'الدفعات' : 'Batches',
    headers: batchExportHeaders(ar: ar),
    rows: [for (final b in rows) batchExportRow(b, ar: ar)],
    provenance: [
      (ar ? 'التقرير' : 'Report', ar ? 'الدفعات' : 'Batches'),
      if (scope.isNotEmpty) (ar ? 'الحساب' : 'Account', scope),
      (ar ? 'الفترة' : 'Period', range == null ? (ar ? 'كل التواريخ' : 'All dates') : batchRangeLabel(range)),
      (ar ? 'عدد الدفعات' : 'Batches', '${rows.length}'),
      (ar ? 'وقت التصدير (بغداد)' : 'Exported (Baghdad)', Formatters.dateTime(Formatters.baghdad(DateTime.now()))),
    ],
  );
}

/// Opens the date-range picker on Baghdad's calendar (default: today).
Future<DateTimeRange?> pickBatchRange(BuildContext context, DateTimeRange? current) {
  final now = Formatters.baghdad(DateTime.now());
  final today = DateTime(now.year, now.month, now.day);
  return showDateRangePicker(
    context: context,
    firstDate: DateTime(2025),
    lastDate: today,
    initialDateRange: current ?? DateTimeRange(start: today, end: today),
  );
}
