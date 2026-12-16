import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/inventory/domain/voucher_template.dart';

/// PROD-093 (Ahmed, 9 + 13 Dec): the receipt QR must dial `*133*PIN#` — the dialer opened with the stars gone.
void main() {
  test('the form Ahmed confirmed on a phone is kept as it is', () {
    expect(repairTelLink('tel:%2a133%2a70418823%23'), 'tel:%2a133%2a70418823%23');
  });

  test('raw stars and hash become %2A and %23, and the colon is added', () {
    expect(repairTelLink('tel*133*70418823#'), 'tel:%2A133%2A70418823%23');
    expect(repairTelLink('tel:*133*70418823#'), 'tel:%2A133%2A70418823%23');
    expect(repairTelLink('TEL:*101*5#'), 'tel:%2A101%2A5%23');
  });

  test('spaces in the PIN are dropped from a phone link', () {
    expect(repairTelLink('tel:133 7041 8823 1907%23'), 'tel:13370418823 1907%23'.replaceAll(' ', ''));
  });

  test('running it twice changes nothing', () {
    final once = repairTelLink('tel*133*7041#');
    expect(repairTelLink(once), once);
  });

  test('anything that is not a phone link is left alone', () {
    expect(repairTelLink('*133*70418823#'), '*133*70418823#');
    expect(repairTelLink('https://example.com/a*b#c'), 'https://example.com/a*b#c');
    expect(repairTelLink('telegram:x'), 'telegram:x');
  });

  test('the template builds the repaired link from the PIN', () {
    const t = VoucherTemplate(qrEnabled: true, qrSource: 'PIN', qrPrefix: 'tel*133*', qrSuffix: '#');
    expect(t.qrPayload(pin: '70418823', serial: 's'), 'tel:%2A133%2A70418823%23');
  });
}
