import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/balance_transfer/presentation/transfers_page.dart';
import 'package:inteshar/features/dashboard/presentation/dashboard_page.dart';
import 'package:inteshar/features/entities/data/entity_repository.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/entities/presentation/entity_directory_page.dart';
import 'package:inteshar/features/pos_admin/presentation/pos_admin_page.dart';
import 'package:inteshar/features/pricing/data/pricing_repository.dart';
import 'package:inteshar/l10n/app_localizations.dart';

import 'suppliers/rabiaa_kit.dart' show loadAppFonts;

/// PROD-137 (Ammar, 20 Dec): «main agent's pages are taking so long to load but on hq is normal».
///
/// The main agent's home page, «التحويلات» and «إدارة نقاط البيع» each downloaded the balance of EVERY account in
/// its network — 200 rows a request, one request after the other — before showing anything: 60 requests and 21–27
/// seconds with 8,264 accounts under it, and the same again after every transfer. They now ask the server for what
/// is on the screen. These tests pin the requests each page makes; the network here is as large as the real one, so
/// a page that went back to "download everything" would be caught by its request count.
class _FakeApi extends ApiClient {
  _FakeApi() : super(Dio());

  /// Every request, as `GET /path?k=v&…` or `POST /path`.
  final calls = <String>[];
  final posted = <({String path, dynamic data})>[];

  /// Shops directly under the agent: more than one request brings.
  static const shopCount = 3474;
  static const subAgentCount = 2;

  bool creditFails = false;
  bool bulkFails = false;

  Response<dynamic> _ok(String path, dynamic data) => Response(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
      data: {'status': 200, 'message': 'ok', 'data': data});

  Map<String, dynamic> _shopRow(int i) => {
        'id': 'shop-$i',
        'name': 'محل ${i.toString().padLeft(4, '0')}',
        'type': 'STORE',
        'parentId': 'me',
        'ownerName': 'مالك $i',
        'ownerPhone': '0770000${i.toString().padLeft(4, '0')}',
      };

  // PROD-144: an agent the same search finds — on the other tab.
  static const _roseAgent = {'id': 'sub-rose', 'name': 'وكيل الورود', 'type': 'AGENT2', 'parentId': 'me'};

