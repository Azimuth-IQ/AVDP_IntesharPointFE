import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/pos/domain/sale_error.dart';
import 'package:inteshar/features/suppliers/domain/supplier_models.dart';
import 'package:inteshar/features/suppliers/presentation/supplier_desk_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';

/// PROD-133 (21 Dec): Nojoom's document changed after our supplier build. Their account now has a prepaid wallet
/// that is charged when a card is reserved (a wallet that cannot cover a card refuses the sale), a limit on cards
/// reserved at once, and a brand on every offer. HQ's supplier page shows the wallet; the POS gets its own words for
/// «busy».
class _FakeApi extends ApiClient {
  _FakeApi({required this.status, this.offers = const [], Map<String, dynamic>? simulator})
      : simulator = simulator ?? {'faults': {'hold': 'NONE', 'purchase': 'NONE', 'bein': 'NONE', 'remaining': -1}, 'openHolds': 0, 'sold': 0},
        super(Dio());

  final Map<String, dynamic> status;
  final List<Map<String, dynamic>> offers;
  Map<String, dynamic> simulator;
  final posted = <({String path, dynamic data})>[];

  Response<dynamic> _ok(String path, dynamic data) => Response(
      requestOptions: RequestOptions(path: path), statusCode: 200, data: {'status': 200, 'message': 'ok', 'data': data});

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    if (path == Endpoints.supplierStatus) return _ok(path, status);
    if (path == Endpoints.supplierOffers) return _ok(path, offers);
    if (path == Endpoints.supplierOrders) return _ok(path, const []);
    if (path == Endpoints.supplierSimulator) return _ok(path, simulator);
    if (path == Endpoints.supplierStatement) return _ok(path, {'month': '2026-12'});
    if (path == Endpoints.definitionReadAll) return _ok(path, const []);
    return _ok(path, const <String, dynamic>{});
  }

  @override
  Future<Response<dynamic>> post(String path, {dynamic data, Map<String, dynamic>? params}) async {
    posted.add((path: path, data: data));
    if (path == Endpoints.supplierSimulatorWallet) {
      final type = (data as Map)['type'] as String;
      simulator = {...simulator, 'wallet': type == 'none' ? null : {'type': type, 'balance': data['balance']}};
      return _ok(path, simulator);
    }
    return _ok(path, simulator);
  }
}

Future<_FakeApi> _open(WidgetTester tester, _FakeApi api, {Locale locale = const Locale('ar')}) async {
  tester.view.physicalSize = const Size(1100, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(ProviderScope(
    overrides: [apiClientProvider.overrideWithValue(api)],
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const Scaffold(body: SupplierDeskPage()),
    ),
  ));
  await tester.pumpAndSettle();
  return api;
}

String _walletText(WidgetTester tester) => tester
    .widgetList<Text>(find.descendant(of: find.byKey(const Key('supplier-wallet')), matching: find.byType(Text)))
    .map((t) => t.data ?? '')
    .followedBy([
      if (tester.widget(find.byKey(const Key('supplier-wallet'))) is Text)
        (tester.widget(find.byKey(const Key('supplier-wallet'))) as Text).data ?? '',
    ])
    .join(' | ');

