import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/pos_admin/presentation/pos_activity_sheet.dart';
import 'package:inteshar/l10n/app_localizations.dart';

/// PROD-059 (client, 3 Dec; approved spec «وكيل رئيسي» A6): a shop's «سجل الحركة» shows its sign-ins, the balance it
/// received, the cards it drew with the running balance; the type chips narrow the server query; «Load more» pages.
class _FakeApi extends ApiClient {
  _FakeApi() : super(Dio());

  final calls = <Map<String, dynamic>>[];

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    if (path != Endpoints.posUsersActivity) throw UnsupportedError('unexpected GET $path');
    calls.add(Map<String, dynamic>.from(params ?? const {}));
    final page = params?['page'] as int? ?? 0;
    final items = page == 0
        ? [
            {'kind': 'SALE', 'at': '2026-12-03T07:30:00Z', 'amount': -5200, 'balanceAfter': 294800, 'detail': 'Asiacell 5000', 'serial': 'SN-1'},
            {'kind': 'LOGIN', 'at': '2026-12-03T07:00:00Z'},
            {'kind': 'REFUND', 'at': '2026-12-02T10:00:00Z', 'amount': 25000, 'balanceAfter': 325000, 'detail': 'Al-Rabiaa 1 Month', 'serial': 'SN-9'},
            {'kind': 'BALANCE_IN', 'at': '2026-12-02T09:00:00Z', 'amount': 300000, 'balanceAfter': 300000, 'detail': 'الانتشار'},
          ]
        : [
            {'kind': 'LOGOUT', 'at': '2026-12-01T19:00:00Z', 'source': 'log'},
          ];
    return Response(requestOptions: RequestOptions(path: path), statusCode: 200, data: {
      'status': 200,
      'message': 'ok',
      'data': {'items': items, 'hasMore': page == 0, 'currentBalance': 294800, 'accountLogSince': '2026-12-03T06:00:00Z'},
    });
  }
}

Future<_FakeApi> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1200, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final api = _FakeApi();
  await tester.pumpWidget(ProviderScope(
    overrides: [apiClientProvider.overrideWithValue(api)],
    child: const MaterialApp(
      locale: Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: PosActivityView(storeId: 'p1', storeName: 'عمار فنجان')),
    ),
  ));
  await tester.pumpAndSettle();
  return api;
}

void main() {
  testWidgets('the sheet lists sign-ins, balance and cards drawn with the running balance', (tester) async {
    final api = await _open(tester);
    expect(api.calls.single['entityId'], 'p1');
    expect(api.calls.single['kinds'], isNull, reason: '«All» sends no filter');
    expect(api.calls.single['from'], isNotNull, reason: 'the last 30 days by default');

    expect(find.text('Card drawn'), findsOneWidget);
    expect(find.text('Signed in'), findsOneWidget);
    expect(find.text('Balance received'), findsOneWidget);
    expect(find.textContaining('294,800'), findsWidgets, reason: 'the running balance after the sale');
    expect(find.text('Card refunded'), findsOneWidget, reason: 'PROD-133: a sold card whose price came back');
    expect(find.textContaining('325,000'), findsOneWidget, reason: 'the balance after it');
    expect(find.textContaining('Password sign-ins are kept from'), findsOneWidget);
  });

  testWidgets('a type chip narrows the query; «Load more» fetches the next page', (tester) async {
    final api = await _open(tester);
    await tester.tap(find.byKey(const Key('activity-more')));
    await tester.pumpAndSettle();
    expect(api.calls.last['page'], 1);
    expect(find.text('Signed out'), findsOneWidget);
    expect(find.textContaining('from the request log'), findsOneWidget);

    await tester.tap(find.byKey(const Key('activity-kind-sales')));
    await tester.pumpAndSettle();
    expect(api.calls.last['kinds'], 'sales');
    expect(api.calls.last['page'], 0);
  });

  testWidgets('«All dates» drops the date range', (tester) async {
    final api = await _open(tester);
    await tester.tap(find.byKey(const Key('activity-all-dates')));
    await tester.pumpAndSettle();
    expect(api.calls.last['allDates'], isTrue);
    expect(api.calls.last['from'], isNull);
  });
}
