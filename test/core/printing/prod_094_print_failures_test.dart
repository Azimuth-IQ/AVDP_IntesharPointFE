import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/printing/print_job.dart';
import 'package:inteshar/core/printing/printer_service.dart';
import 'package:inteshar/core/printing/printer_target.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-094 (10 Dec, production failure reports): Sunmi V2s / V2_SE on Android 12 — «Printer service not bound» on
/// every print (189 times, 6 shops); external Bluetooth printers — «Broken pipe» on every reprint (102 times, 6 shops).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const sunmi = MethodChannel('inteshar/sunmi_printer');
  const spp = MethodChannel('inteshar/spp_printer');
  const perms = MethodChannel('flutter.baseflow.com/permissions/methods');
  const others = [MethodChannel('inteshar/centerm_printer'), MethodChannel('inteshar/rovo_printer'), MethodChannel('inteshar/usb_printer')];
  const job = PrintJob(bytes: [27, 64, 66, 10], text: 'B');
  late List<String> calls;
  late TestDefaultBinaryMessenger m;
  late List<Map<String, Object>> bonded;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferences.setMockInitialValues({});
    m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    calls = [];
    bonded = [
      {'address': '00:11:22:33:44:55', 'name': 'InnerPrinter', 'isPrinterClass': true},
    ];
    m.setMockMethodCallHandler(sunmi, (c) async {
      calls.add('sunmi.${c.method}');
      if (c.method == 'isAvailable') return true;
      if (c.method == 'printRaw') throw PlatformException(code: 'NO_SERVICE', message: 'Printer service not bound');
      return null;
    });
    m.setMockMethodCallHandler(spp, (c) async {
      calls.add('spp.${c.method}');
      switch (c.method) {
        case 'adapterState':
          return 'on';
        case 'bondedDevices':
          return bonded;
      }
      return true;
    });
    m.setMockMethodCallHandler(perms, (c) async => c.method == 'checkPermissionStatus' ? 1 : {});
    for (final o in others) {
      m.setMockMethodCallHandler(o, (c) async => c.method == 'isAvailable' ? false : null);
    }
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    for (final c in [sunmi, spp, perms, ...others]) {
      m.setMockMethodCallHandler(c, null);
    }
  });

  test('Sunmi service will not bind → the receipt goes to Sunmi\'s virtual printer «InnerPrinter»', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final svc = c.read(printerServiceProvider.notifier);
    await svc.use(PrinterTarget.sunmiInner);
    await svc.send(job);
    expect(calls, contains('sunmi.printRaw'));
    expect(calls, contains('spp.writeOnce'));
  });

  test('no virtual printer → the failure still reaches the sale screen', () async {
    bonded = [];
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final svc = c.read(printerServiceProvider.notifier);
    await svc.use(PrinterTarget.sunmiInner);
    await expectLater(svc.send(job), throwsA(isA<PlatformException>()));
  });

  test('the native fixes are in place: Sunmi visible + re-asked; a broken Bluetooth link reopened once', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('<package android:name="woyou.aidlservice.jiuiv5"/>'));
    final main = File('android/app/src/main/kotlin/com/example/inteshar/MainActivity.kt').readAsStringSync();
    expect(main, contains('if (!bindService(intent, connection, Context.BIND_AUTO_CREATE)) bindRequested = false'));
    final sppKt = File('android/app/src/main/kotlin/com/example/inteshar/SppPrinterChannel.kt').readAsStringSync();
    expect(sppKt, contains('} catch (e: IOException) {\n                                // PROD-094'));
    expect(sppKt, contains('"writeOnce" ->'));
    expect(sppKt, contains('checkPaper()'));
  });
}
