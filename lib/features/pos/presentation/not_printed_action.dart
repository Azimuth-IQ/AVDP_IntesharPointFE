import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/error_mapper.dart';
import 'package:inteshar/core/logging/client_log_reporter.dart';
import 'package:inteshar/core/printing/printer_service.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart';
import 'package:inteshar/features/inventory/domain/print_operation.dart';
import 'package:inteshar/features/pos/application/print_check.dart';
import 'package:inteshar/shared/widgets/design_system.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';
import 'package:inteshar/shared/widgets/sheet_frame.dart';

/// After a print: a short note, nothing to tap. PROD-176 (Ahmed, 28 Dec 2026): it carried «ما طلع الوصل؟» for a minute
/// after every single print (PROD-094/095); that is on the printer page now ([openReceiptNotOut]).
void showPrintedSnack(ScaffoldMessengerState messenger, String message) {
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 2)));
}

/// PROD-094 (owner, 10 Dec): «the ability to correctly identify non-printed vouchers». On a Bluetooth route the app
/// only knows the printer TOOK the receipt, not that paper came out (a ROVOO showed «تمت الطباعة» with nothing on
/// paper). The cashier picks the sale among the last receipts, confirms, and it is recorded as NOT printed (it appears
/// under «غير المطبوعة» and in HQ's reports, ready to reprint); the printer gets a Printer Doctor check whose result
/// reaches the server log (PROD-095).
Future<void> openReceiptNotOut(BuildContext context, {required ProductRepository repo, required PrinterService printer}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ReceiptNotOutSheet(repo: repo, printer: printer),
    );

class _ReceiptNotOutSheet extends StatefulWidget {
  final ProductRepository repo;
  final PrinterService printer;
  const _ReceiptNotOutSheet({required this.repo, required this.printer});

  @override
  State<_ReceiptNotOutSheet> createState() => _ReceiptNotOutSheetState();
}

class _ReceiptNotOutSheetState extends State<_ReceiptNotOutSheet> {
  /// Null while loading.
  List<PrintOperation>? _receipts;
  Object? _error;

  /// The sale being recorded.
  String? _busyId;

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _receipts = null;
      _error = null;
    });
    try {
      final sales = await widget.repo.printOperations(size: 30);
      if (!mounted) return;
      // Only what the app believes went to paper: a failed print is under «غير المطبوعة» already, a copied one never
      // had a receipt, and a sale still waiting for its supplier has nothing to print yet.
      setState(() => _receipts = [for (final op in sales) if (op.printed && !op.copied && !op.waiting) op].take(10).toList());
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _notOut(PrintOperation op) async {
    final ar = _ar;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final sure = await showDialog<bool>(
      context: context,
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
    if (sure != true || !mounted) return;
    setState(() => _busyId = op.id);
    final ok = await markNotPrinted(widget.repo, [op.id]);
    // PROD-101: a receipt that did not come out makes the print check due now (it runs on the sale screen).
    unawaited(PrintCheckStore.markNotOut());
    unawaited(reportReceiptNotOut(widget.printer, [op.id]));
    if (mounted) navigator.pop();
    if (messenger.mounted) {
      messenger.showSnackBar(SnackBar(
        content: Text(ok
            ? (ar
                ? 'تسجّل «غير مطبوع» — تلكاه بالتقارير تحت «غير المطبوعة» وتكدر تعيد طباعته'
                : 'Recorded as not printed — find it in Reports under «Not printed» to reprint')
            : (ar ? 'ما انحفظ، حاول مرة ثانية' : 'Could not record it, try again')),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = _ar;
    final cs = Theme.of(context).colorScheme;
    final receipts = _receipts;
    return SheetFrame(
      title: ar ? 'ما طلع الوصل؟' : 'The receipt did not come out?',
      subtitle: ar ? 'اختر البيع من آخر الوصولات' : 'Pick the sale among the last receipts',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[
            Text(friendlyError(_error, context), style: IntesharType.sans(13, color: cs.onSurfaceVariant)),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(onPressed: _load, child: Text(ar ? 'إعادة المحاولة' : 'Try again')),
            ),
          ] else if (receipts == null)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
          else if (receipts.isEmpty)
            Text(
              ar
                  ? 'ماكو وصل مطبوع بآخر المبيعات. البيع اللي ما انطبع تلكاه بالتقارير تحت «غير المطبوعة».'
                  : 'None of the last sales has a printed receipt. One that failed to print is in Reports under «Not printed».',
              style: IntesharType.sans(13, color: cs.onSurfaceVariant),
            )
          else
            for (final op in receipts) _receipt(op, cs),
        ],
      ),
    );
  }

  Widget _receipt(PrintOperation op, ColorScheme cs) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: InkCard(
          key: ValueKey('receipt-${op.id}'),
          density: CardDensity.dense,
          onTap: _busyId == null ? () => _notOut(op) : null,
          child: Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    op.productName.isEmpty ? op.sku : op.productName,
                    textDirection: readingDirection(op.productName),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IntesharType.sans(14, color: cs.onSurface, w: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (op.receiptNo > 0) '#${op.receiptNo}',
                      Formatters.baghdadIso(op.createdAt),
                      if (op.soldPrice != null) Formatters.iqdOf(context, op.soldPrice),
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IntesharType.sans(12, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (_busyId == op.id)
              const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
            else
              Icon(Icons.chevron_right, size: 18, color: cs.onSurfaceVariant),
          ]),
        ),
      );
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
