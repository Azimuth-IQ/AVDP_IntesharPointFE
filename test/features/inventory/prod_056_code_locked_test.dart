// PROD-056 (client, 2 Dec): the client edited «Asiacell 5000»'s product code and its 200 cards vanished from every
// shop — each card keeps the code it was uploaded with. On an existing category the code field is now read-only
// with a note to change the name instead; a new category still takes a code.

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/inventory/presentation/definitions_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(Dio());

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    if (path == Endpoints.definitionReadAll) {
      return Response(requestOptions: RequestOptions(path: path), statusCode: 200, data: {
        'status': 200,
        'message': 'ok',
        'data': [
          {'id': 'def-5', 'name': 'Asiacell_5000IQD', 'sku': 'ASIACELL-5000IQD-ASIACELL', 'defaultPrice': 5155},
        ],
      });
    }
    // Anything else the sheet may look up (companies, templates…) — an empty list is enough here.
    return Response(requestOptions: RequestOptions(path: path), statusCode: 200,
        data: {'status': 200, 'message': 'ok', 'data': []});
  }
}

Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(600, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(ProviderScope(
    overrides: [apiClientProvider.overrideWithValue(_FakeApi())],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const DefinitionsPage(),
    ),
  ));
  await tester.pumpAndSettle();
}

TextField _skuField(WidgetTester tester) => tester.widget<TextField>(find.byKey(const Key('defs-sku')));

void main() {
  testWidgets('editing an existing category: the product code is read-only, with a note', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('Asiacell_5000IQD'));
    await tester.pumpAndSettle();

    final sku = _skuField(tester);
    expect(sku.enabled, isFalse);
    expect(sku.readOnly, isTrue);
    expect(sku.controller!.text, 'ASIACELL-5000IQD-ASIACELL');
    expect(find.textContaining('The code is fixed once the category exists'), findsOneWidget);
  });

  testWidgets('a new category still takes a code', (tester) async {
    await _pump(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    final sku = _skuField(tester);
    expect(sku.enabled, isNot(false));
    expect(sku.readOnly, isFalse);
    expect(find.textContaining('The code is fixed'), findsNothing);
  });
}
