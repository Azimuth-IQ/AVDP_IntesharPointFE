import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/utils/arabic_search.dart';
import 'package:inteshar/features/balance_transfer/presentation/transfers_page.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_summary_row.dart';
import 'package:inteshar/features/pos_admin/data/pos_admin_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-107 (Ammar, 13 + 16 Dec): a shop is found by any part of its name, owner or phone — Arabic as people type
/// it — and across the main agent and all its sub-agents. PROD-109: HQ moves a shop to another agent.
class _Recorder implements HttpClientAdapter {
  final calls = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    calls.add(o);
    final data = o.path.contains('/list/page')
        ? '{"status":200,"message":"ok","data":{"items":[{"id":"s1","type":"STORE","parent":"sub-1","hostName":"نهاد","meta":{"name":"مكتب الورود"}}],"page":0,"size":50,"hasMore":false}}'
        : '{"status":200,"message":"ok","data":"s1"}';
    return ResponseBody.fromString(data, 200, headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PROD-107 Arabic as people type it', () {
    test('أ/إ/آ = ا, ة = ه, ى = ي, no tatweel, Arabic digits', () {
      expect(foldedContains('مكتب أحمد للموبايل', 'احمد'), isTrue);
      expect(foldedContains('مكتبه الرافدين', 'مكتبة'), isTrue);
      expect(foldedContains('اسواق على', 'علي'), isTrue);
      expect(foldedContains('مكتـــب الورود', 'مكتب'), isTrue);
      expect(foldArabic('٠٧٧٠'), '0770');
      expect(foldedContains('مكتب الورود', 'زين'), isFalse);
    });

    test('the transfer box finds a recipient the same way', () {
      const shop = EntitySummaryRow(id: 'store-1', name: 'مكتبة المصطفى', ownerName: 'علي فلاح', ownerPhone: '07712733900');
      expect(recipientMatches(shop, 'مكتبه المصطفي'), isTrue);
      expect(recipientMatches(shop, '٧٧١٢٧٣٣٩'), isTrue, reason: 'Arabic digits find the phone');
      expect(recipientMatches(shop, 'حازم'), isFalse);
    });
  });

  group('PROD-107 / 109 the calls', () {
    late _Recorder host;
    late PosAdminRepository repo;
    late ProviderContainer c;

    setUp(() {
      SharedPreferences.setMockInitialValues({'jwt_token': 'header.payload.sig'});
      c = ProviderContainer();
      host = _Recorder();
      c.read(dioProvider).httpClientAdapter = host;
      repo = PosAdminRepository(c.read(apiClientProvider));
    });
    tearDown(() => c.dispose());

    test('a search asks for the whole tree, and each result says whose shop it is', () async {
      final page = await repo.listPaged(entityId: 'main-1', q: 'ورود', tree: true);
      expect(host.calls.single.queryParameters['tree'], true);
      expect(host.calls.single.queryParameters['entityId'], 'main-1');
      expect(page.items.single.hostName, 'نهاد');
    });

    test('a plain list does not', () async {
      await repo.listPaged(entityId: 'main-1');
      expect(host.calls.single.queryParameters.containsKey('tree'), isFalse);
    });

    test('moving sends the shop, the new agent and the code', () async {
      await repo.move(entityId: 's1', toId: 'sub-2', totp: '123456');
      final o = host.calls.single;
      expect(o.method, 'POST');
      expect(o.path, endsWith('/api/pos-users/move'));
      expect(o.queryParameters, {'entityId': 's1', 'toId': 'sub-2', 'totp': '123456'});
    });

    test('hostName is read, and never sent back on an update', () {
      final e = Entity.fromJson({'id': 's1', 'type': 'STORE', 'hostName': 'نهاد', 'meta': {'name': 'x'}});
      expect(e.hostName, 'نهاد');
      expect(e.toJson().containsKey('hostName'), isFalse);
      expect(e.copyWith(active: false).hostName, 'نهاد');
    });
  });
}
