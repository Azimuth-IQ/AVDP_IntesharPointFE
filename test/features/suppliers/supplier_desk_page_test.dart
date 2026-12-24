import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_cards_view.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_page.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_prices_view.dart';
import 'package:inteshar/features/suppliers/presentation/supplier_desk_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';

/// PROD-133, the owner (24 Dec 2026), on HQ's Suppliers page: «the catalogue of Nojoom from the API that is shown
/// within this page is not clear», and «check doubtful sales … what does this button do». The catalogue is now one
/// table per card, and the button is there only while a sale waits, with what it does written beside it.
///
/// The catalogue below is UAT's on that day: two cards, four governorates, Nojoom's own Arabic province names.
Map<String, dynamic> _offer(String id, String gov, double cost, double public, bool inStock) =>
    {'offerId': id, 'governorate': gov, 'vendorPrice': cost, 'publicPrice': public, 'price': public, 'inStock': inStock};

final _cards = [
  // As the server sends them: what is not on sale yet comes first, governorates by code.
  {
    'sku': 'NJ-6M', 'name': 'Nojoom Alrabiaa 6 Month', 'published': false, 'addedBySync': true,
    'offers': [_offer('6-anb', 'ANBAR', 85000, 90000, false), _offer('6-bgd', 'BAGHDAD', 105000, 110000, true), _offer('6-bsr', 'BASRA', 85000, 90000, false)],
  },
  {
    'sku': 'NJ-1M', 'name': 'Nojoom Alrabiaa 1 Month', 'published': true, 'addedBySync': true,
    'offers': [
      _offer('1-anb', 'ANBAR', 16500, 18000, false),
      _offer('1-bgd', 'BAGHDAD', 21500, 25000, true),
      _offer('1-bsr', 'BASRA', 16500, 18000, true),
      _offer('1-njf', 'NAJAF', 18500, 20000, false),
    ],
  },
];

class _FakeApi extends ApiClient {
  _FakeApi({this.unfiled = const [], this.waiting = const [], this.check = const {}, this.afterCheck, this.enabled = true}) : super(Dio());

  final List<Map<String, dynamic>> unfiled;
  List<Map<String, dynamic>> waiting; // the sales without an answer
  final Map<String, dynamic> check; // what asking again leads to
  final List<Map<String, dynamic>>? afterCheck;
  final bool enabled;
  final posted = <({String path, dynamic data})>[];
  final read = <String>[];

  Response<dynamic> _ok(String path, dynamic data) => Response(
      requestOptions: RequestOptions(path: path), statusCode: 200, data: {'status': 200, 'message': 'ok', 'data': data});

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    read.add(path);
    if (path == Endpoints.supplierStatus) {
      int of(String status) => waiting.where((o) => o['status'] == status).length;
      return _ok(path, {'enabled': enabled, 'nojoomMode': 'live', 'orders': {'UNKNOWN': of('UNKNOWN'), 'NEEDS_REVIEW': of('NEEDS_REVIEW')}});
    }
    if (path == Endpoints.nojoomCards) return _ok(path, {'cards': _cards, 'unfiled': unfiled, 'lastSyncedAt': '2026-12-24T11:00:00Z'});
    if (path == Endpoints.supplierOrders) return _ok(path, params?['status'] == 'REVIEW' ? waiting : const []);
    if (path == Endpoints.supplierStatement) return _ok(path, {'month': '2026-12'});
    if (path == Endpoints.definitionReadAll) return _ok(path, const []);
    if (path == Endpoints.nojoomMe) return _ok(path, {'enabled': true, 'entityId': 'hq', 'type': 'INTESHAR'});
    if (path == Endpoints.nojoomPrices) return _ok(path, {'entityId': 'hq', 'entityType': 'INTESHAR', 'rows': const []});
    if (path == Endpoints.nojoomPriceAccounts) return _ok(path, const []);
    return _ok(path, null);
  }

  @override
  Future<Response<dynamic>> post(String path, {dynamic data, Map<String, dynamic>? params}) async {
    posted.add((path: path, data: data));
    if (path == Endpoints.supplierReconcile) {
      waiting = afterCheck ?? waiting;
      return _ok(path, check);
    }
    if (path == Endpoints.supplierSync) return _ok(path, 7);
    return _ok(path, null);
  }
}

