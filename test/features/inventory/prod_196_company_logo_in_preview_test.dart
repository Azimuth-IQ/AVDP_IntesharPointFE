import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/images/net_picture.dart';
import 'package:inteshar/features/inventory/presentation/voucher_templates_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';

/// PROD-196 (the client's list of 31 Dec): «شعار الشركة لا يظهر في قوالب القسائم». The preview drew an empty frame with
/// the words "Company logo" whatever the company had.
class _FakeApi extends ApiClient {
  _FakeApi(this.company) : super(Dio());
  final Map<String, dynamic> company;

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async => Response(
        requestOptions: RequestOptions(path: path),
        statusCode: 200,
        data: {
          'status': 200,
          'message': 'ok',
          'data': switch (path) {
            Endpoints.companyReadAll => [company],
            Endpoints.definitionReadAll => [
                {'id': 'd-5k', 'name': 'Asiacell 5000', 'sku': 'AS5', 'defaultPrice': 5000, 'companyId': 'co', 'followsCompanyTemplate': true},
              ],
            _ => throw UnsupportedError('unexpected GET $path'),
          },
        },
      );
}

Future<void> _open(WidgetTester tester,
    {String logo = '', String receiptLogo = '', bool shown = true, String lang = 'en', Map<String, dynamic> more = const {}}) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(const SizedBox()); // a second page in one test starts afresh
  await tester.pumpWidget(ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(_FakeApi({
        'id': 'co', 'name': 'Asiacell', 'displayOrder': 1, 'logoUrl': logo, 'receiptLogoUrl': receiptLogo,
        'voucherTemplate': {'showCompanyLogo': shown, ...more},
      })),
    ],
    child: MaterialApp(
      locale: Locale(lang),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const VoucherTemplatesPage(),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Asiacell'));
  await tester.pumpAndSettle();
}

final _logo = find.byKey(const ValueKey('preview-company-logo'));
final _off = find.byKey(const ValueKey('preview-logo-off'));

void main() {
  testWidgets('PROD-184: with the PIN switched off the code stands nowhere in the preview, as on the paper', (tester) async {
    // The page's sample. The form names it once beside «QR example»; the rest is the preview.
    final code = find.textContaining('7041 8823 1907');
    await _open(tester);
    expect(code, findsNWidgets(2), reason: 'shown: in its frame, once');
    await _open(tester, more: {'showPin': false});
    expect(code, findsOneWidget);
    await _open(tester, more: {'showPin': false, 'redeemInstructions': 'امسح الرمز بكاميرا الهاتف'});
    expect(code, findsOneWidget);
    expect(find.text('امسح الرمز بكاميرا الهاتف'), findsWidgets);
  });

  testWidgets('the receipt logo is the one shown, as on the paper', (tester) async {
    await _open(tester, logo: 'https://x/tile.jpg', receiptLogo: 'https://x/receipt.png');
    expect(tester.widget<NetPicture>(_logo).url, 'https://x/receipt.png');
    expect(_off, findsNothing);
  });

  testWidgets("without a receipt logo the company's picture prints, so it shows", (tester) async {
    await _open(tester, logo: 'https://x/tile.jpg');
    expect(tester.widget<NetPicture>(_logo).url, 'https://x/tile.jpg');
  });

  testWidgets('a company without any logo: the preview says so', (tester) async {
    await _open(tester, lang: 'ar');
    expect(_logo, findsNothing);
    expect(find.text('لا يوجد شعار لهذه الشركة'), findsOneWidget);
  });

  testWidgets('switched off in the template (Asiacell on production): no logo on the paper, and the reason beside it', (tester) async {
    await _open(tester, logo: 'https://x/tile.jpg', receiptLogo: 'https://x/receipt.png', shown: false);
    expect(_logo, findsNothing);
    expect(_off, findsOneWidget);
  });
}
