import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_blue_plus_platform_interface/flutter_blue_plus_platform_interface.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/logging/client_log_reporter.dart';
import 'package:inteshar/core/printing/printer_errors.dart';
import 'package:inteshar/core/printing/printer_service.dart';
import 'package:inteshar/features/pos/presentation/printer_picker_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:inteshar/shared/widgets/brand_cta.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../suppliers/rabiaa_kit.dart' show loadAppFonts;

/// PROD-163: 49 shops in three days searched for a printer with Bluetooth off; the page said «searching» for ever and the
/// reason went to our log only. PROD-168: the website searched too, on coming back to the open page.

/// The phone's Bluetooth, as the package sees it.
final class _Radio extends FlutterBluePlusPlatform {
  final found = StreamController<BmScanResponse>.broadcast();
  int searches = 0;
  PlatformException? refuses;

  @override
  Stream<BmScanResponse> get onScanResponse => found.stream;

  @override
  Future<bool> startScan(BmScanSettings request) async {
    searches++;
    if (refuses case final e?) throw e;
    return true;
  }

  void sees(String address, String name) => found.add(BmScanResponse(success: true, errorCode: 0, errorString: '', advertisements: [
        BmScanAdvertisement(
          remoteId: DeviceIdentifier(address),
          platformName: name,
          advName: name,
          connectable: true,
          txPowerLevel: null,
          appearance: null,
          manufacturerData: const {},
          serviceData: const {},
          serviceUuids: const [],
          rssi: -50,
        ),
      ]));
}

class _Reports implements HttpClientAdapter {
  final sent = <Map<String, dynamic>>[];
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    sent.add(jsonDecode(jsonEncode(o.data)) as Map<String, dynamic>);
    return ResponseBody.fromString('{}', 200);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  const spp = MethodChannel('inteshar/spp_printer');
  const permissions = MethodChannel('flutter.baseflow.com/permissions/methods');
  const others = [
    MethodChannel('inteshar/sunmi_printer'),
    MethodChannel('inteshar/centerm_printer'),
    MethodChannel('inteshar/rovo_printer'),
    MethodChannel('inteshar/usb_printer'),
  ];
  late TestDefaultBinaryMessenger m;
  late _Radio radio;
  late _Reports reports;
  late String power;
  late int allowed; // 1 = «Nearby devices» is allowed, 0 = not yet
  late List<String> asked;
  Object? connectFails;

