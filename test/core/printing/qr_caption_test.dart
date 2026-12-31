import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/printing/escpos_builder.dart';
import 'package:inteshar/features/inventory/domain/voucher_template.dart';

/// PROD-022 (client photos, 2026-11-21 12:54: «يظهر الكود مرتين»): the receipt printed the PIN,
/// then the QR, then the QR's content under it — the PIN again — in every category.
/// PROD-184 (the client, 30 Dec): with «Show PIN» off the code still stood under the QR; on «Account» cards it is a link of
/// four lines. HQ switched it off, so nothing stands there.
void main() {
  const pin = '3002727956077715';
  const serial = '26041919843328';

  group('the line under the QR', () {
    test('default template (PIN shown, QR of the PIN, no instructions) → nothing', () {
      expect(qrCaption(const VoucherTemplate()), isNull);
    });

    test('a dial-code QR (*133*PIN#) is still the PIN → nothing', () {
      expect(qrCaption(const VoucherTemplate(qrPrefix: '*133*', qrSuffix: '#')), isNull);
    });

    test('HQ wrote redeem instructions → the instructions', () {
      const t = VoucherTemplate(redeemInstructions: ' لغرض التعبئة اتصل على 333 ');
      expect(qrCaption(t), 'لغرض التعبئة اتصل على 333');
    });

    test('HQ hides the PIN → it is nowhere on the paper, only in the QR', () {
      expect(qrCaption(const VoucherTemplate(showPin: false)), isNull);
      expect(qrCaption(const VoucherTemplate(showPin: false, redeemInstructions: '  ')), isNull);
      expect(qrCaption(const VoucherTemplate(showPin: false, redeemInstructions: 'امسح الرمز')), 'امسح الرمز');
    });

    test('a QR of the serial, shown or not → nothing', () {
      expect(qrCaption(const VoucherTemplate(qrSource: 'SERIAL')), isNull);
      expect(qrCaption(const VoucherTemplate(qrSource: 'SERIAL', showSerial: false)), isNull);
    });
  });

  test('the text-only receipt (vendor printers) carries the PIN once', () {
    final text = buildVoucherReceiptText(
      template: const VoucherTemplate(),
      headerFallback: 'POS',
      shopName: 'العقل 1',
      productName: 'Asiacell 1000',
      price: '1,000',
      serial: serial,
      pin: pin,
      timestamp: DateTime(2026, 11, 21, 12, 54),
    );
    expect(pin.allMatches(text).length, 1);
  });

  test('a printer that takes only text draws no QR: the code stays there, or the customer gets none', () {
    final text = buildVoucherReceiptText(
      template: const VoucherTemplate(showPin: false),
      headerFallback: 'POS',
      shopName: 'العقل 1',
      productName: 'Account google',
      price: '1,000',
      serial: serial,
      pin: 'https://example.com/a/1',
      timestamp: DateTime(2026, 12, 30, 12, 33),
    );
    expect(text, contains('https://example.com/a/1'));
  });

  test('the sale screen and HQ\'s preview use the rule of the paper', () {
    final shop = File('lib/features/pos/presentation/pos_home_page.dart').readAsStringSync();
    expect(shop, contains('if (revealed && qrCaption(t) != null)'));
    expect(shop, isNot(contains('? t.redeemInstructions.trim() : t.qrPayload(')));
    final preview = File('lib/features/inventory/presentation/voucher_templates_page.dart').readAsStringSync();
    expect(preview, contains('if (qrCaption(template) case final line?)'));
    expect(preview, isNot(contains('qrValueAlreadyPrinted')));
  });
}
