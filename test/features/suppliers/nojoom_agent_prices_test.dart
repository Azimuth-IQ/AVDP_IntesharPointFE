import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_page.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_prices_view.dart';
import 'package:inteshar/l10n/app_localizations.dart';

/// PROD-133, the owner (24 Dec 2026): «price management per agent — we set the price of the 1-month card for the main
/// agent, then his children follow, or for a sub-agent, then his children follow; what I see is only per
/// governorate». The Prices tab now opens on the agents, and an agent's card has ONE price.
const _month = 'NJ-1M';

Map<String, dynamic> _row(String gov, {double public = 25000, double cost = 21500, double? own, double? ownAll, double? inherited, String? from}) => {
      'sku': _month,
      'name': 'شهر واحد',
      'governorate': gov,
      'publicPrice': public,
      'vendorPrice': cost,
      'inherited': inherited ?? public,
      'inheritedFrom': from,
      'own': own,
      'ownAll': ownAll,
      'price': own ?? ownAll ?? inherited ?? public,
      'published': true,
    };

class _FakeApi extends ApiClient {
  _FakeApi(this.pages) : super(Dio());

  /// entityId ('' = HQ) → its price page rows.
  final Map<String, List<Map<String, dynamic>>> pages;
  List<Map<String, dynamic>> accounts = [
    {'entityId': 'm1', 'name': 'وكيل الكرادة', 'type': 'AGENT1', 'parentId': 'hq', 'own': [
      {'sku': _month, 'name': 'شهر واحد', 'governorate': null, 'price': 23000},
    ]},
    {'entityId': 'm2', 'name': 'وكيل البصرة', 'type': 'AGENT1', 'parentId': 'hq', 'own': []},
    {'entityId': 's1', 'name': 'وكيل العرصات', 'type': 'AGENT2', 'parentId': 'm1', 'own': []},
    {'entityId': 's2', 'name': 'وكيل الجادرية', 'type': 'AGENT2', 'parentId': 'm1', 'own': [
      {'sku': _month, 'name': 'شهر واحد', 'governorate': 'BAGHDAD', 'price': 22500},
    ]},
  ];
  final posted = <({String path, Map<String, dynamic> data})>[];
  int below = 0;

  Response<dynamic> _ok(String path, dynamic data) => Response(
      requestOptions: RequestOptions(path: path), statusCode: 200, data: {'status': 200, 'message': 'ok', 'data': data});

  Map<String, dynamic> _page(String id) => {
        'entityId': id.isEmpty ? 'hq' : id,
        'entityType': id.isEmpty ? 'INTESHAR' : id.startsWith('m') ? 'AGENT1' : 'AGENT2',
        'synced': (pages[id] ?? const []).every((r) => r['own'] == null && r['ownAll'] == null),
        'rows': pages[id] ?? const [],
      };

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    if (path == Endpoints.nojoomPriceAccounts) return _ok(path, accounts);
    if (path == Endpoints.nojoomPrices) return _ok(path, _page(params?['entityId'] as String? ?? ''));
    if (path == Endpoints.nojoomMe) {
      return _ok(path, {
        'enabled': true,
        'entityId': 'hq',
        'type': 'INTESHAR',
        'hq': {'mode': 'WALLET', 'walletType': 'limited', 'walletUnreadable': true},
      });
    }
    return _ok(path, null);
  }

  @override
  Future<Response<dynamic>> post(String path, {dynamic data, Map<String, dynamic>? params}) async {
    posted.add((path: path, data: (data as Map).cast<String, dynamic>()));
    final id = data['entityId'] as String;
    return _ok(path, path == Endpoints.nojoomPrices ? {'belowVendorPrice': below, 'page': _page(id == 'hq' ? '' : id)} : _page(id));
  }
}

class _HqSession extends AuthController {
  @override
  Future<AuthState> build() async => AuthAuthenticated(
        entity: Entity.fromJson({'id': 'hq', 'type': 'INTESHAR', 'meta': {'name': 'انتشار'}}),
        role: UserRole.ADMIN,
      );
}