  setUpAll(loadAppFonts);

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferences.setMockInitialValues({'printer_bluetooth_asked_at_start': true});
    m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    FlutterBluePlusPlatform.instance = radio = _Radio();
    ClientLogReporter.resetLimits();
    ClientLogReporter.dio.httpClientAdapter = reports = _Reports();
    power = 'on';
    allowed = 1;
    asked = [];
    connectFails = null;
    m.setMockMethodCallHandler(spp, (c) async {
      asked.add(c.method);
      if (c.method == 'connect' && connectFails != null) throw connectFails!;
      return switch (c.method) { 'adapterState' => power, 'bondedDevices' => <Object?>[], _ => true };
    });
    m.setMockMethodCallHandler(
        permissions, (c) async => c.method == 'checkPermissionStatus' ? allowed : {30: allowed});
    for (final o in others) {
      m.setMockMethodCallHandler(o, (c) async => switch (c.method) { 'isAvailable' => false, 'list' => <Object?>[], _ => null });
    }
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    for (final c in [spp, permissions, ...others]) {
      m.setMockMethodCallHandler(c, null);
    }
  });

  Future<void> open(WidgetTester t, {String lang = 'en'}) async {
    t.view
      ..physicalSize = const Size(720, 2400)
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      child: MaterialApp(
        locale: Locale(lang),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildBrandThemes().light,
        home: const PrinterPickerPage(),
      ),
    ));
    await t.pumpAndSettle();
  }

  /// The widget under test keeps its override only while it runs.
  Future<void> leave(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
    debugDefaultTargetPlatformOverride = null;
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  bool searching(WidgetTester t) => t.widget<BrandCTAButton>(find.byType(BrandCTAButton).first).loading;

  testWidgets('Bluetooth off: no search, the reason and the way to the settings, in both languages', (t) async {
    power = 'off';
    for (final (lang, find_, off, settings) in [
      ('en', 'Find my printer', 'Bluetooth is off. Turn it on, then try again.', 'Bluetooth settings'),
      ('ar', 'ابحث عن طابعتي', 'البلوتوث متوقف. شغّله ثم جرّب مرة ثانية.', 'إعدادات البلوتوث'),
    ]) {
      await open(t, lang: lang);
      await t.tap(find.text(find_));
      await settle(t);
      expect(radio.searches, 0);
      expect(searching(t), isFalse);
      expect(find.text(off), findsOneWidget);
      asked.clear();
      await t.tap(find.descendant(of: find.byType(SnackBar), matching: find.text(settings)));
      await t.pump();
      expect(asked, contains('openBluetoothSettings'));
      await t.pumpWidget(const SizedBox());
    }
    // Still in our log, no longer as a crash.
    expect({for (final r in reports.sent) (r['level'], r['errorType'])}, {('INFO', 'PrinterSearch')});
    expect(reports.sent, hasLength(2));
    await leave(t);
  });

  testWidgets('a search that finds nothing ends by itself and says so', (t) async {
    await open(t);
    await t.tap(find.text('Find my printer'));
    await settle(t);
    expect(radio.searches, 1);
    expect(searching(t), isTrue);
    expect(find.textContaining('No printer found'), findsNothing, reason: 'not before the search is over');
    await t.pump(const Duration(seconds: 8));
    await t.pump();
    expect(searching(t), isFalse);
    expect(find.textContaining('No printer found'), findsOneWidget);
    await t.tap(find.text('Find my printer'));
    await settle(t);
    expect(radio.searches, 2, reason: 'the button works again');
    await leave(t);
  });

  testWidgets('a printer that the search finds is listed, and stays when the search is over', (t) async {
    await open(t);
    await t.tap(find.text('Find my printer'));
    await settle(t);
    radio.sees('11:22:33:44:55:66', 'Printer-58');
    await settle(t);
    expect(find.text('Printer-58'), findsOneWidget);
    await t.pump(const Duration(seconds: 8));
    await t.pump();
    expect(searching(t), isFalse);
    expect(find.text('Printer-58'), findsOneWidget);
    await leave(t);
  });

  testWidgets('a search the phone refuses says why, and the error still reaches us', (t) async {
    radio.refuses = PlatformException(
        code: 'startScan', message: 'Permission android.permission.BLUETOOTH_SCAN required to scan devices');
    await open(t);
    allowed = 0; // taken back in the phone's settings meanwhile
    await t.tap(find.text('Find my printer'));
    await settle(t);
    expect(searching(t), isFalse);
    expect(find.textContaining('not allowed to look for nearby devices'), findsOneWidget);
    expect(find.text('Allow'), findsOneWidget, reason: 'the card with the button that fixes it');
    expect(reports.sent.single, allOf(containsPair('level', 'ERROR'), containsPair('errorType', 'PrinterSearch')));
    await leave(t);
  });

  test('why a search did not start, in both languages', () {
    for (final (message, ar, en) in [
      ('Location services are required for Bluetooth scan', 'شغّل «الموقع»', 'Turn on «Location»'),
      ('Permission android.permission.ACCESS_FINE_LOCATION required to scan devices', 'غير مسموح', 'not allowed'),
      ('SCAN_FAILED_INTERNAL_ERROR', 'تعذّر البحث', 'The search for a printer failed'),
    ]) {
      final e = PlatformException(code: 'startScan', message: message);
      expect(printerSearchErrorMessage(e, ar: true), contains(ar));
      expect(printerSearchErrorMessage(e, ar: false), contains(en));
    }
  });

  test('a receipt that failed because Bluetooth is off says so, whichever way it was sent', () {
    for (final e in [
      PlatformException(code: 'SPP_FAIL', message: 'Bluetooth is off'),
      PlatformException(code: 'connect', message: 'Bluetooth must be turned on'),
    ]) {
      expect(printerErrorMessage(e, ar: true), 'البلوتوث مطفي — شغّله من إعدادات الجهاز. بعدين أعد الطباعة.');
      expect(printerErrorMessage(e, ar: false), contains('Bluetooth is off'));
    }
    // A printer that is only out of reach keeps its own sentence; a built-in printer says that it needs Bluetooth.
    expect(printerErrorMessage(PlatformException(code: 'SPP_FAIL', message: 'read failed, socket might closed'), ar: false),
        contains('Lost the connection'));
    expect(printerErrorMessage(const PrinterBluetoothOff(off: true), ar: false), contains('built-in printer'));
  });

  testWidgets('PROD-168: coming back to the open page on the website or an iPhone searches nothing', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await open(t);
    asked.clear();
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(asked, isEmpty);
    await leave(t);
  });

  test('PROD-168: looking for printers off Android answers nothing instead of failing', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect((await c.read(printerServiceProvider.notifier).discover()).bondedClassic, isEmpty);
  });
}
