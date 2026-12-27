import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;
import 'package:inteshar/core/printing/print_job.dart';
import 'package:inteshar/core/printing/receipt_raster.dart';
import 'package:inteshar/features/inventory/domain/voucher_template.dart';

/// PROD-057: the receipt of a top-up or a bundle. It has no code: the customer already has it on the number, which is
/// the largest line. HQ's printing template for the company gives the header, the footer and the logos; its PIN, its QR
/// and its «dial *133*…#» are for cards and never printed here.
Future<PrintJob> buildTopUpPrintJob({
  required VoucherTemplate template,
  required String shopName,
  required String itemName,

  /// As it is read out: `0770 000 0000`.
  required String number,

  /// The supplier's own number for the sale, in full: what HQ and Asiacell look it up by.
  required String reference,

  /// The sale's time, ready to print.
  required String soldAt,
  required bool bundle,
  required bool ar,
  img.Image? agentLogo,
  img.Image? companyLogo,
  String? companyName,
  int receiptNo = 0,
  bool cutAtEnd = false,
}) async {
  final g = Generator(PaperSize.mm58, await CapabilityProfile.load());
  String t(String arabic, String english) => ar ? arabic : english;

  final header = template.headerText.trim().isNotEmpty ? template.headerText.trim() : shopName.trim();
  final company = template.showCompanyName ? (companyName ?? '').trim() : '';
  final footer = template.footerText.trim();
  final done = bundle
      ? t('تم تفعيل الباقة على هذا الرقم', 'The bundle is active on this number')
      : t('تمت إضافة الرصيد إلى هذا الرقم', 'The credit is on this number');
  final numberLabel = t('رقم الزبون', "Customer's number");
  final receiptLabel = t('رقم العملية', 'Receipt #');
  final referenceLabel = t('المرجع', 'Reference');

  final blocks = <ReceiptBlock>[
    if (template.showAgentLogo && agentLogo != null) ImageBlock(agentLogo),
    TextBlock(header, fontSize: 26, weight: FontWeight.w800, padBottom: 4, maxLines: 2),
    if (shopName.trim().isNotEmpty && shopName.trim() != header) TextBlock(shopName.trim(), fontSize: 22, maxLines: 2),
    RuleBlock(),
    if (template.showCompanyLogo && companyLogo != null) ImageBlock(companyLogo),
    if (company.isNotEmpty) TextBlock(company, fontSize: 30, weight: FontWeight.w700, padBottom: 4),
    TextBlock(itemName, fontSize: 40, weight: FontWeight.w900, padBottom: 4),
    GapBlock(8),
    LabelValueBlock(numberLabel, number,
        labelSize: 24,
        valueSize: 44,
        valueWeight: FontWeight.w800,
        padBottom: 6,
        singleLineValue: true,
        minValueSize: 24,
        valueMono: true,
        framed: true),
    TextBlock(done, fontSize: 24, weight: FontWeight.w700, padBottom: 4),
    RuleBlock(),
    if (receiptNo > 0) TextBlock('$receiptLabel: $receiptNo', fontSize: 24, padBottom: 4, align: TextAlign.start),
    if (reference.isNotEmpty)
      LabelValueBlock(referenceLabel, reference,
          labelSize: 20, valueSize: 20, padBottom: 6, singleLineValue: true, minValueSize: 14, valueMono: true),
    TextBlock(soldAt, fontSize: 20),
    if (footer.isNotEmpty) ...[GapBlock(8), TextBlock(footer, fontSize: 24)],
  ];
  // Logos must be decoded into GPU images before layout can measure them.
  for (final b in blocks) {
    if (b is ImageBlock) await b.prepare();
  }
  final raster = await renderReceiptRaster(width: PaperSize.mm58.width, blocks: blocks);
  final receipt = (await escPosRaster(g, raster)).followedBy([...g.feed(2), if (cutAtEnd) ...g.cut()]);

  // For the printers that take a text and lay it out themselves.
  const rule = '--------------------------------';
  final text = [
    header,
    if (shopName.trim().isNotEmpty && shopName.trim() != header) shopName.trim(),
    rule,
    if (company.isNotEmpty) company,
    itemName,
    '$numberLabel: $number',
    done,
    rule,
    if (receiptNo > 0) '$receiptLabel: $receiptNo',
    if (reference.isNotEmpty) '$referenceLabel: $reference',
    soldAt,
    if (footer.isNotEmpty) ...['', footer],
  ].join('\n');

  return PrintJob(bytes: receipt.link, serviceBytes: receipt.service, text: text);
}
