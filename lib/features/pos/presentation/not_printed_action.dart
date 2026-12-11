import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:inteshar/app/router.dart' show rootNavigatorKey;
import 'package:inteshar/core/logging/client_log_reporter.dart';
import 'package:inteshar/core/printing/printer_service.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart';
import 'package:inteshar/features/pos/application/print_check.dart';

/// PROD-094 (owner, 10 Dec): «the ability to correctly identify non-printed vouchers». On a Bluetooth route the app
/// only knows the printer TOOK the receipt, not that paper came out (a ROVOO showed «تمت الطباعة» with nothing on
/// paper). So every «تمت الطباعة» carries «ما طلع الوصل؟»: the cashier confirms, the sale is recorded as NOT printed
/// (it appears under «غير المطبوعة» and in HQ's reports, ready to reprint), and the printer gets a Printer Doctor
/// check whose result reaches the server log (PROD-095).
///
/// PROD-095 (11 Dec): Flutter keeps a note WITH a button on screen until it is tapped — the 7 s timer was ignored, so
/// shops tapped «ما طلع الوصل؟» on a note an hour old just to clear it before the next sale, marking printed sales
/// «غير مطبوع». The note now closes by itself after a minute (the real taps came 30–55 s after the print), has a ✕,
/// is replaced by the next print's note, covers only the receipt just printed, and asks before recording.
void showPrintedSnack({
  required ScaffoldMessengerState messenger,
  required bool ar,
  required String message,
  required ProductRepository repo,
  required PrinterService printer,
  required List<String> operationIds,
}) {
  final ids = [for (final id in operationIds) if (id.isNotEmpty) id];
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(
    content: Text(message),
    persist: false,
    showCloseIcon: ids.isNotEmpty,
    duration: Duration(seconds: ids.isEmpty ? 2 : 60),
    action: ids.isEmpty
        ? null
        : SnackBarAction(
            label: ar ? 'ما طلع الوصل؟' : 'No paper?',
            onPressed: () => unawaited(_receiptNotOut(messenger: messenger, ar: ar, repo: repo, printer: printer, ids: ids)),
          ),
  ));
}

Future<void> _receiptNotOut({
  required ScaffoldMessengerState messenger,
  required bool ar,
  required ProductRepository repo,
  required PrinterService printer,
  required List<String> ids,
}) async {
  final nav = rootNavigatorKey.currentContext;
  if (nav != null) {
    final sure = await showDialog<bool>(
      context: nav,
      builder: (ctx) => AlertDialog(
        title: Text(ar ? 'الوصل ما طلع؟' : 'The receipt did not come out?'),
        content: Text(ar
            ? 'نسجّل البيع «غير مطبوع» حتى تعيد طباعته من «غير المطبوعة»، ونفحص الطابعة ونبعث النتيجة للدعم.'
            : 'The sale is recorded as not printed so you can reprint it from «Not printed»; the printer is checked and '
                'the result sent to support.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ar ? 'لا، طلع' : 'No, it printed')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ar ? 'ما طلع' : 'It did not')),
        ],
      ),
    );
    if (sure != true) return;
  }
  final ok = await markNotPrinted(repo, ids);
  // PROD-101: a receipt that did not come out makes the print check due now (it runs on the sale screen).
  unawaited(PrintCheckStore.markNotOut());
  if (messenger.mounted) {
    messenger.showSnackBar(SnackBar(
      content: Text(ok
          ? (ar
              ? 'تسجّل «غير مطبوع» — تلكاه بـ«غير المطبوعة» وتكدر تعيد طباعته'
              : 'Recorded as not printed — find it under «Not printed» to reprint')
          : (ar ? 'ما انحفظ، حاول مرة ثانية' : 'Could not record it, try again')),
    ));
  }
  unawaited(reportReceiptNotOut(printer, ids));
}

/// Records [ids] as not printed on the server. True when every one was recorded.
Future<bool> markNotPrinted(ProductRepository repo, List<String> ids) async {
  var ok = true;
  for (final id in ids) {
    try {
      await repo.confirmPrint(id, printed: false);
    } catch (_) {
      ok = false;
    }
  }
  return ok;
}

/// PROD-095: what the support team gets for every «ما طلع الوصل؟» — the sale, the last receipts this device sent (route,
/// printer, size, time, paper sensor, error) and a Printer Doctor check run right then. Lands in the server log as
/// `PrintNotOut` (message = one line, stack = the full JSON). Best-effort: never throws.
Future<void> reportReceiptNotOut(PrinterService printer, List<String> ids) async {
  try {
    final traces = printer.recentTraces;
    Map<String, Object?> doctor;
    try {
      doctor = await printer.diagnose().timeout(const Duration(seconds: 12));
    } catch (e) {
      doctor = {'error': '$e'};
    }
    final last = traces.isEmpty ? null : traces.last;
    final summary = [
      'Cashier: receipt did not come out — sale ${ids.join(',')}',
      if (last == null)
        'no receipt sent since the app opened'
      else
        'last print ${DateTime.now().difference(last.at).inSeconds}s ago via ${last.route} (${last.printer ?? '?'}), '
            '${last.bytes} bytes in ${last.ms} ms'
            '${last.paper != null ? ', paper sensor after it: ${last.paper}' : ''}'
            '${last.error != null ? ', error: ${last.error}' : ''}',
      'doctor: ${[
        for (final e in doctor.entries)
          if (e.key != 'ask') '${e.key}=${e.value}',
      ].join(', ')}',
    ].join(' | ');
    await ClientLogReporter.report(
      level: 'WARN',
      errorType: 'PrintNotOut',
      action: 'print:notOut',
      message: summary,
      stack: jsonEncode({
        'doctor': doctor,
        'recentPrints': [for (final t in traces.reversed.take(5)) t.toJson()],
      }),
    );
  } catch (_) {}
}
