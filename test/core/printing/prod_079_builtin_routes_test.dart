import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/printing/print_job.dart';
import 'package:inteshar/core/printing/printer_service.dart';
import 'package:inteshar/core/printing/printer_target.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-079 (8 Dec): the ROVOO Android 12 batch connects to the built-in head but refuses every print. The native
/// side now tries every built-in route (Centerm with this firmware's own numbers, then the maker's iPosPrinter
/// service); when all refuse, the receipt still reaches paper through the maker's print app when it is installed.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const centermChannel = MethodChannel('inteshar/centerm_printer');
  const rovoChannel = MethodChannel('inteshar/rovo_printer');
  const others = [
    MethodChannel('inteshar/sunmi_printer'),
    MethodChannel('inteshar/spp_printer'),
    MethodChannel('inteshar/usb_printer'),
  ];

  const job = PrintJob(bytes: [27, 64, 80, 73, 78, 10], text: 'PIN 123');

  late TestDefaultBinaryMessenger messenger;
  late List<String> textSent;
  late int builtInCalls;
  var builtIn = 'centerm'; // what the native side answers: a route name, or 'fail'
  var vendorAppPresent = false;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferences.setMockInitialValues({});
    messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    textSent = [];
    builtInCalls = 0;
    builtIn = 'centerm';
    vendorAppPresent = false;
    messenger.setMockMethodCallHandler(centermChannel, (call) async {
      switch (call.method) {
        case 'isAvailable':
          return true;
        case 'printRaw':
          builtInCalls++;
          if (builtIn == 'fail') {
            throw PlatformException(
              code: 'PRINT_FAIL',
              message: 'No built-in route printed — centerm: IOException: Printer service rejected the ESC/POS '
                  'transaction | ipos: not installed',
            );
          }
          return builtIn;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(rovoChannel, (call) async {
      switch (call.method) {
        case 'isAvailable':
          return vendorAppPresent;
        case 'printText':
          textSent.add((call.arguments as Map)['text'] as String);
          return true;
      }
      return null;
    });
    for (final c in others) {
      messenger.setMockMethodCallHandler(c, (call) async => null);
    }
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    for (final c in [centermChannel, rovoChannel, ...others]) {
      messenger.setMockMethodCallHandler(c, null);
    }
  });

  Future<PrinterService> builtInService() async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final svc = container.read(printerServiceProvider.notifier);
    await svc.autoConnect();
    await svc.use(PrinterTarget.centermInner);
    return svc;
  }

  test('a working built-in route prints the bytes, no fallback', () async {
    final svc = await builtInService();
    await svc.send(job);
    expect(builtInCalls, 1);
    expect(textSent, isEmpty);
  });

  test('another route (the maker\'s iPosPrinter) printing is still a print', () async {
    builtIn = 'ipos';
    final svc = await builtInService();
    await svc.send(job);
    await svc.send(job);
    expect(builtInCalls, 2);
    expect(textSent, isEmpty);
  });

  test('every built-in route refused → the maker\'s print app gets the receipt', () async {
    builtIn = 'fail';
    vendorAppPresent = true;
    final svc = await builtInService();
    await svc.send(job);
    expect(textSent, ['PIN 123'], reason: 'the plain-text twin goes to the vendor app');
  });

  test('every built-in route refused and no print app → the failure reaches the sale screen', () async {
    builtIn = 'fail';
    final svc = await builtInService();
    await expectLater(svc.send(job), throwsA(isA<PlatformException>()));
    expect(textSent, isEmpty);
  });

  test('the native side tries Centerm with the firmware\'s own numbers, then iPosPrinter', () {
    final kt = File('android/app/src/main/kotlin/com/example/inteshar/CentermPrinterChannel.kt').readAsStringSync();
    expect(kt, contains('createPackageContext'));
    expect(kt, contains('TRANSACTION_\$name'));
    expect(kt, contains('IPosPrinterService.Stub.asInterface'));
    expect(kt, contains('printerPerformPrint'));
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('com.iposprinter.iposprinterservice'));
    expect(manifest, contains('com.centerm.printerservice'));
  });

  test('the reports page reprint shows a printer message, not «تحقق من الشبكة»', () {
    final src = File('lib/features/pos/presentation/pos_sales_panel.dart').readAsStringSync();
    expect(RegExp(r'printerErrorMessage\(e, ar: ar\)').allMatches(src).length, 2);
  });
}
