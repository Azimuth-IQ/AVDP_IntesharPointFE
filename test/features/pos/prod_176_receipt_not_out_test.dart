import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/printing/print_job.dart';
import 'package:inteshar/core/printing/printer_service.dart';
import 'package:inteshar/features/pos/application/pos_pin_controller.dart';
import 'package:inteshar/features/pos/application/print_check.dart';
import 'package:inteshar/features/pos/presentation/not_printed_action.dart';
import 'package:inteshar/features/pos/presentation/pos_home_page.dart';
import 'package:inteshar/features/pos/presentation/printer_picker_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../suppliers/rabiaa_kit.dart';

/// PROD-176 (Ahmed, 28 Dec 2026): «ما طلع الوصل؟» stood on the screen for a minute after every print. After a print there
/// is only a short note now, and a receipt that did not come out is reported from the printer page: pick the sale, say
/// so, and it is recorded as not printed and the printer checked, as before (PROD-094/095).
class _Printer extends PrinterService {
  _Printer({this.on = true});
  final bool on;
  int sent = 0, checked = 0;

  @override
  PrinterState build() => on ? const PrinterState(status: PrinterStatus.connected, deviceName: 'Built-in printer') : const PrinterState();
  @override
  Future<PrinterInventory> discover() async => const PrinterInventory();
  @override
  Future<String?> get lastPrinterId async => null;
  @override
  Future<bool> verifyConnection() async => on;
  @override
  void stopScan() {}
  @override
  Future<void> send(PrintJob job) async => sent++;
  @override
  Future<Map<String, Object?>> diagnose({bool withDevice = true}) async {
    checked++;
    return {'answer': 'printer online, paper OK'};
  }
}

Map<String, Object?> _sale(int n, {bool printed = true, String? via, String? live}) => {
      'id': 'op-$n', 'receiptNo': n, 'storeId': 'me', 'sku': 'ZAIN5', 'productName': 'Zain $n', 'soldPrice': 5250.0,
      'createdAt': '2026-12-28T18:0${n % 10}:00Z', 'printed': printed, 'deliveredVia': via, 'liveStatus': live,
    };

