import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/pos/domain/subscriber_phone.dart';

// The BeIN subscriber's phone goes to Nojoom as E.164. These are the same cases the
// server's LiveSaleSubscriberTest pins, so the form and the server agree on what a
// mobile number is.
void main() {
  test('an Iraqi mobile is accepted however it is typed', () {
    for (final typed in [
      '07701234567', '7701234567', '9647701234567', '+9647701234567', '009647701234567',
      '0770 123 4567', '0770-123-4567', '(0770) 123 4567', '٠٧٧٠١٢٣٤٥٦٧', '۰۷۷۰۱۲۳۴۵۶۷',
    ]) {
      expect(e164IraqiMobile(typed), '+9647701234567', reason: typed);
    }
  });

  test('anything else is refused', () {
    for (final typed in [
      null, '', '12345', '06701234567', '077012345678', '0770123456', '+1 770 123 4567',
      '0770x1234567', '07701234567+', '+44 7701 234567',
    ]) {
      expect(e164IraqiMobile(typed), isNull, reason: '$typed');
    }
  });
}
