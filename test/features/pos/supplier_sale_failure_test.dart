import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/features/pos/domain/sale_error.dart';

void main() {
  PosSaleFailure classify(String message, int status, {bool ar = true}) =>
      posSaleFailure(ApiException(message, status), ar: ar, friendly: message);

  test('an unconfirmed supplier sale is "outcome unknown" and warns not to sell it again', () {
    final f = classify('SALE_PROCESSING — the supplier has not confirmed this sale yet.', 202);
    expect(f.outcomeUnknown, isTrue);
    expect(f.detail, contains('لا تبع البطاقة مرة ثانية'));
  });

  test('a Nojoom balance too low says nothing was sold, and who to ask', () {
    final low = classify("NOJOOM_BALANCE_LOW — this account's Nojoom balance cannot cover this card. Ask your agent for more.", 402);
    expect(low.outcomeUnknown, isFalse);
    expect(low.headline, contains('رصيد نجوم'));
    expect(low.detail, contains('لم تُبَع أي بطاقة'));
    expect(low.detail, contains('وكيلك'));
  });

  test('a card HQ has not put on sale is a definite no', () {
    final f = classify('NOT_ON_SALE — this card is not on sale yet', 409);
    expect(f.outcomeUnknown, isFalse);
    expect(f.headline, contains('غير معروضة'));
  });

  test('definite supplier answers are never "maybe sold"', () {
    for (final m in ['OUT_OF_STOCK — none left', 'SUPPLIER_FAILED — could not', 'SUPPLIER_OFF — off', 'SALE_FAILED — refunded']) {
      expect(classify(m, 409).outcomeUnknown, isFalse, reason: m);
    }
  });

  test('BeIN subscriber problems say nothing was sold, and pass on BeIN\'s reason', () {
    final missing = classify('SUBSCRIBER_REQUIRED — Enter the subscriber\'s first and last name', 400);
    expect(missing.outcomeUnknown, isFalse);
    expect(missing.headline, contains('BeIN'));

    final rejected = classify(
        'SUBSCRIBER_REJECTED — BeIN Connect did not accept the subscriber: Invalid phone number. Nothing was charged.', 409);
    expect(rejected.outcomeUnknown, isFalse);
    expect(rejected.detail, contains('لم تُبَع أي بطاقة'));
    expect(rejected.detail, contains('(Invalid phone number)'));

    expect(classify('BEIN_UNAVAILABLE — BeIN Connect is not answering.', 503).outcomeUnknown, isFalse,
        reason: 'the province list failing is not a sale in doubt');
  });

  test('English copy is used when the app is in English', () {
    expect(classify('OUT_OF_STOCK — none left', 409, ar: false).headline, 'The supplier has run out of this card.');
  });

  test('ordinary sale errors keep their old handling', () {
    final f = classify('Insufficient withdrawal limit to sell this voucher', 402);
    expect(f.headline, 'Insufficient withdrawal limit to sell this voucher');
    expect(classify('boom', 503).outcomeUnknown, isTrue);
  });
}
