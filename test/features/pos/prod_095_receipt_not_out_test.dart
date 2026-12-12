import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/app/router.dart' show rootNavigatorKey;
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/printing/printer_service.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart';
import 'package:inteshar/features/pos/presentation/not_printed_action.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRepo extends ProductRepository {
  _FakeRepo() : super(ApiClient(Dio()));
  final calls = <String>[];

  @override
  Future<void> confirmPrint(String id, {required bool printed, String? via}) async => calls.add('$id:$printed');
}

class _FakePrinter extends PrinterService {
  int diagnosed = 0;

  @override
  Future<Map<String, Object?>> diagnose({bool withDevice = true}) async {
    diagnosed++;
    return {'answer': 'printer online, paper OK'};
  }
}

/// PROD-095 (11 Dec): the «ما طلع الوصل؟» note stayed on screen until tapped (Flutter keeps a note with a button), so
/// shops tapped it an hour later to clear it — marking printed sales «غير مطبوع». It now closes by itself, asks first,
/// and every confirmed tap sends a Printer Doctor report.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<(_FakeRepo, _FakePrinter)> open(WidgetTester tester, List<String> ids) async {
    final repo = _FakeRepo();
    final printer = _FakePrinter();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: rootNavigatorKey,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPrintedSnack(
              messenger: ScaffoldMessenger.of(context),
              ar: true,
              message: 'تمت الطباعة',
              repo: repo,
              printer: printer,
              operationIds: ids,
            ),
            child: const Text('print'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('print'));
    await tester.pumpAndSettle();
    return (repo, printer);
  }

  group('the note after a print', () {
    testWidgets('closes by itself after a minute — it no longer waits to be tapped', (tester) async {
      await open(tester, ['op1']);
      expect(find.text('ما طلع الوصل؟'), findsOneWidget);
      await tester.pump(const Duration(seconds: 50));
      expect(find.text('ما طلع الوصل؟'), findsOneWidget, reason: 'the real taps came 30–55 s after the print');
      await tester.pump(const Duration(seconds: 12));
      await tester.pumpAndSettle();
      expect(find.text('ما طلع الوصل؟'), findsNothing);
    });

    testWidgets('«لا، طلع» records nothing', (tester) async {
      final (repo, printer) = await open(tester, ['op1']);
      await tester.tap(find.text('ما طلع الوصل؟'));
      await tester.pumpAndSettle();
      expect(find.text('الوصل ما طلع؟'), findsOneWidget);
      await tester.tap(find.text('لا، طلع'));
      await tester.pumpAndSettle();
      expect(repo.calls, isEmpty);
      expect(printer.diagnosed, 0);
    });

    testWidgets('«ما طلع» records the sale as not printed and checks the printer', (tester) async {
      final (repo, printer) = await open(tester, ['op1']);
      await tester.tap(find.text('ما طلع الوصل؟'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ما طلع'));
      await tester.pumpAndSettle();
      expect(repo.calls, ['op1:false']);
      expect(printer.diagnosed, 1);
      expect(find.textContaining('تسجّل «غير مطبوع»'), findsOneWidget);
    });

    testWidgets('no sale → a short note with no button', (tester) async {
      await open(tester, const []);
      expect(find.text('ما طلع الوصل؟'), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('تمت الطباعة'), findsNothing);
    });
  });

  test('the note covers only the receipts just printed — never a copied or earlier sale', () {
    final src = File('lib/features/pos/presentation/pos_home_page.dart').readAsStringSync();
    expect(src, contains("_closeAfterPrint(_ar ? 'تمت الطباعة' : 'Printed', [?_operationId]);"));
    expect(src, contains('[for (final c in bulk.cards) ?c.operationId]'));
    expect(src, isNot(contains('_deliveredIds.toList()')));
  });

  group('the printer\'s own answer, in words', () {
    test('online with paper', () => expect(describeStatusReply(0x12, 0x12, null), 'printer online, paper OK'));
    test('paper out', () => expect(describeStatusReply(0x12, 0x72, null), 'printer online, NO PAPER'));
    test('paper near the end', () => expect(describeStatusReply(0x12, 0x1E, null), 'printer online, paper near the end'));
    test('offline', () => expect(describeStatusReply(0x1A, 0x12, null), startsWith('printer OFFLINE')));
    test('no answer', () => expect(describeStatusReply(-1, -1, null),
        'printer did not answer the status ask, no paper reading'));
    test('unreachable', () => expect(describeStatusReply(null, null, 'read failed'), contains('could not reach')));
  });
}
