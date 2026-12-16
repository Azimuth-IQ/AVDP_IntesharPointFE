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

/// PROD-101 (owner, 11 Dec): a print check on every device with a printer. PROD-113 (owner, 16 Dec): once after each
/// update, then only while it fails (again each day until a way prints), and after «ما طلع الوصل؟».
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

    // PROD-113 (owner, 16 Dec): once after an update; again only while it fails.
    test('a check that printed → not again, not even on the next days', () {
      final done = printCheckDone(const PrintCheckRecord(), now: morning, build: 220, printerKey: printer);
      expect(due(done, morning.add(const Duration(hours: 10))).due, isFalse);
      expect(due(done, DateTime.utc(2026, 12, 11, 21)).due, isFalse, reason: 'no daily check any more');
      expect(due(done, morning.add(const Duration(days: 5))).due, isFalse);
    });

    test('a check that printed nothing → again the next day, and every day until one prints', () {
      var r = printCheckDone(const PrintCheckRecord(), now: morning, build: 220, printerKey: printer, ok: false);
      expect(due(r, morning.add(const Duration(hours: 10))).due, isFalse, reason: 'not twice the same day');
      // 21:00 UTC = 00:00 Baghdad the next day
      expect(due(r, DateTime.utc(2026, 12, 11, 21)).reason, PrintCheckReason.retry);
      r = printCheckDone(r, now: morning.add(const Duration(days: 1)), build: 220, printerKey: printer, ok: false);
      expect(due(r, morning.add(const Duration(days: 2))).reason, PrintCheckReason.retry, reason: 'still failing');
      r = printCheckDone(r, now: morning.add(const Duration(days: 2)), build: 220, printerKey: printer, ok: true);
      expect(due(r, morning.add(const Duration(days: 3))).due, isFalse, reason: 'a way prints now — done');
    });

    test('a check from before this rule counts as printing (no extra check just for updating the record)', () {
      final old = PrintCheckRecord.fromJson({'doneDay': '2026-12-10', 'doneBuild': 220, 'donePrinter': printer});
      expect(old.doneOk, isNull);
      expect(due(old, morning).due, isFalse);
    });

    test('a new app build → update; another printer by itself → no check', () {
      final done = printCheckDone(const PrintCheckRecord(), now: morning, build: 220, printerKey: printer);
      expect(due(done, morning, build: 221).reason, PrintCheckReason.update);
      expect(due(done, morning, key: 'spp:AA:BB').due, isFalse, reason: 'only if it fails («ما طلع الوصل؟»)');
    });

    test('a failed check is remembered through «later» and «ما طلع»', () async {
      final failed = printCheckDone(const PrintCheckRecord(), now: morning, build: 220, printerKey: printer, ok: false);
      expect(printCheckSnoozed(failed, now: morning).doneOk, isFalse);
      SharedPreferences.setMockInitialValues({});
      await PrintCheckStore.save(failed);
      await PrintCheckStore.markNotOut();
      expect((await PrintCheckStore.load()).doneOk, isFalse);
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
    const device = MethodChannel('inteshar/device_info');
    const others = [MethodChannel('inteshar/sunmi_printer'), MethodChannel('inteshar/usb_printer')];
    late List<String> sent;
    late int textSlips;

    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      SharedPreferences.setMockInitialValues({});
      sent = [];
      textSlips = 0;
      final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      m.setMockMethodCallHandler(device, (c) async => {'battery': 14, 'charging': false, 'build': 'TEST'});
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
            final bytes = (c.arguments as Map)['bytes'] as List<int>;
            if (String.fromCharCodes(bytes).contains('INTESHAR TEXT TEST')) textSlips++;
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
      for (final c in [spp, centerm, rovo, perms, device, ...others]) {
        m.setMockMethodCallHandler(c, null);
      }
    });

    /// Pumps until [f] shows — the check waits 2 s for the paper and talks to (mocked) native code in between.
    Future<void> waitFor(WidgetTester tester, Finder f) async {
      await tester.pump(); // the tap's own frame first — the old screen must not count
      for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(f, findsOneWidget);
    }

    Future<ProviderContainer> open(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(600, 1400)); // six answer buttons
      addTearDown(() => tester.binding.setSurfaceSize(null));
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
      await waitFor(tester, find.text('What came out of the printer?'));
      expect(sent, ['writeOnce']); // the way it prints today: the virtual printer, fresh link
      return container;
    }

    testWidgets('PROD-104: no paper twice the same way → printer checked → plain-text slip → the kept link prints → '
        'this device switches to it', (tester) async {
      await open(tester);

      await tester.tap(find.text('No paper came out'));
      await waitFor(tester, find.text('What came out of the printer?'));
      expect(sent, ['writeOnce', 'writeOnce']); // the same way once more, before anything changes

      await tester.tap(find.text('No paper came out'));
      await waitFor(tester, find.text('What came out on this short slip?'));
      expect(sent, ['writeOnce', 'writeOnce', 'writeOnce']); // the text slip, the same way
      expect(textSlips, 1);

      await tester.tap(find.text('It came out clear'));
      await waitFor(tester, find.text('What came out of the printer?'));
      expect(sent.last, 'write'); // another way: the virtual printer over a kept link

      await tester.tap(find.text('It came out clear'));
      await waitFor(tester, find.text('The printer works'));
      expect(await tester.runAsync(() => PrintVariantStore.read(PrinterTarget.centermInner)), PrintVariant.steadyLink);
      final r = await tester.runAsync(PrintCheckStore.load);
      expect(r!.doneDay, isNotNull);
      expect(r.donePrinter, PrintVariantStore.keyFor(PrinterTarget.centermInner));
      debugDefaultTargetPlatformOverride = null; // testWidgets checks this before tearDown runs
    });

    testWidgets('PROD-104: bad, then clear the same way → no switch; the cashier is told it was the first slip',
        (tester) async {
      await open(tester);
      await tester.tap(find.text('Random symbols'));
      await waitFor(tester, find.text('What came out of the printer?'));
      await tester.tap(find.text('It came out clear'));
      await waitFor(tester, find.text('The printer works'));
      expect(find.textContaining('The first slip came out wrong'), findsOneWidget);
      expect(sent, ['writeOnce', 'writeOnce']);
      expect(await tester.runAsync(() => PrintVariantStore.read(PrinterTarget.centermInner)), PrintVariant.normal);
      await tester.pump(const Duration(seconds: 20)); // the report's timers run out
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('PROD-104: blank paper → «turn the roll» → print again the same way → clear', (tester) async {
      await open(tester);
      await tester.tap(find.text('Blank paper came out'));
      await waitFor(tester, find.text('Blank paper'));
      expect(find.textContaining('The roll is most likely upside down'), findsOneWidget);
      await tester.tap(find.text('Print again'));
      await waitFor(tester, find.text('What came out of the printer?'));
      expect(sent, ['writeOnce', 'writeOnce']);
      await tester.tap(find.text('It came out clear'));
      await waitFor(tester, find.text('The printer works'));
      expect(await tester.runAsync(() => PrintVariantStore.read(PrinterTarget.centermInner)), PrintVariant.normal);
      await tester.pump(const Duration(seconds: 20)); // the report's timers run out
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('PROD-104: faint → the battery level is shown with «charge the device»', (tester) async {
      await open(tester);
      await tester.tap(find.text('Faint or pale'));
      await waitFor(tester, find.text('Faint print'));
      expect(find.textContaining('Battery 14%.'), findsOneWidget);
      await tester.tap(find.text('Skip'));
      await waitFor(tester, find.text('What came out on this short slip?')); // skip → the next steps
      await tester.pump(const Duration(seconds: 20)); // the report's timers run out
      debugDefaultTargetPlatformOverride = null;
    });
  });
}
