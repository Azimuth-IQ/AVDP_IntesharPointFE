import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:inteshar/core/printing/escpos_builder.dart';
import 'package:inteshar/core/printing/print_job.dart';
import 'package:inteshar/core/printing/printer_service.dart';
import 'package:inteshar/core/printing/printer_target.dart';
import 'package:inteshar/core/printing/receipt_raster.dart';
import 'package:inteshar/features/inventory/domain/voucher_template.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-124 (owner, 19 Dec, an Asiacell 5,000 card on a ROVOO): the shop logo, the company logo, the card name, the QR
/// and the expiry line each came out «broken with a white stripe in the middle and the rest shifted below».
///
/// Cause: before every picture command the print library sends `FS .` (1C 2E), which the ROVOO print service prints as
/// a line of text. With the receipt in strips (PROD-100) that line came out before every strip.
///
/// The rules proved here:
///  - a receipt's bytes are `ESC a 1`, picture commands back to back, the paper feed — nothing else;
///  - a built-in print service gets the receipt as ONE picture, a printer on a link gets strips of the same pixels;
///  - a strip ends in white space, so a QR, a logo or a line of text stays in one strip.

/// A receipt's bytes taken apart. Fails the test when anything stands before or between the picture commands.
({List<int> heights, List<int> pixels, int widthBytes, List<int> tail}) takeApart(List<int> b) {
  expect(b.take(3), [0x1B, 0x61, 0x31], reason: 'starts with ESC a 1 (centre)');
  var i = 3;
  final heights = <int>[];
  final pixels = <int>[];
  var wb = 0;
  while (i + 8 <= b.length && b[i] == 0x1D && b[i + 1] == 0x76 && b[i + 2] == 0x30) {
    wb = b[i + 4] | (b[i + 5] << 8);
    final h = b[i + 6] | (b[i + 7] << 8);
    heights.add(h);
    pixels.addAll(b.sublist(i + 8, i + 8 + wb * h));
    i += 8 + wb * h;
  }
  return (heights: heights, pixels: pixels, widthBytes: wb, tail: b.sublist(i));
}

/// Row [r] of [pixels] has no dot.
bool blankRow(List<int> pixels, int wb, int r) => pixels.sublist(r * wb, (r + 1) * wb).every((x) => x == 0);

