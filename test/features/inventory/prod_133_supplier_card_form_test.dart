// PROD-133: a card bought from Al-Rabiaa is in the catalogue like any other, so HQ gives it its own name and picture
// there. Its price is not there: HQ sets it on the «Al-Rabiaa» page, and the number the catalogue showed (Al-Rabiaa's
// price of one governorate on the first day) could be edited without any effect.

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/inventory/presentation/definitions_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:inteshar/shared/widgets/image_upload_field.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(Dio());
  Map<String, dynamic>? saved;

  Response<dynamic> _ok(String path, Object data) => Response(
      requestOptions: RequestOptions(path: path), statusCode: 200, data: {'status': 200, 'message': 'ok', 'data': data});

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async => _ok(path, [
        if (path == Endpoints.definitionReadAll) ...[
          {'id': 'd1', 'name': '1 Month Qamar', 'sku': 'NJ-1', 'defaultPrice': 19000, 'fulfilment': 'LIVE', 'supplierId': 'NOJOOM', 'imageUrl': 'https://supplier.example/card.webp'},
          {'id': 'd2', 'name': 'Asiacell 5000', 'sku': 'ASIA-5', 'defaultPrice': 5155},
          {'id': 'd3', 'name': 'تعبئة 5,000', 'sku': 'MA-TOPUP-5000', 'defaultPrice': 0, 'fulfilment': 'LIVE', 'supplierId': 'MASAL', 'companyId': 'c1'},
        ],
      ]);

  @override
  Future<Response<dynamic>> put(String path, {dynamic data, Map<String, dynamic>? params}) async {
    saved = Map<String, dynamic>.from(data as Map);
    return _ok(path, saved!);
  }
}

Future<_FakeApi> _open(WidgetTester tester, String card, {String lang = 'en'}) async {
  tester.view.physicalSize = const Size(600, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final api = _FakeApi();
  await tester.pumpWidget(ProviderScope(
    overrides: [apiClientProvider.overrideWithValue(api)],
    child: MaterialApp(
      locale: Locale(lang),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const DefinitionsPage(),
    ),
  ));
  await tester.pumpAndSettle();
  expect(find.text('5,155 د.ع'), findsOneWidget);
  expect(find.text('19,000 د.ع'), findsNothing);
  expect(find.text(lang == 'ar' ? 'من صفحة «الرابعة»' : 'Set on «Al-Rabiaa»'), findsOneWidget);
  await tester.tap(find.text(card));
  await tester.pumpAndSettle();
  return api;
}

void main() {
  testWidgets('a supplier card: its name and picture are here, its price is not, and saving leaves the rest alone', (tester) async {
    final api = await _open(tester, '1 Month Qamar');
    expect(find.byKey(const Key('defs-price')), findsNothing);
    final picture = tester.widget<Image>(find.descendant(of: find.byType(ImageUploadField), matching: find.byType(Image)));
    final network = (picture.image as ResizeImage).imageProvider as NetworkImage;
    expect(network.url, 'https://supplier.example/card.webp');
    expect(network.webHtmlElementStrategy, WebHtmlElementStrategy.fallback, reason: 'the supplier\'s site refuses a read');
    await tester.enterText(find.widgetWithText(TextField, '1 Month Qamar'), 'قمر النوارس شهر');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(api.saved?['name'], 'قمر النوارس شهر');
    expect(api.saved?['fulfilment'], 'LIVE');
    expect(num.parse('${api.saved?['defaultPrice']}'), 19000);
  });

  // PROD-057: the form knew one supplier only, and wrote its name over whatever the item had.
  for (final lang in ['ar', 'en']) {
    testWidgets('a top-up of Asiacell\'s can be named here and stays Masal\'s ($lang)', (tester) async {
      final api = await _open(tester, 'تعبئة 5,000', lang: lang);
      expect(find.text(lang == 'ar' ? 'من صفحة «تعبئة آسياسيل»' : 'Set on «Asiacell top-up»'), findsOneWidget);
      expect(find.byKey(const Key('defs-price')), findsNothing);
      expect(find.byType(Switch), findsNothing, reason: 'it cannot be made an uploaded card, or Al-Rabiaa\'s');
      expect(find.byKey(const Key('defs-copy-as')), findsNothing, reason: 'it has no code to copy (PROD-177)');
      expect(find.textContaining(lang == 'ar' ? 'تُرسل إلى رقم الزبون' : 'Sent to the customer\'s number'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'تعبئة 5,000'), 'تعبئة 5 آلاف');
      final save = find.widgetWithText(FilledButton, lang == 'ar' ? 'حفظ' : 'Save');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(api.saved?['name'], 'تعبئة 5 آلاف');
      expect(api.saved, isNot(contains('supplierId')), reason: 'the server keeps what it has');
      expect(api.saved, isNot(contains('fulfilment')));
      expect(api.saved, isNot(contains('copyAs')));
    });
  }

  testWidgets('on the Arabic page the name reads in its own order and the picture button is Arabic', (tester) async {
    await _open(tester, '1 Month Qamar', lang: 'ar');
    final name = tester.widget<TextField>(find.widgetWithText(TextField, '1 Month Qamar'));
    expect(name.textDirection, TextDirection.ltr);
    expect(name.textAlign, TextAlign.right);
    expect(find.widgetWithText(OutlinedButton, 'تغيير'), findsOneWidget);
    expect(find.text('Change'), findsNothing);
  });

  testWidgets('a card of ours keeps its price field, and a supplier card gets it back when it becomes one of ours', (tester) async {
    await _open(tester, 'Asiacell 5000');
    expect(find.byKey(const Key('defs-price')), findsOneWidget);
    await tester.tapAt(const Offset(300, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 Month Qamar'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(Switch));
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('defs-price')), findsOneWidget);
  });
}
