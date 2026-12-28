import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/printing/printer_service.dart';

/// PROD-095 (11 Dec): what a report «ما طلع الوصل؟» says of the printer. How a cashier reports one: PROD-176's test.
void main() {
  group('the printer\'s own answer, in words', () {
    test('online with paper', () => expect(describeStatusReply(0x12, 0x12, null), 'printer online, paper OK'));
    test('paper out', () => expect(describeStatusReply(0x12, 0x72, null), 'printer online, NO PAPER'));
    test('paper near the end', () => expect(describeStatusReply(0x12, 0x1E, null), 'printer online, paper near the end'));
    test('offline', () => expect(describeStatusReply(0x1A, 0x12, null), startsWith('printer OFFLINE')));
    test('no answer', () => expect(describeStatusReply(-1, -1, null),
        'printer did not answer the status ask, no paper reading'));
    test('unreachable', () => expect(describeStatusReply(null, null, 'read failed'), contains('could not reach')));
  });
}
