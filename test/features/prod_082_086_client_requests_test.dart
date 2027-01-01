import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/logging/device_context.dart';
import 'package:inteshar/core/printing/receipt_raster.dart';
import 'package:inteshar/features/auth/data/auth_repository.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart';
import 'package:inteshar/features/inventory/domain/batch_report.dart';
import 'package:inteshar/features/inventory/domain/product_definition.dart';
import 'package:inteshar/features/inventory/domain/voucher_batch.dart';
import 'package:inteshar/features/pos/presentation/pos_home_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The client's requests of 7–8 Dec (group «Azimuth X Inteshar»): PROD-082 one sign-in with a message, PROD-083 the
/// agent's batches, PROD-084 the catalogue order, PROD-085 batches by date + Excel, PROD-086 a long shop name.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PROD-082 one sign-in per account, with a message', () {
    late Map<String, dynamic> sent;
    ApiClient api(Map<String, dynamic> answer) {
      final dio = Dio();
      dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
        sent = Map<String, dynamic>.from(o.data as Map);
        h.resolve(Response(requestOptions: o, statusCode: 200, data: answer));
      }));
      return ApiClient(dio);
    }

    test('«open on another device» comes back as its own outcome, with the device and time', () async {
      SharedPreferences.setMockInitialValues({});
      final r = await AuthRepository(api({
        'activeElsewhere': true,
        'activeDevice': 'ROVOO MTHD-M1',
        'activeSince': '2026-12-09T07:00:00Z',
      })).login('07700000000', 'x');
      expect(r, isA<LoginActiveElsewhere>());
      expect((r as LoginActiveElsewhere).device, 'ROVOO MTHD-M1');
      expect(r.since, DateTime.utc(2026, 12, 9, 7));
      expect(sent.containsKey('takeOver'), isFalse, reason: 'nobody is closed without being asked');
    });

    test('«ادخل هنا وأغلقه هناك» sends takeOver', () async {
      SharedPreferences.setMockInitialValues({});
      await AuthRepository(api({'token': 't'})).login('07700000000', 'x', takeOver: true);
      expect(sent['takeOver'], isTrue);
    });

    test('every request says which install it is from', () {
      DeviceContext.installId = 'abc123';
      expect(DeviceContext.headers['X-Install-Id'], 'abc123');
    });

    test('the sign-in page asks, and the closed device is told why', () {
      final page = File('lib/features/auth/presentation/login_page.dart').readAsStringSync();
      expect(page, contains('الحساب مفتوح على جهاز آخر'));
      expect(page, isNot(contains('ادخل هنا وأغلقه هناك')), reason: 'no take-over — the first sign-in stays (10 Dec)');
      expect(page, contains('سجّل الخروج من الجهاز الآخر أولاً'));
      // On this page since PROD-182; the window that said it before disappeared with the page under it.
      expect(page, contains("'SIGNED_IN_ELSEWHERE'"));
      expect(page, contains('تم تسجيل الدخول من جهاز آخر'));
    });
  });

  VoucherBatch batch(String id, String createdAt, {int total = 100, int available = 60, int sold = 40}) => VoucherBatch(
        id: id,
        sku: 'ASIA-5000',
        productName: 'آسيا 5000',
        ownerId: 'agent-1',
        ownerName: 'الانتشار',
        governorate: 'BAGHDAD',
        totalCount: total,
        availableCount: available,
        printedCount: sold,
        createdAt: createdAt,
      );

  group('PROD-083 / PROD-085 batches by date and to Excel', () {
    test('Baghdad days: 22:30 UTC on 8 Dec is 9 Dec in Baghdad', () {
      final late = batch('b1', '2026-12-08T22:30:00Z');
      final day9 = DateTimeRange(start: DateTime(2026, 12, 9), end: DateTime(2026, 12, 9));
      final day8 = DateTimeRange(start: DateTime(2026, 12, 8), end: DateTime(2026, 12, 8));
      expect(batchInRange(late, day9), isTrue);
      expect(batchInRange(late, day8), isFalse);
      expect(batchInRange(late, null), isTrue);
    });

    test('a range includes both ends', () {
      final r = DateTimeRange(start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 8));
      expect(batchInRange(batch('a', '2026-11-30T21:00:00Z'), r), isTrue, reason: '1 Dec 00:00 Baghdad');
      expect(batchInRange(batch('b', '2026-12-08T20:59:00Z'), r), isTrue, reason: '8 Dec 23:59 Baghdad');
      expect(batchInRange(batch('c', '2026-12-08T21:00:00Z'), r), isFalse, reason: '9 Dec 00:00 Baghdad');
    });

    test('one Excel row per batch, numbers kept as numbers, matching the headers', () {
      final row = batchExportRow(batch('b9', '2026-12-09T07:05:00Z'), ar: true);
      expect(row.length, batchExportHeaders(ar: true).length);
      expect(row[0], '2026-12-09');
      expect(row[1], '10:05');
      expect(row[8], 100);
      expect(row[9], 60);
      expect(row[10], 40);
    });

    test('the main agent has his own read-only «الدفعات»', () {
      final repo = File('lib/features/inventory/data/product_repository.dart').readAsStringSync();
      expect(repo, contains('Endpoints.productBatchesMine'));
      final router = File('lib/app/router.dart').readAsStringSync();
      expect(router, contains("'/agent1/batches'"));
      final page = File('lib/features/inventory/presentation/agent_batches_page.dart').readAsStringSync();
      expect(page, isNot(contains('pauseBatch')));
      expect(page, isNot(contains('withdrawBatch')));
      expect(page, isNot(contains('deleteBatch')));
      final hq = File('lib/features/inventory/presentation/batch_add_page.dart').readAsStringSync();
      expect(hq, contains('exportBatchesXlsx('), reason: 'HQ\'s list exports too');
      expect(hq, contains('batchInRange(b, _range)'));
    });
  });

  group('PROD-084 the catalogue in HQ\'s order', () {
    SellableSku card(String name, int order) => SellableSku(sku: name, name: name, categoryOrder: order);

    test('the POS: ordered categories first (lowest first), then the rest by name', () {
      final out = orderCards([card('زين 10000', 0), card('آسيا 25000', 2), card('آسيا 5000', 1), card('آسيا 10000', 0)]);
      expect(out.map((c) => c.name), ['آسيا 5000', 'آسيا 25000', 'آسيا 10000', 'زين 10000']);
    });

    test('the HQ catalogue uses the same rule, and the order round-trips', () {
      final defs = [
        const ProductDefinition(id: '1', name: 'B', defaultPrice: '0', sku: 'B'),
        const ProductDefinition(id: '2', name: 'A', defaultPrice: '0', sku: 'A', displayOrder: 3),
        const ProductDefinition(id: '3', name: 'C', defaultPrice: '0', sku: 'C', displayOrder: 1),
      ];
      expect(orderDefinitions(defs).map((d) => d.name), ['C', 'A', 'B']);
      final back = ProductDefinition.fromJson(defs[1].toJson());
      expect(back.displayOrder, 3);
      expect(const ProductDefinition(id: 'x', name: 'x', defaultPrice: '0', sku: 'X').toJson().containsKey('displayOrder'),
          isFalse, reason: 'unknown → not sent, the server keeps its value');
    });

    test('the sellable row reads the category order', () {
      expect(SellableSku.fromJson({'sku': 'A', 'name': 'A', 'categoryOrder': 4}).categoryOrder, 4);
    });
  });

  group('PROD-086 a long shop name never hides the product name', () {
    const longName = 'مركز الديار لخدمات الانترنت والموبايل والاتصالات الحديثة وبيع البطاقات والكماليات';

    test('the name is capped at two lines', () {
      final capped = TextBlock(longName, fontSize: 26, maxLines: 2)..measure(384);
      final free = TextBlock(longName, fontSize: 26)..measure(384);
      expect(capped.height, lessThan(free.height));
      final oneLine = TextBlock('م', fontSize: 26)..measure(384);
      expect(capped.height, lessThanOrEqualTo(oneLine.height * 2 + 1));
    });

    test('the product name is the larger line, the shop name smaller and capped', () {
      final b = File('lib/core/printing/escpos_builder.dart').readAsStringSync();
      expect(b, contains('TextBlock(header, fontSize: 26, weight: FontWeight.w800, padBottom: 4, maxLines: 2)'));
      expect(b, contains('TextBlock(productName, fontSize: 40, weight: FontWeight.w900'));
    });
  });
}