Future<PrintJob> voucher({bool qr = true}) => buildVoucherPrintJob(
      template: VoucherTemplate(
        qrEnabled: qr,
        qrPrefix: 'tel:%2a133%2a',
        qrSuffix: '%23',
        showAgentLogo: false,
        showCompanyLogo: false,
        showCompanyName: true,
        footerText: 'شكراً لتعاملكم معنا',
      ),
      headerFallback: 'انتشار',
      shopName: 'اسواق الرافدين',
      productName: 'Asiacell 5000',
      price: '5,000 IQD',
      serial: '10317061784',
      pin: '1234 5678 9012 34',
      timestamp: DateTime(2026, 12, 19, 11, 30),
      companyName: 'اسيا سيل',
      expiry: '2027-12-31',
      receiptNo: 42,
      labelSerial: 'الرقم التسلسلي',
      labelPin: 'الرقم السري',
      labelExpiry: 'تاريخ الانتهاء',
      labelReceiptNo: 'رقم الوصل',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PROD-124 — nothing is sent before a picture strip or between two', () {
    test('the library alone puts FS . before every picture command — the line the ROVOO printed', () async {
      final g = Generator(PaperSize.mm58, await CapabilityProfile.load());
      final white = img.Image(width: 384, height: 10);
      img.fill(white, color: img.ColorRgb8(255, 255, 255));
      for (var n = 0; n < 2; n++) {
        final cmd = g.imageRaster(white);
        final at = [for (var i = 0; i + 2 < cmd.length; i++) if (cmd[i] == 0x1D && cmd[i + 1] == 0x76 && cmd[i + 2] == 0x30) i].first;
        expect(cmd.sublist(at - 2, at), [0x1C, 0x2E], reason: 'call ${n + 1}: FS . right before GS v 0');
      }
    });

    test('a voucher: ESC a 1, pictures back to back, the paper feed — in strips and as one picture', () async {
      final job = await voucher();
      final link = takeApart(job.bytes);
      final service = takeApart(job.serviceBytes);
      expect(link.tail, [0x1B, 0x64, 0x02], reason: 'only the paper feed after the last strip');
      expect(service.tail, [0x1B, 0x64, 0x02]);
      expect(link.heights.length, greaterThan(2), reason: 'a printer on a link gets strips');
      expect(service.heights, hasLength(1), reason: 'a print service gets one picture');
      expect(link.widthBytes, 48);
      expect(service.widthBytes, 48);
      // No 1C 2E pair outside picture data: the bytes that are not pixels are only the headers checked above.
      expect(job.bytes.length, 3 + link.heights.length * 8 + link.pixels.length + 3);
      expect(job.serviceBytes.length, 3 + 8 + service.pixels.length + 3);
    });

    test('the strips are the same pixels as the one picture', () async {
      final job = await voucher();
      final link = takeApart(job.bytes);
      final service = takeApart(job.serviceBytes);
      expect(link.heights.reduce((a, b) => a + b), service.heights.single);
      expect(listEquals(link.pixels, service.pixels), isTrue);
    });

    test('the test slip and a job with one form only', () async {
      final slip = await buildTestPrintJob();
      expect(takeApart(slip.serviceBytes).heights, hasLength(1));
      expect(takeApart(slip.bytes).tail, [0x1B, 0x64, 0x02]);
      const plain = PrintJob(bytes: [27, 64, 65, 10], text: 'A');
      expect(plain.serviceBytes, plain.bytes);
      expect(const PrintJob.escPos([1, 2, 3]).serviceBytes, [1, 2, 3]);
    });
  });

  group('PROD-124 — a strip ends in white space', () {
    test('a voucher with a QR: every strip ends between two parts, none is taller than the limit', () async {
      final job = await voucher();
      final link = takeApart(job.bytes);
      final wb = link.widthBytes;
      var row = 0;
      for (final h in link.heights.take(link.heights.length - 1)) {
        row += h;
        for (var r = row - rasterCutMargin; r < row + rasterCutMargin; r++) {
          expect(blankRow(link.pixels, wb, r), isTrue, reason: 'cut at row $row: row $r carries ink');
        }
      }
      expect(link.heights.every((h) => h <= rasterStripMaxRows), isTrue, reason: '${link.heights}');
    });

    test('the QR stays in one strip', () async {
      // The QR is the tallest part without white space inside (its squares are 1 row apart): with it the receipt
      // needs a strip taller than the usual 128 rows; without it no strip does.
      final withQr = takeApart((await voucher()).bytes).heights;
      expect(withQr.any((h) => h > rasterStripRows), isTrue, reason: '$withQr');
    });

    List<int> cuts(int rows, bool Function(int) ink) => rasterStripCuts(rows, (r) => !ink(r));

    test('white paper: 128, 128 and the rest, as before', () {
      expect(cuts(300, (_) => false), [128, 256, 300]);
      expect(cuts(100, (_) => false), [100]);
      expect(cuts(128, (_) => false), [128]);
    });

    test('ink across row 128: the cut moves to the nearest white space', () {
      // Rows 120–140 carry ink. Before it the last clean cut is 118 (rows 116–119 white), after it 143.
      expect(cuts(300, (r) => r >= 120 && r <= 140).first, 118);
      // Rows 100–131: the white space after it (134) is nearer than the one before it (98).
      expect(cuts(300, (r) => r >= 100 && r <= 131).first, 134);
    });

    test('a QR-like part (ink with single white rows) is never cut, though it is taller than 128 rows', () {
      // Ink on rows 100–263 with every fifth row white, like the gaps between a QR's squares.
      bool ink(int r) => r >= 100 && r <= 263 && (r - 100) % 5 != 4;
      final c = cuts(420, ink);
      expect(c.first, 98, reason: 'cut just above it');
      expect(c[1], 266, reason: 'and just below it: one strip of 168 rows holds all of it');
      expect(c.where((x) => x > 100 && x < 264), isEmpty);
    });

    test('a part taller than the limit with no white inside is cut at 128 rows, as every strip was before', () {
      final c = cuts(700, (r) => r >= 50 && r <= 500);
      expect(c.first, 48);
      expect(c[1], 48 + rasterStripRows);
      expect(c.last, 700);
      for (var i = 1; i < c.length; i++) {
        expect(c[i] - c[i - 1], lessThanOrEqualTo(rasterStripMaxRows));
      }
    });

    test('the cuts always cover the picture, in order, whatever is on it', () {
      for (final seed in [1, 7, 23, 99, 1234]) {
        var x = seed;
        final ink = List<bool>.generate(1500, (_) {
          x = (x * 1103515245 + 12345) & 0x7fffffff;
          return x % 3 != 0;
        });
        // Long white gaps here and there.
        for (var r = 0; r < 1500; r++) {
          if ((r ~/ 37) % 4 == 0) ink[r] = false;
        }
        final c = rasterStripCuts(1500, (r) => !ink[r]);
        expect(c.last, 1500);
        var prev = 0;
        for (final cut in c) {
          expect(cut, greaterThan(prev));
          expect(cut - prev, lessThanOrEqualTo(rasterStripMaxRows));
          prev = cut;
        }
      }
    });
  });

  group('PROD-124 — a built-in print service gets one picture, a link gets the strips', () {
    const sunmi = MethodChannel('inteshar/sunmi_printer');
    const centerm = MethodChannel('inteshar/centerm_printer');
    const spp = MethodChannel('inteshar/spp_printer');
    const rovo = MethodChannel('inteshar/rovo_printer');
    const usb = MethodChannel('inteshar/usb_printer');
    const perms = MethodChannel('flutter.baseflow.com/permissions/methods');
    const job = PrintJob(bytes: [1, 2, 3, 4], serviceBytes: [9, 9], text: 'A');

    late Map<String, List<int>> sent;
    late bool centermRefuses;
    late TestDefaultBinaryMessenger m;

    List<int> bytesOf(MethodCall c) => List<int>.from((c.arguments as Map)['bytes'] as Uint8List);

    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      SharedPreferences.setMockInitialValues({});
      sent = {};
      centermRefuses = false;
      m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      m.setMockMethodCallHandler(sunmi, (c) async {
        if (c.method == 'isAvailable') return true;
        if (c.method == 'printRaw') sent['sunmi'] = bytesOf(c);
        return true;
      });
      m.setMockMethodCallHandler(centerm, (c) async {
        if (c.method == 'isAvailable') return true;
        if (c.method == 'printRaw') {
          if (centermRefuses) throw PlatformException(code: 'PRINT_FAIL', message: 'centerm: refused 76');
          sent['centerm'] = bytesOf(c);
          return 'centerm';
        }
        return null;
      });
      m.setMockMethodCallHandler(spp, (c) async {
        switch (c.method) {
          case 'adapterState':
            return 'on';
          case 'isSupported':
            return true;
          case 'bondedDevices':
            return [
              {'address': '00:00:00:00:00:01', 'name': 'Bluetooth Printer', 'isPrinterClass': true},
            ];
          case 'writeOnce':
            sent['virtual-bt'] = bytesOf(c);
            return true;
        }
        return null;
      });
      m.setMockMethodCallHandler(perms, (c) async => c.method == 'checkPermissionStatus' ? 1 : {});
      m.setMockMethodCallHandler(rovo, (c) async => c.method == 'isAvailable' ? false : null);
      m.setMockMethodCallHandler(usb, (c) async => null);
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      for (final c in [sunmi, centerm, spp, rovo, usb, perms]) {
        m.setMockMethodCallHandler(c, null);
      }
    });

    Future<PrinterService> on(PrinterTarget t) async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final svc = c.read(printerServiceProvider.notifier);
      await svc.use(t);
      return svc;
    }

    test('the ROVOO print service: one picture', () async {
      await (await on(PrinterTarget.centermInner)).send(job);
      expect(sent['centerm'], [9, 9]);
      expect(sent.containsKey('virtual-bt'), isFalse);
    });

    test('the Sunmi print service: one picture', () async {
      await (await on(PrinterTarget.sunmiInner)).send(job);
      expect(sent['sunmi'], [9, 9]);
    });

    test('the ROVOO service refuses → the virtual Bluetooth printer gets the strips', () async {
      centermRefuses = true;
      await (await on(PrinterTarget.centermInner)).send(job);
      expect(sent['virtual-bt'], [1, 2, 3, 4]);
    });
  });
}
