import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/printing/escpos_builder.dart';
import 'package:inteshar/core/printing/printer_device_info.dart';
import 'package:inteshar/core/printing/transports/spp_printer.dart';
import 'package:inteshar/features/pos/application/print_check.dart';

/// PROD-104 (owner, 13 Dec: «let us have a more clear vision»): what the print check now sends and prints, beyond the
/// flow tested in prod_101_print_check_test.dart.
void main() {
  test('the plain-text slip: printer text only — no picture, no Arabic, short', () {
    final job = buildTextTestJob();
    expect(job.bytes.take(2), [0x1B, 0x40]); // reset
    expect(job.bytes.every((b) => b < 0x80), isTrue); // plain ASCII
    expect(job.bytes, isNot(contains(0x1D))); // no GS command, so no raster picture
    expect(String.fromCharCodes(job.bytes), contains('INTESHAR TEXT TEST'));
    expect(job.bytes.length, lessThan(100));
    expect(job.hasText, isTrue); // the maker's print app can take it too
  });

  test('paired devices: printers are named, the cashier\'s own devices are only counted', () {
    final summary = pairedSummary(const [
      SppDevice(address: '00:00:00:00:00:01', name: 'Bluetooth Printer', isPrinterClass: true, type: 'classic'),
      SppDevice(address: 'DC:0D:51:37:2F:3A', name: 'MTP-II_6A69', type: 'dual'),
      SppDevice(address: '66:11:22:33:44:55', name: 'ZCSPrint'),
      SppDevice(address: '11:22:33:44:55:66', name: "Ali's AirPods", type: 'classic'),
      SppDevice(address: '22:33:44:55:66:77', name: 'Toyota Camry', type: 'dual'),
    ]);
    expect(summary['printers'], [
      'Bluetooth Printer 00:00:00:00:00:01 classic',
      'MTP-II_6A69 DC:0D:51:37:2F:3A dual',
      'ZCSPrint 66:11:22:33:44:55 unknown',
    ]);
    expect(summary['others'], 2);
    expect(jsonEncode(summary), isNot(contains('AirPods')));
  });

  group('the report fits what the server keeps (4,000 characters)', () {
    Map<String, Object?> big() => {
          'reason': 'update',
          'firstOk': false,
          'anyOk': false,
          'attempts': [for (var i = 0; i < 5; i++) {'variant': 'normal', 'step': 'again', 'answer': 'symbols'}],
          'doctor': {'answer': 'printer did not answer', 'ask': {'raw': 'x' * 900}},
          'device': {'battery': 14, 'paired': {'printers': ['y' * 900], 'others': 3}},
          'recentPrints': [for (var i = 0; i < 4; i++) {'route': 'r' * 400}],
        };

    test('a short report goes as it is', () {
      final r = {'reason': 'daily', 'firstOk': true, 'recentPrints': []};
      expect(fitPrintCheckReport(r), jsonEncode(r));
    });

    test('a long one drops the least useful parts first and stays valid JSON', () {
      final out = fitPrintCheckReport(big());
      expect(out.length, lessThanOrEqualTo(printCheckReportLimit));
      final r = jsonDecode(out) as Map<String, dynamic>;
      expect(r.containsKey('recentPrints'), isFalse);
      expect(r['attempts'], hasLength(5)); // the answers always stay
      expect(r['device']['battery'], 14);
    });

    test('in order: last receipts, then the raw status reply, then the paired list', () {
      final r = jsonDecode(fitPrintCheckReport(big(), limit: 1500)) as Map<String, dynamic>;
      expect(r.containsKey('recentPrints'), isFalse);
      expect((r['doctor'] as Map).containsKey('ask'), isFalse);
      expect((r['doctor'] as Map)['answer'], 'printer did not answer');
      expect((r['device'] as Map).containsKey('paired'), isTrue);
    });
  });
}
