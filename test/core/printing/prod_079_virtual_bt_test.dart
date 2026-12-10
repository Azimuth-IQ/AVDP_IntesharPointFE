import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/printing/print_job.dart';
import 'package:inteshar/core/printing/printer_service.dart';
import 'package:inteshar/core/printing/printer_target.dart';
import 'package:inteshar/core/printing/transports/spp_printer.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-079 (Printer Doctor 828053 / 830179, 9 Dec): on the ROVOO Android 12 units the print service v1.1.0 refuses
/// the ESC/POS call, but the maker's virtual Bluetooth printer («Bluetooth Printer» 00:00:00:00:00:01, always paired,
/// SDK §2.1) takes the same bytes. When every built-in route refuses, the receipt goes there.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const centerm = MethodChannel('inteshar/centerm_printer');
  const spp = MethodChannel('inteshar/spp_printer');
  const rovo = MethodChannel('inteshar/rovo_printer');
  const perms = MethodChannel('flutter.baseflow.com/permissions/methods');
  const others = [MethodChannel('inteshar/sunmi_printer'), MethodChannel('inteshar/usb_printer')];
  const job = PrintJob(bytes: [27, 64, 65, 10], text: 'A');

  late List<Map<String, dynamic>> written;
  late int centermCalls;
  late List<Map<String, Object>> bonded;
  late TestDefaultBinaryMessenger m;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferences.setMockInitialValues({});
    m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    written = [];
    centermCalls = 0;
    bonded = [
      {'address': '00:00:00:00:00:01', 'name': 'Bluetooth Printer', 'isPrinterClass': true},
    ];
    m.setMockMethodCallHandler(centerm, (c) async {
      if (c.method == 'isAvailable') return true;
      if (c.method == 'printRaw') {
        centermCalls++;
        throw PlatformException(code: 'PRINT_FAIL', message: 'No built-in route printed — centerm: refused 76');
      }
      return null;
    });
    m.setMockMethodCallHandler(spp, (c) async {
      switch (c.method) {
        case 'adapterState':
          return 'on';
        case 'bondedDevices':
          return bonded;
        case 'writeOnce':
          written.add(Map<String, dynamic>.from(c.arguments as Map));
          return true;
        case 'isSupported':
          return true;
      }
      return null;
    });
    m.setMockMethodCallHandler(perms, (c) async => c.method == 'checkPermissionStatus' ? 1 : {});
    m.setMockMethodCallHandler(rovo, (c) async => c.method == 'isAvailable' ? false : null);
    for (final o in others) {
      m.setMockMethodCallHandler(o, (c) async => null);
    }
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    for (final c in [centerm, spp, rovo, perms, ...others]) {
      m.setMockMethodCallHandler(c, null);
    }
  });

  Future<PrinterService> builtIn() async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final svc = c.read(printerServiceProvider.notifier);
    await svc.use(PrinterTarget.centermInner);
    return svc;
  }

  test('the service refuses → the same bytes go to the virtual Bluetooth printer', () async {
    final svc = await builtIn();
    await svc.send(job);
    expect(written, hasLength(1));
    expect(written.single['address'], '00:00:00:00:00:01');
    expect(written.single['bytes'], Uint8List.fromList(job.bytes));
  });

  test('once it printed, the next receipt goes straight there', () async {
    final svc = await builtIn();
    await svc.send(job);
    final before = centermCalls;
    await svc.send(job);
    expect(centermCalls, before, reason: 'no second refusal round-trip');
    expect(written, hasLength(2));
  });

  test('no virtual printer and no vendor app → the failure reaches the sale screen', () async {
    bonded = [];
    final svc = await builtIn();
    await expectLater(svc.send(job), throwsA(isA<PlatformException>()));
    expect(written, isEmpty);
  });

  group('which paired device is the virtual printer', () {
    SppDevice d(String a, String n, {bool p = false}) => SppDevice(address: a, name: n, isPrinterClass: p);
    test('the exact address wins', () {
      expect(pickVirtualBtPrinter([d('AA:BB', 'Headset'), d('00:00:00:00:00:01', 'x')])?.address, '00:00:00:00:00:01');
    });
    test('the maker\'s names', () {
      expect(pickVirtualBtPrinter([d('11:22', 'IposPrinter')])?.address, '11:22');
      expect(pickVirtualBtPrinter([d('11:23', 'InnerPrinter')])?.address, '11:23');
    });
    test('a generic name only on a printer-class device; a headset never', () {
      expect(pickVirtualBtPrinter([d('11:24', 'Bluetooth Printer', p: true)])?.address, '11:24');
      expect(pickVirtualBtPrinter([d('11:25', 'Bluetooth Printer')]), isNull);
      expect(pickVirtualBtPrinter([d('11:26', 'JBL Headset', p: false)]), isNull);
    });
  });

  test('the virtual printer gets a fresh link per receipt (a stale open link swallowed receipts — 10 Dec)', () async {
    final svc = await builtIn();
    await svc.send(job);
    await svc.send(job);
    expect(written, hasLength(2), reason: 'both went through writeOnce (connect → write → close), never a reused link');
  });
}
