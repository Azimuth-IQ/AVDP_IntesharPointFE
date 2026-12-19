import 'dart:io';

import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:inteshar/core/printing/print_job.dart';
import 'package:inteshar/core/printing/print_variant.dart';
import 'package:inteshar/core/printing/printer_errors.dart';
import 'package:inteshar/core/printing/printer_service.dart';
import 'package:inteshar/core/printing/printer_target.dart';
import 'package:inteshar/core/printing/receipt_raster.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-100 (11 Dec, printing by device): a Z91 printed metres of random characters (one 20–47 KB picture command, a
/// lost byte desynchronised the printer); «اسواق قتيبة» could not reach its built-in printer with Bluetooth off and got
/// a general failure. PROD-101: the print check switches a device to another way of printing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const spp = MethodChannel('inteshar/spp_printer');
  const centerm = MethodChannel('inteshar/centerm_printer');
  const rovo = MethodChannel('inteshar/rovo_printer');
  const perms = MethodChannel('flutter.baseflow.com/permissions/methods');
  const others = [MethodChannel('inteshar/sunmi_printer'), MethodChannel('inteshar/usb_printer')];
  const job = PrintJob(bytes: [27, 64, 66, 10], text: 'B');
  const virtualBt = '00:00:00:00:00:01';
  late List<MethodCall> calls;
  late TestDefaultBinaryMessenger m;
  late List<Map<String, Object>> bonded;
  late String radio;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferences.setMockInitialValues({});
    m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    calls = [];
    radio = 'on';
    bonded = [
      {'address': virtualBt, 'name': 'Bluetooth Printer', 'isPrinterClass': true},
    ];
    m.setMockMethodCallHandler(spp, (c) async {
      calls.add(c);
      switch (c.method) {
        case 'adapterState':
          return radio;
        case 'bondedDevices':
          return bonded;
        case 'writeOnce':
          return 'no-answer';
      }
      return true;
    });
    m.setMockMethodCallHandler(centerm, (c) async {
      calls.add(c);
      if (c.method == 'isAvailable') return true;
      if (c.method == 'printRaw') throw PlatformException(code: 'PRINT_FAIL', message: 'refused code 76');
      return null;
    });
    m.setMockMethodCallHandler(rovo, (c) async {
      calls.add(c);
      return c.method == 'isAvailable' ? true : null;
    });
    m.setMockMethodCallHandler(perms, (c) async => c.method == 'checkPermissionStatus' ? 1 : {});
    for (final o in others) {
      m.setMockMethodCallHandler(o, (c) async => c.method == 'isAvailable' ? false : null);
    }
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    for (final c in [spp, centerm, rovo, perms, ...others]) {
      m.setMockMethodCallHandler(c, null);
    }
  });

  List<String> sppCalls() => [
        for (final c in calls)
          if (['write', 'writeOnce'].contains(c.method))
            '${c.method}:${(c.arguments as Map)['address']}${(c.arguments as Map)['slow'] == true ? ':slow' : ''}',
      ];

  group('PROD-101 — the ways the check tries, best first', () {
    test('built-in head, nothing came out → kept link, then slow; random characters → slow first', () {
      expect(
          alternativeVariants(
              transport: PrinterTransport.centerm,
              current: PrintVariant.normal,
              answer: PrintCheckAnswer.noFeed,
              hasVirtualBt: true,
              vendorApp: true),
          [PrintVariant.steadyLink, PrintVariant.slowLink]);
      expect(
          alternativeVariants(
              transport: PrinterTransport.centerm,
              current: PrintVariant.normal,
              answer: PrintCheckAnswer.symbols,
              hasVirtualBt: true,
              vendorApp: true),
          [PrintVariant.slowLink, PrintVariant.steadyLink]);
    });

    test('built-in head without a virtual printer → only the maker\'s print app', () {
      expect(
          alternativeVariants(
              transport: PrinterTransport.centerm,
              current: PrintVariant.normal,
              answer: PrintCheckAnswer.noFeed,
              hasVirtualBt: false,
              vendorApp: true),
          [PrintVariant.vendorApp]);
    });

    test('PROD-104: cut short counts as lost bytes (slow first); blank and faint as nothing out', () {
      List<PrintVariant> ways(PrintCheckAnswer a) => alternativeVariants(
          transport: PrinterTransport.centerm,
          current: PrintVariant.normal,
          answer: a,
          hasVirtualBt: true,
          vendorApp: true);
      expect(ways(PrintCheckAnswer.cutShort), [PrintVariant.slowLink, PrintVariant.steadyLink]);
      expect(ways(PrintCheckAnswer.blank), [PrintVariant.steadyLink, PrintVariant.slowLink]);
      expect(ways(PrintCheckAnswer.faint), [PrintVariant.steadyLink, PrintVariant.slowLink]);
      expect(PrintCheckAnswer.values.where((a) => a.isPaperSide), [PrintCheckAnswer.blank, PrintCheckAnswer.faint]);
      expect(PrintCheckAnswer.values.where((a) => a.isGarbled), [PrintCheckAnswer.symbols, PrintCheckAnswer.cutShort]);
    });

    test('PROD-104: a Bluetooth LE printer gets the slow way', () {
      expect(
          alternativeVariants(
              transport: PrinterTransport.ble,
              current: PrintVariant.normal,
              answer: PrintCheckAnswer.symbols,
              hasVirtualBt: false,
              vendorApp: false),
          [PrintVariant.slowLink]);
    });

    test('Bluetooth printer → fresh link / slow; USB, network → nothing else to try', () {
      expect(
          alternativeVariants(
              transport: PrinterTransport.spp,
              current: PrintVariant.normal,
              answer: PrintCheckAnswer.noFeed,
              hasVirtualBt: false,
              vendorApp: false),
          [PrintVariant.freshLink, PrintVariant.slowLink]);
      for (final t in [PrinterTransport.usb, PrinterTransport.tcp, PrinterTransport.intent]) {
        expect(
            alternativeVariants(
                transport: t,
                current: PrintVariant.normal,
                answer: PrintCheckAnswer.noFeed,
                hasVirtualBt: true,
                vendorApp: true),
            isEmpty);
      }
    });

    test('a device already switched gets its own route back as the last option', () {
      expect(
          alternativeVariants(
              transport: PrinterTransport.spp,
              current: PrintVariant.slowLink,
              answer: PrintCheckAnswer.noFeed,
              hasVirtualBt: false,
              vendorApp: false),
          [PrintVariant.freshLink, PrintVariant.normal]);
    });
  });

  group('PROD-101 — a switched device prints the way the check kept', () {
    test('saved per printer; normal clears it', () async {
      const t = PrinterTarget(transport: PrinterTransport.spp, id: 'AA:BB:CC:DD:EE:FF', name: 'XP-58');
      expect(await PrintVariantStore.read(t), PrintVariant.normal);
      await PrintVariantStore.write(t, PrintVariant.slowLink);
      expect(await PrintVariantStore.read(t), PrintVariant.slowLink);
      expect(await PrintVariantStore.read(PrinterTarget.centermInner), PrintVariant.normal);
      await PrintVariantStore.write(t, PrintVariant.normal);
      expect(await PrintVariantStore.read(t), PrintVariant.normal);
    });

    test('Bluetooth printer kept on «slow» → every receipt goes out slowly on a fresh link', () async {
      const t = PrinterTarget(transport: PrinterTransport.spp, id: 'AA:BB:CC:DD:EE:FF', name: 'XP-58');
      await PrintVariantStore.write(t, PrintVariant.slowLink);
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final svc = c.read(printerServiceProvider.notifier);
      await svc.use(t);
      await svc.send(job);
      expect(sppCalls(), ['writeOnce:AA:BB:CC:DD:EE:FF:slow']);
    });

    test('built-in head tried «kept link» → one write to the virtual printer, the service is not asked', () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final svc = c.read(printerServiceProvider.notifier);
      await svc.use(PrinterTarget.centermInner);
      calls.clear();
      await svc.sendVia(job, PrintVariant.steadyLink);
      expect(sppCalls(), ['write:$virtualBt']);
      expect(calls.where((c) => c.method == 'printRaw'), isEmpty);
      expect(svc.recentTraces.last.route, 'steady-link');
    });

    test('unchanged without a check: built-in head → service refused → virtual printer, fresh link', () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final svc = c.read(printerServiceProvider.notifier);
      await svc.use(PrinterTarget.centermInner);
      await svc.send(job);
      expect(sppCalls(), ['writeOnce:$virtualBt']);
    });
  });

  group('PROD-100 — Bluetooth off on a built-in head', () {
    test('the cashier is told to switch Bluetooth on, not a general failure', () async {
      radio = 'off';
      bonded = [];
      m.setMockMethodCallHandler(rovo, (c) async => c.method == 'isAvailable' ? false : null);
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final svc = c.read(printerServiceProvider.notifier);
      await svc.use(PrinterTarget.centermInner);
      Object? error;
      try {
        await svc.send(job);
      } catch (e) {
        error = e;
      }
      expect(error, isA<PrinterBluetoothOff>());
      expect((error as PrinterBluetoothOff).off, isTrue);
      expect(printerErrorMessage(error, ar: true), contains('البلوتوث مطفي'));
      expect(printerErrorMessage(const PrinterBluetoothOff(off: false), ar: true), contains('الأجهزة القريبة'));
    });
  });

  group('PROD-100 — a receipt goes out as strips', () {
    List<int> heights(List<int> bytes) {
      final out = <int>[];
      for (var i = 0; i + 7 < bytes.length; i++) {
        if (bytes[i] == 0x1D && bytes[i + 1] == 0x76 && bytes[i + 2] == 0x30) {
          out.add(bytes[i + 6] | (bytes[i + 7] << 8));
          i += 7;
        }
      }
      return out;
    }

    test('300 rows → three picture commands of 128, 128 and 44 rows; a short slip stays one', () async {
      final profile = await CapabilityProfile.load();
      final g = Generator(PaperSize.mm58, profile);
      final tall = img.Image(width: 368, height: 300);
      img.fill(tall, color: img.ColorRgb8(255, 255, 255));
      expect(heights(escPosRasterStrips(g, tall)), [128, 128, 44]);
      expect(rasterStripRows, 128);
      final short = img.Image(width: 368, height: 100);
      expect(heights(escPosRasterStrips(g, short)), [100]);
    });

    test('the Bluetooth channel finishes a half-sent strip before sending again, and can send slowly', () {
      final kt = File('android/app/src/main/kotlin/com/example/inteshar/SppPrinterChannel.kt').readAsStringSync();
      expect(kt, contains('ByteArray(12800) + byteArrayOf(0x1B, 0x40)'));
      expect(kt, contains('if (needsResync) {'));
      expect('writeReceipt(bytes, slow)'.allMatches(kt).length, greaterThanOrEqualTo(3));
      expect(kt, contains('val slow = call.argument<Boolean>("slow") == true'));
      // The blank bytes cover the tallest strip of the widest 58 mm raster (48 bytes × 256 rows, PROD-124).
      expect(12800, greaterThanOrEqualTo(48 * rasterStripMaxRows));
    });
  });
}