  static const _rose = {
    'id': 'shop-rose',
    'name': 'مكتب الورود',
    'type': 'STORE',
    'parentId': 'me',
    'ownerName': 'علي حسن',
    'ownerPhone': '07712733900',
  };

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    final p = params ?? const <String, dynamic>{};
    calls.add('GET $path${p.isEmpty ? '' : '?${p.entries.map((e) => '${e.key}=${e.value}').join('&')}'}');
    if (path == '/api/balance') return _ok(path, {'entityId': 'me', 'available': 1000000, 'tier': 'AGENT1'});
    if (path == '/api/balance/grants') return _ok(path, []);
    if (path == '/api/inventory/product/summaryByEntity') return _ok(path, []);
    if (path == '/api/balance/children-credit') {
      if (creditFails) throw const ApiException('Not Found', 404);
      return _ok(path, {
        'total': shopCount + subAgentCount,
        'dry': 3400,
        'lowest': [
          for (var i = 0; i < 8; i++)
            {'id': 'shop-$i', 'name': 'محل $i', 'type': 'STORE', 'ownerName': 'مالك $i', 'ownerPhone': '0770000000$i', 'available': 0},
        ],
      });
    }
    if (path == '/api/entity/children') {
      final size = (p['size'] as int?) ?? 50;
      final q = p['q'] as String?;
      final type = p['type'] as String?;
      if (q != null) {
        // PROD-144: a search is asked per kind (`type`), and the server answers within it.
        final kinds = type?.split(',');
        final matches = [
          _rose,
          _roseAgent,
          for (var i = 0; i < subAgentCount; i++) {'id': 'sub-$i', 'name': 'وكيل $i', 'type': 'AGENT2', 'parentId': 'me'},
        ].where((r) => (r['name'] as String).contains(q) && (kinds == null || kinds.contains(r['type'])));
        return _ok(path, {'items': matches.toList(), 'hasMore': false});
      }
      if (type == 'STORE') {
        return _ok(path, {'items': [for (var i = 0; i < size; i++) _shopRow(i)], 'hasMore': true});
      }
      if (type == 'AGENT1,AGENT2') {
        return _ok(path, {
          'items': [
            for (var i = 0; i < subAgentCount; i++) {'id': 'sub-$i', 'name': 'وكيل $i', 'type': 'AGENT2', 'parentId': 'me'},
          ],
          'hasMore': false,
        });
      }
      // No filter: the tree view's children of a node, a page at a time.
      return _ok(path, {
        'items': [
          for (var i = 0; i < subAgentCount; i++) {'id': 'sub-$i', 'name': 'وكيل $i', 'type': 'AGENT2', 'parentId': 'me'},
          for (var i = 0; i < size - subAgentCount; i++) _shopRow(i),
        ],
        'hasMore': true,
      });
    }
    if (path == '/api/entity/search') {
      return _ok(path, {'items': [for (var i = 0; i < 50; i++) _shopRow(i)], 'hasMore': true});
    }
    if (path == '/api/entity/read') {
      return _ok(path, {'id': 'me', 'meta': {'name': 'الانتشار'}, 'type': 'AGENT1'});
    }
    if (path == '/api/pos-quota') return _ok(path, {'entityId': 'me', 'tier': 'AGENT1', 'total': 4000, 'used': 3474, 'available': 526});
    if (path == '/api/pos-users/list/page') {
      return _ok(path, {
        'items': [
          for (var i = 0; i < 50; i++)
            {
              'id': 'shop-$i',
              'meta': {'name': 'محل ${i.toString().padLeft(4, '0')}', 'governorates': ['BAGHDAD']},
              'type': 'STORE',
              'parent': 'me',
              'users': [
                {'id': 'u$i', 'phone': '0770000${i.toString().padLeft(4, '0')}', 'role': 'USER', 'isPos': true},
              ],
            },
        ],
        'hasMore': true,
      });
    }
    if (path == '/api/reports/sales') return _ok(path, []);
    return _ok(path, {'items': [], 'hasMore': false});
  }

  @override
  Future<Response<dynamic>> post(String path, {dynamic data, Map<String, dynamic>? params}) async {
    calls.add('POST $path');
    posted.add((path: path, data: data));
    if (path == '/api/balance/bulk') {
      if (bulkFails) throw const ApiException('boom', 500);
      final ids = ((data as Map)['ids'] as List).cast<String>();
      return _ok(path, {
        for (final id in ids)
          id: id == 'shop-rose' ? 7500 : (id.startsWith('shop-') ? int.parse(id.substring(5)) * 1000 : 250000),
      });
    }
    return _ok(path, null);
  }

  Iterable<String> get rosterCalls => calls.where((c) => c.contains('/api/reports/balances'));
  Iterable<String> callsTo(String path) => calls.where((c) => c.contains(' $path'));
}

class _Auth extends AuthController {
  _Auth(this.type);
  final EntityType type;
  static const caps = {Capability.CREATE_TRANSACTIONS, Capability.VIEW_REPORTS, Capability.MANAGE_POS};
  @override
  Future<AuthState> build() async => AuthAuthenticated(
        entity: Entity(
          id: 'me',
          meta: const EntityMeta(name: 'الانتشار'),
          type: type,
          // The session knows the agent has children; the page must not download them to find that out.
          childrenIds: type == EntityType.STORE ? const [] : [for (var i = 0; i < 20; i++) 'c$i'],
        ),
        role: UserRole.ADMIN,
        effectiveCapabilities: caps,
      );
}