Future<_FakeApi> _open(WidgetTester tester, _FakeApi api, {Widget page = const NojoomPricesView()}) async {
  tester.view.physicalSize = const Size(360, 1400); // a small phone, in the app's own font: no overflow stripes
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(ProviderScope(
    overrides: [apiClientProvider.overrideWithValue(api), authStateProvider.overrideWith(_HqSession.new)],
    child: MaterialApp(
      theme: buildBrandThemes().light,
      locale: const Locale('ar'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: page),
    ),
  ));
  await tester.pumpAndSettle();
  return api;
}

Finder _agent(String id) => find.byKey(ValueKey('nojoom-prices-$id'));
Finder _price(String gov) => find.byKey(ValueKey('nojoom-price-$_month|$gov'));

Future<void> _save(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('nojoom-prices-save')));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    Future<void> load(String family, String dir) async {
      final loader = FontLoader(family);
      for (final f in Directory(dir).listSync().whereType<File>()) {
        if (RegExp(r'\.(ttf|otf)$').hasMatch(f.path)) {
          loader.addFont(Future.value(ByteData.view(f.readAsBytesSync().buffer)));
        }
      }
      await loader.load();
    }

    await load('CodecPro', 'assets/fonts');
    await load('JetBrainsMono', 'assets/fonts/mono');
  });

  final hqRows = [_row('BAGHDAD'), _row('BASRA', public: 20000, cost: 16500)];

  testWidgets('the tab opens on the agents: whose price each one has, sub-agents under their main agent', (tester) async {
    await _open(tester, _FakeApi({'': hqRows}));

    expect(find.descendant(of: _agent('m1'), matching: find.text('شهر واحد: 23,000')), findsOneWidget);
    expect(find.descendant(of: _agent('m2'), matching: find.textContaining('يتبع سعر الإدارة')), findsOneWidget);
    expect(_agent('s1'), findsNothing, reason: 'closed until asked for');

    await tester.tap(find.byKey(const ValueKey('nojoom-prices-subs-m1')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: _agent('s1'), matching: find.textContaining('يتبع وكيل الكرادة')), findsOneWidget);
    expect(find.descendant(of: _agent('s2'), matching: find.text('شهر واحد · بغداد: 22,500')), findsOneWidget);
  });

  testWidgets('a search finds a sub-agent and opens its main agent', (tester) async {
    await _open(tester, _FakeApi({'': hqRows}));
    await tester.enterText(find.byType(TextField).first, 'العرصات');
    await tester.pumpAndSettle();
    expect(_agent('s1'), findsOneWidget);
    expect(_agent('m1'), findsOneWidget);
    expect(_agent('s2'), findsNothing);
    expect(_agent('m2'), findsNothing);
  });

  testWidgets('one price for a main agent: typed once, sent for the card everywhere, its effect shown before saving', (tester) async {
    final api = await _open(tester, _FakeApi({'': hqRows, 'm2': hqRows}));
    await tester.tap(_agent('m2'));
    await tester.pumpAndSettle();

    expect(_price('*'), findsOneWidget, reason: 'one field for the card');
    expect(_price('BAGHDAD'), findsNothing, reason: 'no field per governorate unless asked for');
    expect(find.text('يدفع 25,000'), findsOneWidget);
    expect(find.text('يدفع 20,000'), findsOneWidget);

    await tester.enterText(_price('*'), '21000');
    await tester.pumpAndSettle();
    expect(find.text('يدفع 21,000'), findsNWidgets(2));
    expect(find.text('أقل من كلفتنا'), findsOneWidget, reason: 'Baghdad costs us 21,500');
    expect(find.text('أعلى من السعر العام'), findsOneWidget, reason: 'Basra sells at 20,000');

    api.below = 1;
    await _save(tester);
    expect(api.posted.single.path, Endpoints.nojoomPrices);
    expect(api.posted.single.data['entityId'], 'm2');
    expect(api.posted.single.data['prices'], [
      {'sku': _month, 'governorate': '*', 'price': 21000.0},
    ]);
    expect(find.textContaining('أقل مما تأخذه نجوم منا'), findsOneWidget, reason: 'the warning shows over the sheet');
  });

  testWidgets('a governorate can still have its own price, and an agent that has one opens on it', (tester) async {
    final api = await _open(tester, _FakeApi({
      '': hqRows,
      'm1': [_row('BAGHDAD', ownAll: 23000), _row('BASRA', public: 20000, cost: 16500, ownAll: 23000)],
      's2': [_row('BAGHDAD', own: 22500, inherited: 23000, from: 'وكيل الكرادة'), _row('BASRA', public: 20000, cost: 16500, inherited: 23000)],
    }));
    await tester.tap(_agent('m1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nojoom-price-split-$_month')));
    await tester.pumpAndSettle();
    await tester.enterText(_price('BASRA'), '19000');
    await tester.pumpAndSettle();
    await _save(tester);
    expect(api.posted.single.data['prices'], [
      {'sku': _month, 'governorate': 'BASRA', 'price': 19000.0},
    ]);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('nojoom-prices-subs-m1')));
    await tester.pumpAndSettle();
    await tester.tap(_agent('s2'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_price('BAGHDAD')).controller!.text, '22,500');
    expect(_price('BASRA'), findsOneWidget);
  });

  testWidgets('an agent of one governorate has one field, and saving moves an old per-governorate price into it', (tester) async {
    final api = await _open(tester, _FakeApi({'': hqRows, 'm2': [_row('BASRA', public: 20000, cost: 16500, own: 19500)]}));
    await tester.tap(_agent('m2'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_price('*')).controller!.text, '19,500');
    expect(find.byKey(const ValueKey('nojoom-price-split-$_month')), findsNothing);

    await tester.enterText(_price('*'), '');
    await tester.pumpAndSettle();
    await _save(tester);
    expect(api.posted.single.data['prices'], [
      {'sku': _month, 'governorate': '*', 'price': null},
      {'sku': _month, 'governorate': 'BASRA', 'price': null},
    ], reason: 'empty = follows the level above again');
  });

  testWidgets('HQ prices per governorate, as Nojoom does', (tester) async {
    final api = await _open(tester, _FakeApi({'': hqRows}));
    await tester.tap(find.byKey(const ValueKey('nojoom-prices-hq')));
    await tester.pumpAndSettle();
    expect(_price('*'), findsNothing);
    await tester.enterText(_price('BAGHDAD'), '24000');
    await tester.pumpAndSettle();
    await _save(tester);
    expect(api.posted.single.data, {
      'entityId': 'hq',
      'prices': [
        {'sku': _month, 'governorate': 'BAGHDAD', 'price': 24000.0},
      ],
    });
  });

  testWidgets('Nojoom not answering: HQ reads the whole line on a phone (it was a pill, cut at the edge)', (tester) async {
    await _open(tester, _FakeApi({'': hqRows}), page: const NojoomPage());
    final line = tester.getRect(find.byKey(const ValueKey('nojoom-not-answering')));
    expect(line.left, greaterThan(16));
    expect(line.right, lessThan(360 - 16));
    expect(line.height, greaterThan(20), reason: 'it wraps onto a second line');
  });

  testWidgets('nothing changed sends nothing; «follow» asks first, then clears the agent', (tester) async {
    final api = await _open(tester, _FakeApi({'': hqRows, 'm1': [_row('BAGHDAD', ownAll: 23000)]}));
    await tester.tap(_agent('m1'));
    await tester.pumpAndSettle();
    await _save(tester);
    expect(api.posted, isEmpty);
    await tester.tap(find.byKey(const ValueKey('nojoom-prices-follow')));
    await tester.pumpAndSettle();
    expect(api.posted, isEmpty, reason: 'asks first');
    await tester.tap(find.text('اتباع المستوى الأعلى').last);
    await tester.pumpAndSettle();
    expect(api.posted.single.path, Endpoints.nojoomPricesSync);
    expect(api.posted.single.data, {'entityId': 'm1'});
  });
}
