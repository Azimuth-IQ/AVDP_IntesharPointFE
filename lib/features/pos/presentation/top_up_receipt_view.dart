import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/printing/logo_loader.dart';
import 'package:inteshar/core/printing/print_queue.dart';
import 'package:inteshar/core/printing/printer_errors.dart';
import 'package:inteshar/core/printing/printer_service.dart';
import 'package:inteshar/core/printing/top_up_receipt.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart';
import 'package:inteshar/features/pos/domain/top_up.dart';
import 'package:inteshar/features/pos/presentation/print_queue_indicator.dart';
import 'package:inteshar/features/pos/presentation/printer_picker_page.dart';
import 'package:inteshar/features/pos/presentation/printer_status_chip.dart';
import 'package:inteshar/shared/widgets/brand_cta.dart';
import 'package:inteshar/shared/widgets/own_direction_text.dart';

/// PROD-057: what the customer received — the shop, the number, the item, the time and the sale's numbers — with
/// «طباعة الوصل» under it. On the screen after a sale, and again from «التقارير».
class TopUpReceiptView extends ConsumerStatefulWidget {
  final RevealResult sale;

  /// Baghdad time, ready to show and to print.
  final String soldAt;

  /// The receipt went to the printer.
  final VoidCallback onPrinted;

  /// The other button under «طباعة الوصل».
  final Widget second;

  const TopUpReceiptView({
    super.key,
    required this.sale,
    required this.soldAt,
    required this.onPrinted,
    required this.second,
  });

  @override
  ConsumerState<TopUpReceiptView> createState() => _TopUpReceiptViewState();
}

class _TopUpReceiptViewState extends ConsumerState<TopUpReceiptView> {
  bool _printing = false;
  String? _printError;

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';

  String get _shop => ref.read(authStateProvider).signedIn?.entity.meta.name ?? '';

  Future<void> _print() async {
    final ar = _ar;
    final sale = widget.sale;
    setState(() {
      _printing = true;
      _printError = null;
    });
    try {
      final template = sale.product.productDefinition.template;
      final job = await buildTopUpPrintJob(
        template: template,
        shopName: _shop,
        itemName: topUpName(sale),
        number: spokenNumber(sale.customerPhone ?? ''),
        reference: sale.product.serialNumber,
        soldAt: widget.soldAt,
        bundle: sale.isBundle,
        ar: ar,
        agentLogo: template.showAgentLogo ? await receiptLogoForPrinting(sale.agentLogoUrl) : null,
        companyLogo: template.showCompanyLogo ? await receiptLogoForPrinting(sale.companyLogoUrl) : null,
        companyName: sale.companyName,
        receiptNo: sale.receiptNo,
      );
      await ref.read(printQueueProvider).enqueue(job);
      final id = sale.operationId ?? '';
      if (id.isNotEmpty) {
        try {
          await ProductRepository(ref.read(apiClientProvider)).confirmPrint(id, printed: true);
        } catch (_) {
          // The customer has it either way: this only says that a receipt was printed.
        }
      }
      widget.onPrinted();
    } catch (e) {
      if (mounted) setState(() => _printError = printerErrorMessage(e, ar: ar));
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ar = _ar;
    final sale = widget.sale;
    final reference = sale.product.serialNumber;
    final printer = ref.watch(printerServiceProvider);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(IntesharRadii.md),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: Column(children: [
            if (_shop.isNotEmpty) TopUpLine(ar ? 'المتجر' : 'Shop', _shop),
            TopUpLine(ar ? 'الرقم' : 'Number', spokenNumber(sale.customerPhone ?? ''), digits: true),
            TopUpLine(ar ? 'النوع' : 'Type', topUpName(sale)),
            TopUpLine(ar ? 'التاريخ' : 'Date', widget.soldAt, digits: true),
            if (sale.receiptNo > 0) TopUpLine(ar ? 'رقم العملية' : 'Receipt #', '${sale.receiptNo}', digits: true),
            if (reference.isNotEmpty)
              TopUpLine(ar ? 'المرجع' : 'Reference', shortReference(reference), digits: true, last: true),
          ]),
        ),
        const SizedBox(height: 16),
        if (_printError != null) ...[
          Container(
            key: const ValueKey('top-up-print-failed'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: cs.errorContainer,
              borderRadius: BorderRadius.circular(IntesharRadii.md),
              border: Border.all(color: cs.error.withValues(alpha: 0.5)),
            ),
            child: Text(
              ar ? 'لم يُطبع الوصل، لكن البيع تم. $_printError' : 'The receipt was not printed, but the sale went through. $_printError',
              style: IntesharType.codec(size: 12.5, height: 1.4, w: FontWeight.w700, color: cs.onErrorContainer),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (!printer.isReady) ...[
          Center(child: PrinterStatusChip(state: printer, ar: ar, filled: true, maxWidth: 260)),
          TextButton(
            onPressed: () => Navigator.push<void>(context, MaterialPageRoute(builder: (_) => const PrinterPickerPage())),
            child: Text(printer.needsChoice ? (ar ? 'اختر الطابعة' : 'Choose a printer') : (ar ? 'ربط الطابعة' : 'Connect a printer')),
          ),
          const SizedBox(height: 4),
        ],
        const PrintQueueLine(),
        BrandCTAButton(
          key: const ValueKey('top-up-print'),
          label: _printing ? (ar ? 'جارٍ الطباعة…' : 'Printing…') : (ar ? 'طباعة الوصل' : 'Print the receipt'),
          loading: _printing,
          onPressed: _printing || !printer.hasPrinter ? null : _print,
        ),
        const SizedBox(height: 12),
        widget.second,
      ],
    );
  }
}

/// What was sold, by HQ's name for it.
String topUpName(RevealResult sale) {
  final name = (sale.categoryName ?? '').trim();
  return name.isNotEmpty ? name : sale.product.productDefinition.name;
}

/// The receipt as a text to share.
String topUpShareText(RevealResult sale, {required String soldAt, required String shop, required bool ar}) => [
      if ((sale.companyName ?? '').trim().isNotEmpty) sale.companyName!.trim(),
      topUpName(sale),
      '${ar ? 'رقم الزبون' : "Customer's number"}: ${spokenNumber(sale.customerPhone ?? '')}',
      if (sale.receiptNo > 0) '${ar ? 'رقم العملية' : 'Receipt #'}: ${sale.receiptNo}',
      if (sale.product.serialNumber.isNotEmpty) '${ar ? 'المرجع' : 'Reference'}: ${sale.product.serialNumber}',
      soldAt,
      if (shop.isNotEmpty) shop,
    ].join('\n');

/// «الرقم … 0770 000 0000»: a label and its value, with a hairline under it.
class TopUpLine extends StatelessWidget {
  final String label;
  final String value;

  /// A number, a date or a reference: read from the left in either language.
  final bool digits;
  final bool last;
  const TopUpLine(this.label, this.value, {super.key, this.digits = false, this.last = false});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final style = IntesharType.codec(size: 15, w: FontWeight.w800, color: cs.onSurface);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: last ? null : BoxDecoration(border: Border(bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: IntesharType.codec(size: 14, w: IntesharWeight.semibold, color: cs.onSurfaceVariant)),
          const SizedBox(width: 14),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: digits
                  ? Text(value, textDirection: TextDirection.ltr, style: style)
                  : OwnDirectionText(value,
                      style: style,
                      textAlign: Directionality.of(context) == TextDirection.rtl ? TextAlign.left : TextAlign.right),
            ),
          ),
        ],
      ),
    );
  }
}