void main() {
  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final report = byKey('printer-report-problem');

  Future<(FakeServer, _Printer)> printerPage(WidgetTester tester, List<Map<String, Object?>> sales,
      {String lang = 'en', bool on = true, Object? Function()? confirms}) async {
    final server = FakeServer(
      data: {Endpoints.productPrintOperations: (_) => sales},
      answer: {Endpoints.productConfirmPrint: (_) => confirms?.call()},
    );
    final printer = _Printer(on: on);
    await open(tester, server, const PrinterPickerPage(),
        lang: lang, height: 900, session: () => FakeSession(type: 'STORE'), overrides: [printerServiceProvider.overrideWith(() => printer)]);
    return (server, printer);
  }

  group('after a print', () {
    testWidgets('a short note, nothing to tap, gone by itself', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) =>
                TextButton(onPressed: () => showPrintedSnack(ScaffoldMessenger.of(context), 'تمت الطباعة'), child: const Text('print')),
          ),
        ),
      ));
      await tester.tap(find.text('print'));
      await tester.pumpAndSettle();
      expect(find.text('تمت الطباعة'), findsOneWidget);
      expect(find.byType(SnackBarAction), findsNothing);
      expect(find.byIcon(Icons.close), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('تمت الطباعة'), findsNothing);
    });

    testWidgets('a sale in the shop: printed, back on the cards, and nothing asks about the receipt', (tester) async {
      final server = FakeServer(data: {
        Endpoints.productSellable: (_) => [
              {'sku': 'ZAIN5', 'name': 'Zain 5000', 'governorate': 'BAGHDAD', 'price': 5250.0, 'available': 9, 'affordable': 3, 'companyName': 'Zain'},
            ],
        Endpoints.balance: (_) => {'entityId': 'me', 'tier': 'WALLET', 'available': 32000},
      }, answer: {
        Endpoints.productDraw: (_) => {
              'operationId': 'op-1', 'receiptNo': 7, 'companyName': 'Zain',
              'product': {
                'id': 'p-1', 'serialNumber': 'SN-1', 'pin': '1234567890', 'status': 'PRINTED',
                'productDefinition': {'id': 'd1', 'sku': 'ZAIN5', 'name': 'Zain 5000', 'defaultPrice': 5250.0},
              },
            },
      });
      final printer = _Printer();
      await open(tester, server, const PosHomePage(),
          lang: 'ar', height: 1400, session: () => FakeSession(type: 'STORE'),
          overrides: [posUnlockedProvider.overrideWith((_) => true), printerServiceProvider.overrideWith(() => printer)]);
      await tap(tester, find.text('Zain'));
      await tap(tester, find.text('Zain 5000'));
      await tester.runAsync(() async {
        await tester.tap(find.text('بيع وطباعة'));
        for (var i = 0; i < 40 && printer.sent == 0; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50)); // the receipt is drawn for real
          await tester.pump(const Duration(milliseconds: 50));
        }
      });
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(printer.sent, 1);
      expect(find.text('تمت الطباعة'), findsOneWidget);
      expect(find.textContaining('ما طلع'), findsNothing);
      expect(find.byType(SnackBarAction), findsNothing);
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });
  });

  group('on the printer page', () {
    testWidgets('the last printed receipts, newest first; a copied, a failed and a waiting sale are not there', (tester) async {
      final (server, _) = await printerPage(tester, [
        _sale(9), _sale(8, via: 'COPY'), _sale(7, printed: false), _sale(6, live: 'UNKNOWN'), _sale(5, via: 'PRINT'),
      ]);
      expect(server.read.map((r) => r.path), isNot(contains(Endpoints.productPrintOperations)), reason: 'asked for only when opened');
      await tap(tester, report);
      expect(find.text('The receipt did not come out?'), findsOneWidget);
      expect([for (final n in [9, 8, 7, 6, 5]) byKey('receipt-op-$n').evaluate().length], [1, 0, 0, 0, 1]);
      expect(tester.getTopLeft(byKey('receipt-op-9')).dy, lessThan(tester.getTopLeft(byKey('receipt-op-5')).dy));
      expect(find.text('#9 · 2026-12-28 21:09 · 5,250 IQD'), findsOneWidget, reason: 'Baghdad time');
    });

    testWidgets('no more than ten of them', (tester) async {
      await printerPage(tester, [for (var n = 40; n > 10; n--) _sale(n)]);
      await tap(tester, report);
      expect(byKey('receipt-op-31'), findsOneWidget);
      expect(byKey('receipt-op-30'), findsNothing);
    });

    testWidgets('«لا، طلع» records nothing and leaves the list open', (tester) async {
      final (server, printer) = await printerPage(tester, [_sale(9), _sale(5)], lang: 'ar');
      await tap(tester, find.text('بلّغ عن مشكلة طباعة'));
      await tap(tester, byKey('receipt-op-5'));
      expect(find.text('الوصل ما طلع؟'), findsOneWidget);
      await tap(tester, find.text('لا، طلع'));
      expect((server.posted.length, printer.checked), (0, 0));
      expect(byKey('receipt-op-9'), findsOneWidget);
    });

    testWidgets('«ما طلع» records that sale as not printed, checks the printer and says where to find it', (tester) async {
      final (server, printer) = await printerPage(tester, [_sale(9), _sale(5)], lang: 'ar');
      await tap(tester, report);
      await tap(tester, byKey('receipt-op-5'));
      await tap(tester, find.text('ما طلع'));
      final confirmed = [for (final (i, p) in server.posted.indexed) if (p.path == Endpoints.productConfirmPrint) server.queries[i]];
      expect(confirmed, [{'id': 'op-5', 'printed': false}]);
      expect(printer.checked, 1);
      expect(byKey('receipt-op-9'), findsNothing, reason: 'the list closes');
      expect(find.textContaining('تلكاه بالتقارير تحت «غير المطبوعة»'), findsOneWidget);
      expect((await PrintCheckStore.load()).notOut, isTrue, reason: 'the shop\'s next sale screen runs the print check');
    });

    testWidgets('it could not be recorded: the shop is told, and nothing claims otherwise', (tester) async {
      await printerPage(tester, [_sale(9)], lang: 'ar', confirms: () => throw ApiException('down', 503));
      await tap(tester, report);
      await tap(tester, byKey('receipt-op-9'));
      await tap(tester, find.text('ما طلع'));
      expect(find.text('ما انحفظ، حاول مرة ثانية'), findsOneWidget);
      expect(find.textContaining('تسجّل'), findsNothing);
    });

    testWidgets('no receipt among the last sales: it says where a failed one is', (tester) async {
      await printerPage(tester, [_sale(9, printed: false)]);
      await tap(tester, report);
      expect(find.textContaining('None of the last sales has a printed receipt'), findsOneWidget);
    });

    testWidgets('the sales can\'t be read: said, and asked again on a tap', (tester) async {
      var down = true;
      final server = FakeServer(data: {
        Endpoints.productPrintOperations: (_) => down ? throw ApiException('Connection lost', null) : [_sale(9)],
      });
      await open(tester, server, const PrinterPickerPage(), height: 900, session: () => FakeSession(type: 'STORE'),
          overrides: [printerServiceProvider.overrideWith(_Printer.new)]);
      await tap(tester, report);
      expect(byKey('receipt-op-9'), findsNothing);
      down = false;
      await tap(tester, find.text('Try again'));
      expect(byKey('receipt-op-9'), findsOneWidget);
    });

    testWidgets('on a narrow POS the printer\'s name and «متصل» have room', (tester) async {
      for (final (lang, connected) in [('ar', 'متصل'), ('en', 'CONNECTED')]) {
        await printerPage(tester, const [], lang: lang);
        expect(tester.getSize(find.text('Built-in printer')).width, greaterThan(100));
        expect(tester.getSize(find.text(connected)).height, lessThan(24), reason: 'one line, not letter under letter');
      }
    });

    testWidgets('it is there without a printer too: that is when a receipt is missing', (tester) async {
      await printerPage(tester, [_sale(9)], on: false);
      expect(report, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