class _HqSession extends AuthController {
  @override
  Future<AuthState> build() async => AuthAuthenticated(
        entity: Entity.fromJson({'id': 'hq', 'type': 'INTESHAR', 'meta': {'name': 'انتشار'}}),
        role: UserRole.ADMIN,
      );
}

Future<_FakeApi> _open(WidgetTester tester, _FakeApi api, {String lang = 'en', double width = 360}) async {
  tester.view.physicalSize = Size(width, 2600); // 360 = a small phone, in the app's own font: no overflow stripes
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(initialLocation: '/hq/suppliers', routes: [
    GoRoute(path: '/hq/suppliers', builder: (_, _) => const Scaffold(body: SupplierDeskPage())),
    GoRoute(path: '/hq/nojoom', builder: (_, st) => Scaffold(body: NojoomPage(tab: st.uri.queryParameters['tab']))),
  ]);
  await tester.pumpWidget(ProviderScope(
    overrides: [apiClientProvider.overrideWithValue(api), authStateProvider.overrideWith(_HqSession.new)],
    child: MaterialApp.router(
      theme: buildBrandThemes().light,
      locale: Locale(lang),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    ),
  ));
  await tester.pumpAndSettle();
  return api;
}

Finder _card(String sku) => find.byKey(ValueKey('catalogue-$sku'));

/// The words of one card's block, in reading order.
List<String> _texts(WidgetTester tester, Finder within) =>
    tester.widgetList<Text>(find.descendant(of: within, matching: find.byType(Text))).map((t) => t.data ?? '').toList();