void main() {
  group('what the server says about the wallet', () {
    test('a limited wallet: its balance, what is reserved, and when a sale was last refused', () {
      final s = SupplierStatus.fromJson({
        'enabled': true,
        'nojoomMode': 'live',
        'walletType': 'limited',
        'walletBalance': 40000,
        'walletHeld': 85000,
        'walletHeldCards': 1,
        'walletLow': true,
        'walletEmptyAt': '2026-12-21T10:05:00Z',
      });
      expect(s.hasWallet, isTrue);
      expect((s.walletBalance, s.walletHeld, s.walletHeldCards), (40000.0, 85000.0, 1));
      expect(s.walletLow, isTrue);
      expect(s.walletEmptyAt, isNotNull);
      expect(s.walletStopsSales, isFalse, reason: 'low is not empty');
      expect(SupplierStatus.fromJson({'walletType': 'limited', 'walletBalance': 0}).walletStopsSales, isTrue);
      expect(SupplierStatus.fromJson({'walletType': 'open', 'walletBalance': -50000}).walletStopsSales, isFalse,
          reason: 'an open wallet goes below zero and still sells');
    });

    test('an account without a wallet, and a server from before the wallet existed', () {
      for (final j in [
        <String, dynamic>{'enabled': true},
        <String, dynamic>{'enabled': true, 'walletType': null, 'walletBalance': null},
      ]) {
        final s = SupplierStatus.fromJson(j);
        expect(s.hasWallet, isFalse);
        expect(s.walletBalance, isNull);
        expect(s.walletLow, isFalse);
        expect(s.walletUnreadable, isFalse);
      }
      expect(SupplierStatus.fromJson({'walletUnreadable': true}).walletUnreadable, isTrue);
    });

    test('an offer names its brand, and a card sold without a province has none in its label', () {
      expect(SupplierOffer.fromJson({'id': 'o', 'title': 'إنترنت شهر واحد', 'provinceName': 'بغداد', 'brandName': 'Nojoom'}).label,
          'Nojoom · إنترنت شهر واحد · بغداد');
      expect(SupplierOffer.fromJson({'id': 'o', 'title': 'إنترنت شهر واحد', 'provinceName': 'بغداد'}).label, 'إنترنت شهر واحد · بغداد');
      expect(SupplierOffer.fromJson({'id': 'o', 'title': 'BeIN 1 Month', 'provinceName': '', 'brandName': 'BeIN'}).label, 'BeIN · BeIN 1 Month');
    });

    test('the test panel reads the test wallet', () {
      final on = SimulatorState.fromJson({'faults': {'hold': 'WALLET_EMPTY'}, 'wallet': {'type': 'limited', 'balance': 10000}});
      expect((on.holdFault, on.walletType, on.walletBalance), ('WALLET_EMPTY', 'limited', 10000.0));
      final off = SimulatorState.fromJson({'faults': {}, 'wallet': null});
      expect(off.walletType, isNull);
      expect(SimulatorState.fromJson({'faults': {}}).walletType, isNull, reason: 'a server from before the wallet');
    });
  });

  group('the POS, when the supplier is busy with the card', () {
    ApiException busy() => const ApiException(
        'SUPPLIER_BUSY — too many of this card are being sold at this moment. Try again in a minute. Nothing was charged.', 409);

    test('says so in Arabic, as a sale that did not happen and may be tried again', () {
      final f = supplierSaleFailure(busy(), ar: true)!;
      expect(f.outcomeUnknown, isFalse, reason: 'the supplier answered for certain: nothing was sold');
      expect(f.headline, 'المورّد مشغول بهذه البطاقة الآن.');
      expect(f.detail, contains('لم تُبَع أي بطاقة ولم يُخصم أي مبلغ.'));
      expect(f.detail, contains('أعد المحاولة بعد دقيقة.'));
    });

    test('and in English', () {
      final f = supplierSaleFailure(busy(), ar: false)!;
      expect(f.headline, 'The supplier is busy with this card right now.');
      expect(f.detail, contains('Try again in a minute.'));
    });

    test('an empty wallet at the supplier reaches the shop as the plain «could not complete»', () {
      final f = supplierSaleFailure(
          const ApiException('SUPPLIER_FAILED — the supplier could not complete this sale. Nothing was charged.', 409),
          ar: true)!;
      expect(f.headline, 'تعذّر على المورّد إتمام هذا البيع.');
      expect(f.outcomeUnknown, isFalse);
    });
  });

  group('HQ\'s supplier page', () {
    testWidgets('shows the wallet: balance, kind, what is reserved, low, and the refused sale', (tester) async {
      await _open(
          tester,
          _FakeApi(status: {
            'enabled': true,
            'nojoomMode': 'live',
            'nojoomKeySet': true,
            'walletType': 'limited',
            'walletBalance': 40000,
            'walletHeld': 85000,
            'walletHeldCards': 1,
            'walletLow': true,
            'walletEmptyAt': DateTime.now().toUtc().subtract(const Duration(minutes: 20)).toIso8601String(),
          }));
      final text = _walletText(tester);
      expect(text, contains('المحفظة عند نجوم'));
      expect(text, contains('40,000'));
      expect(text, contains('محجوز الآن: 1 بطاقة'));
      expect(text, contains('85,000'));
      expect(text, contains('رُفض بيع'));
      expect(find.text('محدودة — البيع يتوقف عند الصفر'), findsOneWidget);
      expect(find.text('منخفضة — عبّئها'), findsOneWidget);
    });

    testWidgets('a healthy open wallet: no alarm, no refusal line', (tester) async {
      await _open(
          tester,
          _FakeApi(status: {
            'enabled': true,
            'nojoomMode': 'live',
            'walletType': 'open',
            'walletBalance': 2500000,
            'walletHeld': 0,
            'walletHeldCards': 0,
            'walletLow': false,
            'walletEmptyAt': DateTime.now().toUtc().subtract(const Duration(days: 3)).toIso8601String(),
          }));
      final text = _walletText(tester);
      expect(text, contains('2,500,000'));
      expect(text, isNot(contains('محجوز الآن')));
      expect(text, isNot(contains('رُفض بيع')), reason: 'a refusal of three days ago is no longer news');
      expect(find.text('مفتوحة — تنزل تحت الصفر'), findsOneWidget);
      expect(find.text('منخفضة — عبّئها'), findsNothing);
    });

    testWidgets('an account without a wallet says so', (tester) async {
      await _open(tester, _FakeApi(status: {'enabled': true, 'nojoomMode': 'live'}));
      expect(_walletText(tester), contains('لا توجد محفظة لهذا الحساب عند نجوم'));
    });

    testWidgets('a switched-off supplier shows no wallet at all', (tester) async {
      await _open(tester, _FakeApi(status: {'enabled': false, 'nojoomMode': 'live', 'walletType': 'limited', 'walletBalance': 5}));
      expect(find.byKey(const Key('supplier-wallet')), findsNothing);
    });

    testWidgets('when Nojoom does not answer the balance question, the page says so', (tester) async {
      await _open(tester, _FakeApi(status: {'enabled': true, 'nojoomMode': 'live', 'walletUnreadable': true}));
      expect(_walletText(tester), contains('لم تُجب نجوم عن الرصيد الآن'));
    });

    testWidgets('lists each offer with its brand', (tester) async {
      await _open(
          tester,
          _FakeApi(status: {
            'enabled': true,
            'nojoomMode': 'live'
          }, offers: [
            {'id': 'o1', 'externalRef': '21', 'title': 'إنترنت شهر واحد', 'provinceName': 'بغداد', 'brandName': 'Nojoom', 'vendorPrice': 23500, 'inStock': true},
            {'id': 'o2', 'externalRef': '23', 'title': 'BeIN Sport Premium 1 Month', 'provinceName': 'بغداد', 'brandName': 'BeIN', 'vendorPrice': 18500, 'inStock': true},
          ]));
      expect(find.text('Nojoom · إنترنت شهر واحد · بغداد'), findsOneWidget);
      expect(find.text('BeIN · BeIN Sport Premium 1 Month · بغداد'), findsOneWidget);
    });

    testWidgets('the test panel gives the test account a wallet', (tester) async {
      final api = await _open(tester, _FakeApi(status: {'enabled': true, 'nojoomMode': 'simulator'}), locale: const Locale('en'));
      expect(tester.widget<Text>(find.byKey(const Key('simulator-state'))).data, contains('No wallet'));

      // The kind: «limited»; the balance field already holds 100000.
      await tester.ensureVisible(find.byKey(const Key('simulator-wallet-set')));
      await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Test wallet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('limited').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('simulator-wallet-set')));
      await tester.pumpAndSettle();

      final call = api.posted.singleWhere((p) => p.path == Endpoints.supplierSimulatorWallet);
      expect(call.data, {'type': 'limited', 'balance': 100000.0});
      expect(tester.widget<Text>(find.byKey(const Key('simulator-state'))).data, contains('(limited)'));
    });
  });
}
