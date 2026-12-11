import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/printing/print_job.dart';
import 'package:inteshar/core/printing/print_variant.dart';
import 'package:inteshar/core/printing/printer_service.dart';
import 'package:inteshar/core/printing/printer_target.dart';
import 'package:inteshar/features/pos/application/print_check.dart';
import 'package:inteshar/features/pos/presentation/print_check_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-101 (owner, 11 Dec): a print check on every device with a printer — after each update, the first open of each
/// day, after the printer changed, after «ما طلع الوصل؟». «Allow later, but I need it once a day at least.»
void main() {
  const printer = 'centerm:centerm';
  // 11 Dec 2026 10:00 Baghdad = 07:00 UTC.
  final morning = DateTime.utc(2026, 12, 11, 7);

  PrintCheckDue due(PrintCheckRecord r, DateTime now, {int build = 220, String key = printer}) =>
      printCheckDue(r, now: now, build: build, printerKey: key);

  group('when it runs', () {
    test('never run on this device → runs (first open after this update), and «later» is offered', () {
      final d = due(const PrintCheckRecord(), morning);
      expect(d.reason, PrintCheckReason.update);
      expect(d.canSnooze, isTrue);
    });

    test('done today → not again today; the next Baghdad day → daily', () {
      final done = printCheckDone(const PrintCheckRecord(), now: morning, build: 220, printerKey: printer);
      expect(due(done, morning.add(const Duration(hours: 10))).due, isFalse); // 20:00 Baghdad
      // 20:59 UTC = 23:59 Baghdad, still the same day; 21:00 UTC = 00:00 Baghdad the next day.
      expect(due(done, DateTime.utc(2026, 12, 11, 20, 59)).due, isFalse);
      expect(due(done, DateTime.utc(2026, 12, 11, 21)).reason, PrintCheckReason.daily);
    });

    test('a new app build → update; another printer → printer changed', () {
      final done = printCheckDone(const PrintCheckRecord(), now: morning, build: 220, printerKey: printer);
      expect(due(done, morning, build: 221).reason, PrintCheckReason.update);
      expect(due(done, morning, key: 'spp:AA:BB').reason, PrintCheckReason.printerChanged);
    });

    test('«ما طلع الوصل؟» makes it due at once, even right after a check', () async {
      SharedPreferences.setMockInitialValues({});
      await PrintCheckStore.save(printCheckDone(const PrintCheckRecord(), now: morning, build: 220, printerKey: printer));
      await PrintCheckStore.markNotOut();
      expect(due(await PrintCheckStore.load(), morning).reason, PrintCheckReason.notOut);
    });
  });

  group('«لاحقاً» — allowed, but at least once a day', () {
    test('put off for 30 minutes, then it comes back', () {
      final later = printCheckSnoozed(const PrintCheckRecord(), now: morning);
      expect(due(later, morning.add(const Duration(minutes: 29))).due, isFalse);
      final back = due(later, morning.add(const Duration(minutes: 30)));
      expect(back.due, isTrue);
      expect(back.canSnooze, isTrue);
    });

    test('after two «later» the same day there is no «later» button', () {
      var r = printCheckSnoozed(const PrintCheckRecord(), now: morning);
      r = printCheckSnoozed(r, now: morning.add(const Duration(minutes: 30)));
      final third = due(r, morning.add(const Duration(minutes: 60)));
      expect(third.due, isTrue);
      expect(third.canSnooze, isFalse);
    });

    test('the count starts again the next day', () {
      var r = printCheckSnoozed(const PrintCheckRecord(), now: morning);
      r = printCheckSnoozed(r, now: morning.add(const Duration(minutes: 30)));
      expect(due(r, morning.add(const Duration(days: 1))).canSnooze, isTrue);
    });
  });

  group('the screen', () {
    Future<void> pump(WidgetTester tester, {required bool canSnooze}) async {
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: PrintCheckPage(reason: PrintCheckReason.daily, canSnooze: canSnooze),
        ),
      ));
      await tester.pump();
    }

    testWidgets('«later» puts it off and closes', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await pump(tester, canSnooze: true);
      expect(find.text('Printer check'), findsOneWidget);
      await tester.tap(find.text('Later (in 30 minutes)'));
      await tester.pumpAndSettle();
      final r = await PrintCheckStore.load();
      expect(r.snoozes, 1);
      expect(r.snoozedUntil, isNotNull);
    });

    testWidgets('no «later» once it was put off twice today — it says the check is needed', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await pump(tester, canSnooze: false);
      expect(find.text('Later (in 30 minutes)'), findsNothing);
      expect(find.text('The check is needed at least once a day.'), findsOneWidget);
      expect(find.textContaining('Print now ('), findsOneWidget);
    });
  });

  group('the whole check on a ROVOO-like built-in head', () {
    const spp = MethodChannel('inteshar/spp_printer');
    const centerm = MethodChannel('inteshar/centerm_printer');
    const rovo = MethodChannel('inteshar/rovo_printer');
    const perms = MethodChannel('flutter.baseflow.com/permissions/methods');
    const others = [MethodChannel('inteshar/sunmi_printer'), MethodChannel('inteshar/usb_printer')];
    late List<String> sent;

    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      SharedPreferences.setMockInitialValues({});
      sent = [];
      final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      m.setMockMethodCallHandler(spp, (c) async {
        switch (c.method) {
          case 'adapterState':
            return 'on';
          case 'bondedDevices':
            return [
              {'address': '00:00:00:00:00:01', 'name': 'Bluetooth Printer', 'isPrinterClass': true},
            ];
          case 'write':
          case 'writeOnce':
            sent.add(c.method);
            return c.method == 'writeOnce' ? 'no-answer' : true;
          case 'status':
            return {'printer': -1, 'paper': -1, 'linkMs': 10, 'reusedLink': false};
        }
        return true;
      });
      m.setMockMethodCallHandler(centerm, (c) async {
        if (c.method == 'isAvailable') return true;
        if (c.method == 'printRaw') throw PlatformException(code: 'PRINT_FAIL', message: 'refused code 76');
        return null;
      });
      m.setMockMethodCallHandler(rovo, (c) async => c.method == 'isAvailable' ? false : null);
      m.setMockMethodCallHandler(perms, (c) async => c.method == 'checkPermissionStatus' ? 1 : {});
      for (final o in others) {
        m.setMockMethodCallHandler(o, (c) async => c.method == 'isAvailable' ? false : null);
      }
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      for (final c in [spp, centerm, rovo, perms, ...others]) {
        m.setMockMethodCallHandler(c, null);
      }
    });

    testWidgets('«nothing came out» → printer checked → the kept link prints → this device switches to it', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.runAsync(() => container.read(printerServiceProvider.notifier).use(PrinterTarget.centermInner));
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: PrintCheckPage(
            reason: PrintCheckReason.update,
            canSnooze: true,
            testJob: () async => const PrintJob(bytes: [27, 64, 66, 10], text: 'B'),
          ),
        ),
      ));
      await tester.tap(find.textContaining('Print now ('));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('What came out of the printer?'), findsOneWidget);
      expect(sent, ['writeOnce']); // the way it prints today: the virtual printer, fresh link

      await tester.tap(find.text('Nothing came out'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('What came out of the printer?'), findsOneWidget);
      expect(sent, ['writeOnce', 'write']); // second try: the virtual printer over a kept link

      await tester.tap(find.text('It came out clear'));
      for (var i = 0; i < 10 && find.text('The printer works').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.text('The printer works'), findsOneWidget);
      expect(await tester.runAsync(() => PrintVariantStore.read(PrinterTarget.centermInner)), PrintVariant.steadyLink);
      final r = await tester.runAsync(PrintCheckStore.load);
      expect(r!.doneDay, isNotNull);
      expect(r.donePrinter, PrintVariantStore.keyFor(PrinterTarget.centermInner));
      debugDefaultTargetPlatformOverride = null; // testWidgets checks this before tearDown runs
    });
  });
}