Map<String, dynamic> _sale(String id, String status) => {
      'id': id, 'status': status, 'sku': 'NJ-1M', 'governorate': 'BASRA', 'createdAt': '2026-12-24T10:00:00Z',
      'responseMessage': 'Read timed out',
      'charges': [{'entityId': 's1', 'creditorId': 'hq', 'amount': 18000}],
    };

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.tap(f);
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

  group('the catalogue', () {
    testWidgets('each card is one table: governorate, our cost, public price, stock', (tester) async {
      await _open(tester, _FakeApi());
      expect(_texts(tester, _card('NJ-1M')), [
        'Nojoom Alrabiaa 1 Month', 'On sale',
        'Governorate', 'Our cost', 'Public price', 'Stock',
        'Baghdad', '21,500', '25,000', 'In stock',
        'Basra', '16,500', '18,000', 'In stock',
        'Najaf', '18,500', '20,000', 'Sold out',
        'Anbar', '16,500', '18,000', 'Sold out',
      ]);
      expect(_texts(tester, _card('NJ-6M')).take(2), ['Nojoom Alrabiaa 6 Month', 'Not on sale yet']);
      expect(tester.getTopLeft(_card('NJ-1M')).dy, lessThan(tester.getTopLeft(_card('NJ-6M')).dy),
          reason: 'what is on sale comes first');
    });

    for (final (lang, width) in [('ar', 360.0), ('ar', 1280.0), ('en', 1280.0)]) {
      testWidgets('fits in $lang at $width', (tester) async {
        await _open(tester, _FakeApi(waiting: [_sale('a', 'UNKNOWN'), _sale('b', 'NEEDS_REVIEW')], unfiled: [
          {'offerId': 'd', 'title': 'جهاز استقبال نجوم الرابعة HD', 'provinceName': 'بغداد', 'governorate': 'BAGHDAD', 'category': 'device', 'vendorPrice': 40000, 'publicPrice': 45000},
          {'offerId': 'p', 'title': 'BeIN Sport Premium 1 Month', 'provinceName': 'بغداد', 'governorate': 'BAGHDAD', 'packageType': 'premium', 'vendorPrice': 18500, 'inStock': true},
        ]), lang: lang, width: width);
        expect(tester.takeException(), isNull);
        final (one, six) = (tester.getRect(_card('NJ-1M')), tester.getRect(_card('NJ-6M')));
        expect(one.top == six.top, width > 1000, reason: 'side by side on a computer, one under the other on a phone');
      });
    }

    testWidgets('HQ stops selling a card in one governorate, after being asked', (tester) async {
      final api = await _open(tester, _FakeApi());
      await _tap(tester, find.byKey(const ValueKey('catalogue-options-NJ-1M')));
      await _tap(tester, find.text('Stop selling in: Basra'));
      expect(api.posted, isEmpty, reason: 'nothing is sent before the answer');
      expect(find.textContaining('Shops stop seeing «Nojoom Alrabiaa 1 Month» in: Basra'), findsOneWidget);
      await _tap(tester, find.byKey(const Key('confirm-dialog-confirm')));
      expect(api.posted.single.path, Endpoints.supplierOfferUnmap);
      expect(api.posted.single.data, {'offerId': '1-bsr'});
      expect(find.textContaining('is no longer sold in: Basra'), findsOneWidget);
    });

    testWidgets('an offer our shops do not sell says why, and goes back where it was without looking anything up', (tester) async {
      final api = await _open(tester, _FakeApi(unfiled: [
        {'offerId': 'x', 'title': 'Nojoom  Alrabiaa 1 Month ', 'provinceName': 'الرمادي (الانبار)', 'governorate': 'ANBAR', 'vendorPrice': 16500, 'publicPrice': 18000, 'inStock': true, 'hqTookOff': true},
      ]));
      final row = find.byKey(const ValueKey('catalogue-unsold-x'));
      expect(_texts(tester, row), ['Nojoom  Alrabiaa 1 Month', 'Anbar · Our cost 16,500 · Public 18,000 · In stock', 'Taken off by HQ', 'Sell in our shops']);
      await _tap(tester, find.text('Sell in our shops'));
      await _tap(tester, find.byKey(const ValueKey('sell-confirm')));
      expect(api.posted.single.path, Endpoints.supplierOfferMap);
      expect(api.posted.single.data, {'offerId': 'x', 'sku': 'NJ-1M', 'governorate': 'ANBAR'});
      expect(find.text('«Nojoom Alrabiaa 1 Month» is now sold in: Anbar'), findsOneWidget);
    });

    testWidgets('an offer whose governorate is not known never goes on sale everywhere by itself', (tester) async {
      final api = await _open(tester, _FakeApi(unfiled: [
        {'offerId': 'x', 'title': 'Something new', 'provinceName': 'محافظة جديدة', 'vendorPrice': 16500, 'inStock': true},
      ]));
      await _tap(tester, find.text('Sell in our shops'));
      FilledButton confirm() => tester.widget(find.byKey(const ValueKey('sell-confirm')));
      expect(confirm().onPressed, isNull, reason: 'neither the card nor the governorate is guessed');
      await _tap(tester, find.byKey(const ValueKey('sell-as')));
      await _tap(tester, find.text('Nojoom Alrabiaa 6 Month').last);
      expect(confirm().onPressed, isNull);
      await _tap(tester, find.byKey(const ValueKey('sell-where')));
      await _tap(tester, find.text('Every governorate').last);
      await _tap(tester, find.byKey(const ValueKey('sell-confirm')));
      expect(api.posted.single.data, {'offerId': 'x', 'sku': 'NJ-6M', 'governorate': null});
      expect(find.textContaining('Put that card on sale so shops see it'), findsOneWidget, reason: 'the 6-month card is not on sale');
    });

    testWidgets('a receiver cannot be sold, and a long list opens on request', (tester) async {
      await _open(tester, _FakeApi(unfiled: [
        for (var i = 0; i < 9; i++) {'offerId': 'd$i', 'title': 'Receiver $i', 'category': 'device', 'vendorPrice': 40000},
      ]));
      expect(find.text('Sell in our shops'), findsNothing);
      expect(find.text('Receiver — not a card'), findsNWidgets(5));
      await _tap(tester, find.text('Show all (9)'));
      expect(find.text('Receiver — not a card'), findsNWidgets(9));
    });

    testWidgets('«Check now» reads Nojoom and shows the page again', (tester) async {
      final api = await _open(tester, _FakeApi());
      api.read.clear();
      await _tap(tester, find.byKey(const ValueKey('catalogue-read-now')));
      expect(api.posted.single.path, Endpoints.supplierSync);
      expect(api.read, contains(Endpoints.nojoomCards));
    });

    testWidgets('its two buttons open the page where cards go on sale and get a price', (tester) async {
      await _open(tester, _FakeApi());
      await _tap(tester, find.byKey(const ValueKey('catalogue-open-cards')));
      expect(find.byType(NojoomCardsView), findsOneWidget);
    });

    testWidgets('and the prices', (tester) async {
      await _open(tester, _FakeApi());
      await _tap(tester, find.byKey(const ValueKey('catalogue-open-prices')));
      expect(find.byType(NojoomPricesView), findsOneWidget);
    });

    testWidgets('Nojoom switched off: no catalogue is asked for or shown', (tester) async {
      final api = await _open(tester, _FakeApi(enabled: false));
      expect(find.text('Nojoom\'s catalogue'), findsNothing);
      expect(api.read, isNot(contains(Endpoints.nojoomCards)), reason: 'the server answers 503 while it is off');
    });
  });

  group('unconfirmed sales', () {
    final ask = find.byKey(const ValueKey('supplier-ask-now'));

    testWidgets('none: the page says so and has no button to wonder about', (tester) async {
      await _open(tester, _FakeApi());
      expect(find.text('None. Every sale is confirmed.'), findsOneWidget);
      expect(ask, findsNothing);
    });

    testWidgets('one is waiting: what it means, and the button says what came of it', (tester) async {
      final api = await _open(tester, _FakeApi(waiting: [_sale('a', 'UNKNOWN')], check: {'recovered': 1}, afterCheck: []));
      expect(find.text('Waiting for Nojoom: 1'), findsOneWidget);
      expect(find.textContaining('Settle it yourself only if Nojoom told you what happened'), findsOneWidget);
      expect(find.text('Read timed out'), findsNothing, reason: 'the technical answer is not what HQ needs');
      expect(find.textContaining('It never buys a second card'), findsOneWidget);
      await _tap(tester, ask);
      expect(api.posted.single.path, Endpoints.supplierReconcile);
      expect(find.text('Completed, the shop has its code: 1'), findsOneWidget);
      expect(find.text('None. Every sale is confirmed.'), findsOneWidget);
      expect(ask, findsNothing);
    });

    testWidgets('Nojoom still does not answer: it says that, not «checked»', (tester) async {
      await _open(tester, _FakeApi(waiting: [_sale('a', 'UNKNOWN')]));
      await _tap(tester, ask);
      expect(find.text('Nojoom has not answered yet. The system asks again every minute.'), findsOneWidget);
    });

    testWidgets('only HQ can settle it: what to do is written, and asking Nojoom again is not offered', (tester) async {
      await _open(tester, _FakeApi(waiting: [_sale('b', 'NEEDS_REVIEW')]));
      expect(find.text('Needs you: 1'), findsOneWidget);
      expect(find.textContaining('Nojoom charged us, but the code never arrived'), findsOneWidget);
      expect(find.text('Enter code'), findsOneWidget);
      expect(ask, findsNothing);
    });

    testWidgets('what HQ must settle stands above what Nojoom still has to answer', (tester) async {
      await _open(tester, _FakeApi(waiting: [_sale('a', 'UNKNOWN'), _sale('b', 'NEEDS_REVIEW')]));
      expect(tester.getTopLeft(find.text('Needs you')).dy, lessThan(tester.getTopLeft(find.text('Waiting for Nojoom')).dy));
    });
  });
}