Future<_FakeApi> _open(WidgetTester tester, Widget page,
    {EntityType type = EntityType.AGENT1, _FakeApi? api, Size size = const Size(1200, 1600)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final fake = api ?? _FakeApi();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(fake),
      authStateProvider.overrideWith(() => _Auth(type)),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Consumer(
        builder: (_, ref, _) => ref.watch(authStateProvider).hasValue ? Scaffold(body: page) : const SizedBox(),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return fake;
}

void main() {
  group('home page', () {
    testWidgets('asks for the children\'s credit ONCE — no balances list, no children list', (tester) async {
      final api = await _open(tester, const DashboardPage());

      expect(api.callsTo('/api/balance/children-credit'), hasLength(1));
      expect(api.rosterCalls, isEmpty, reason: 'this was 22 requests in a row for the main agent');
      expect(api.callsTo('/api/entity/children'), isEmpty);
      expect(api.calls.length, lessThanOrEqualTo(5), reason: 'the whole page: ${api.calls}');
    });

    testWidgets('the tile and the card count EVERY account under the agent, as the server counted them', (tester) async {
      await _open(tester, const DashboardPage());

      expect(find.text('Accounts out of credit'), findsOneWidget);
      expect(find.text('3,400'), findsOneWidget, reason: 'not «of the first 200 children»');
      expect(find.text('of 3,476 accounts'), findsOneWidget);
      expect(find.text('3,400 out of credit'), findsOneWidget);
      // The poorest few, each shop with its owner and phone (PROD-077), then how many are not listed.
      expect(find.text('محل 0'), findsOneWidget);
      expect(find.text('مالك 0 · 07700000000'), findsOneWidget);
      expect(find.text('محل 7'), findsOneWidget);
      expect(find.text('and 3,468 more'), findsOneWidget);
    });

    testWidgets('a server that will not say shows no credit figures — never a zero', (tester) async {
      final api = _FakeApi()..creditFails = true;
      await _open(tester, const DashboardPage(), api: api);

      expect(find.text('Accounts out of credit'), findsNothing);
      expect(find.text('Account credit'), findsNothing);
      expect(find.text('Balance'), findsWidgets, reason: 'the rest of the page still loads');
      expect(api.rosterCalls, isEmpty, reason: 'and it does not fall back to downloading the network');
    });

    testWidgets('PROD-201: on a phone the balance is one line, not a number cut in two', (tester) async {
      await tester.runAsync(loadAppFonts);
      await _open(tester, const DashboardPage(), size: const Size(360, 1600));
      final balance = find.textContaining('1,000,000').first;
      expect(tester.widget<Text>(balance).maxLines, 1);
      expect(tester.getRect(balance).height, lessThanOrEqualTo(33));
      expect(find.ancestor(of: balance, matching: find.byType(FittedBox)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a shop has nobody under it and does not ask', (tester) async {
      final api = await _open(tester, const DashboardPage(), type: EntityType.STORE);
      expect(api.callsTo('/api/balance/children-credit'), isEmpty);
      expect(api.rosterCalls, isEmpty);
    });
  });

  group('transfers page', () {
    testWidgets('opens with the first rows of each kind — 6 requests, whatever the size of the network', (tester) async {
      final api = await _open(tester, const TransfersPage());

      expect(api.rosterCalls, isEmpty, reason: 'this was 42 requests in a row for the main agent');
      final children = api.callsTo('/api/entity/children').toList();
      expect(children, hasLength(2), reason: 'one page of shops, one of agents — it was 18 pages: $children');
      expect(children.where((c) => c.contains('type=STORE') && c.contains('size=50')), hasLength(1));
      expect(children.where((c) => c.contains('type=AGENT1,AGENT2') && c.contains('size=50')), hasLength(1));
      expect(api.callsTo('/api/balance/bulk'), hasLength(2), reason: 'the balances of those rows');
      expect(api.calls.length, 6, reason: '${api.calls}');
    });

    testWidgets('the recipient box lists the first shops, says there are more, and how to reach them', (tester) async {
      await _open(tester, const TransfersPage());
      await tester.tap(find.byKey(const Key('transfer-new')));
      await tester.pumpAndSettle();

      expect(find.text('POS (50+)'), findsOneWidget, reason: 'more than one request brings');
      expect(find.text('Agents (2)'), findsOneWidget);
      expect(find.text('محل 0000'), findsOneWidget);
      expect(find.byKey(const Key('transfer-more-hint')), findsOneWidget);
      expect(find.byKey(const Key('transfer-search')), findsOneWidget);
    });

    testWidgets('PROD-144: a search asks the server once per kind; a tab lists its own matches, each tab says how many',
        (tester) async {
      final api = await _open(tester, const TransfersPage());
      await tester.tap(find.byKey(const Key('transfer-new')));
      await tester.pumpAndSettle();
      api.calls.clear();

      await tester.enterText(find.byKey(const Key('transfer-search')), 'ورود');
      await tester.pump(const Duration(milliseconds: 100));
      expect(api.calls, isEmpty, reason: 'it waits for a pause in typing');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      final asked = api.callsTo('/api/entity/children').toList();
      expect(asked, hasLength(2), reason: 'one search per kind: $asked');
      expect(asked.every((c) => c.contains('q=ورود')), isTrue);
      expect(asked.where((c) => c.contains('type=STORE')), hasLength(1));
      expect(asked.where((c) => c.contains('type=AGENT1,AGENT2')), hasLength(1));
      // The POS tab is selected: its own match only; the agent the search found is counted on its tab.
      expect(find.text('POS (1)'), findsOneWidget);
      expect(find.text('Agents (1)'), findsOneWidget);
      expect(find.text('مكتب الورود'), findsOneWidget);
      expect(find.text('وكيل الورود'), findsNothing, reason: 'Ammar: the tabs must separate the two kinds');
      expect(find.text('محل 0000'), findsNothing, reason: 'the list is the answer to the search');

      await tester.tap(find.text('Agents (1)'));
      await tester.pumpAndSettle();
      expect(find.text('وكيل الورود'), findsOneWidget);
      expect(find.text('مكتب الورود'), findsNothing);
      expect(api.callsTo('/api/entity/children'), hasLength(2), reason: 'a tab change asks nothing more');

      await tester.tap(find.text('POS (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('مكتب الورود'));
      await tester.pumpAndSettle();
      expect(find.text('Recipient balance'), findsOneWidget);
      // What it has, and what it will have (nothing typed yet): the same figure twice.
      expect(find.textContaining('7,500'), findsNWidgets(2), reason: 'read for the rows on screen');
    });

    testWidgets('PROD-144: a tab with no match says how many the other tab has', (tester) async {
      await _open(tester, const TransfersPage());
      await tester.tap(find.byKey(const Key('transfer-new')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('transfer-search')), 'وكيل');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('POS (0)'), findsOneWidget);
      expect(find.text('Agents (3)'), findsOneWidget);
      expect(find.text('No matches here — 3 under Agents'), findsOneWidget);
    });

    testWidgets('a search nothing matches says so; clearing it brings the first rows back', (tester) async {
      await _open(tester, const TransfersPage());
      await tester.tap(find.byKey(const Key('transfer-new')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('transfer-search')), 'لا يوجد');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('No matching accounts'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('transfer-search')), '');
      await tester.pumpAndSettle();
      expect(find.text('محل 0000'), findsOneWidget);
    });

    testWidgets('after a transfer the page reads the balance and the ledger again — not the network', (tester) async {
      final api = await _open(tester, const TransfersPage());
      await tester.tap(find.byKey(const Key('transfer-new')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('transfer-search')), 'ورود');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await tester.tap(find.text('مكتب الورود'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Amount (IQD)'), '5000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send')); // arms
      await tester.pumpAndSettle();
      api.calls.clear();
      await tester.tap(find.textContaining('Confirm: send')); // commits
      await tester.pumpAndSettle();

      final grant = api.posted.where((p) => p.path == '/api/balance/grant').single;
      expect(grant.data, {'destId': 'shop-rose', 'amount': 5000});
      expect(api.calls.first, 'POST /api/balance/grant');
      expect(api.rosterCalls, isEmpty);
      expect(api.calls.length, 7, reason: 'the transfer, then the page\'s 6 requests — it was 60: ${api.calls}');
      expect(find.textContaining('Sent 5,000'), findsOneWidget, reason: 'the confirmation no longer waits 20 seconds');
    });

    testWidgets('balances that cannot be read cost the readout only', (tester) async {
      final api = _FakeApi()..bulkFails = true;
      await _open(tester, const TransfersPage(), api: api);
      await tester.tap(find.byKey(const Key('transfer-new')));
      await tester.pumpAndSettle();

      expect(find.text('محل 0000'), findsOneWidget, reason: 'the recipients are still there');
      await tester.tap(find.text('محل 0000'));
      await tester.pumpAndSettle();
      expect(find.text('Recipient balance'), findsNothing, reason: 'no figure rather than a made-up zero');
    });
  });

  group('«إدارة نقاط البيع»', () {
    testWidgets('reads the balances of the 50 shops on screen in one request', (tester) async {
      final api = await _open(tester, const PosAdminPage());

      expect(api.rosterCalls, isEmpty, reason: 'this was 22 requests in a row, and again for every search');
      final bulk = api.posted.where((p) => p.path == '/api/balance/bulk').toList();
      expect(bulk, hasLength(1));
      expect(((bulk.single.data as Map)['ids'] as List), [for (var i = 0; i < 50; i++) 'shop-$i']);
      expect(find.textContaining('3,000'), findsWidgets, reason: 'shop-3 has 3,000');
    });

    testWidgets('a search asks for the list and the balances of what it found — nothing else', (tester) async {
      final api = await _open(tester, const PosAdminPage());
      api.calls.clear();
      await tester.enterText(find.byType(TextField).first, 'محل');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(api.rosterCalls, isEmpty);
      expect(api.callsTo('/api/balance/bulk'), hasLength(1));
      expect(api.calls.length, lessThanOrEqualTo(3), reason: 'quota, the list, the balances: ${api.calls}');
    });
  });

  group('«الشبكة»', () {
    testWidgets('reads the balances of the rows on screen, not the balances list of the network', (tester) async {
      final api = await _open(tester, const EntityDirectoryPage(initialMode: EntityViewMode.list));

      expect(api.rosterCalls, isEmpty, reason: 'this was 5 requests, each reading the whole network on the server');
      final bulk = api.posted.where((p) => p.path == '/api/balance/bulk').toList();
      expect(bulk, isNotEmpty);
      final asked = {for (final b in bulk) ...((b.data as Map)['ids'] as List).cast<String>()};
      expect(asked, {for (var i = 0; i < 50; i++) 'shop-$i'});
    });
  });

  group('data layer', () {
    test('balancesOf asks 200 accounts a call and merges the answers', () async {
      final api = _FakeApi();
      final ids = [for (var i = 0; i < 450; i++) 'shop-$i', 'shop-7', ''];
      final got = await PricingRepository(api).balancesOf(ids);

      final sizes = [for (final p in api.posted) ((p.data as Map)['ids'] as List).length];
      expect(sizes, [200, 200, 50], reason: 'repeats and blanks dropped, then 200 a call');
      expect(got.length, 450);
      expect(got['shop-449'], 449000);
    });

    test('balancesOf with nothing to ask makes no request', () async {
      final api = _FakeApi();
      expect(await PricingRepository(api).balancesOf(const []), isEmpty);
      expect(api.calls, isEmpty);
    });

    test('children passes the search text and the tiers to the server', () async {
      final api = _FakeApi();
      await EntityRepository(api).children('me', size: 50, q: '  ورود ', types: const [EntityType.STORE]);
      expect(api.calls.single, 'GET /api/entity/children?parentId=me&page=0&size=50&q=ورود&type=STORE');

      api.calls.clear();
      await EntityRepository(api).children('me');
      expect(api.calls.single, isNot(contains('q=')));
      expect(api.calls.single, isNot(contains('type=')));
    });

    // PROD-191 (Ammar, 31 Dec): the recipient box listed an archived shop beside the live one of the same name.
    test('archived shops come only where a page asks for them', () async {
      final api = _FakeApi();
      await EntityRepository(api).children('me');
      await EntityRepository(api).search(q: 'شكيب');
      expect(api.calls.join(' '), isNot(contains('withArchived')));

      api.calls.clear();
      await EntityRepository(api).children('me', withArchived: true);
      await EntityRepository(api).search(q: 'شكيب', withArchived: true);
      expect(api.calls, everyElement(contains('withArchived=true')));
    });

    testWidgets('a new transfer never asks for archived shops', (tester) async {
      final api = await _open(tester, const TransfersPage());
      await tester.tap(find.byKey(const Key('transfer-new')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('transfer-search')), 'ورود');
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(api.callsTo('/api/entity/children'), isNotEmpty);
      expect(api.calls.join(' '), isNot(contains('withArchived')));
    });
  });
}
