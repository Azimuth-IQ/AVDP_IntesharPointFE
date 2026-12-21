// A BeIN Premium sale creates a subscription for a named customer, so the sheet may
// not sell until the form is complete. The form reports null while anything is
// missing and the cleaned details (phone as E.164) once everything is there.

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/inventory/data/product_repository.dart';
import 'package:inteshar/features/pos/presentation/bein_subscriber_form.dart';
import 'package:inteshar/l10n/app_localizations.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(Dio());

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    if (path != Endpoints.liveBeinProvinces) throw UnsupportedError('unexpected GET $path');
    return Response(requestOptions: RequestOptions(path: path), statusCode: 200, data: {
      'status': 200,
      'message': 'BeIN provinces',
      'data': [
        {'id': 12, 'name': 'Baghdad'},
        {'id': 13, 'name': 'Basra'},
      ],
    });
  }
}

void main() {
  testWidgets('reports nothing until every detail is in, then the cleaned subscriber', (tester) async {
    SubscriberDetails? last = const SubscriberDetails(firstName: 'x', lastName: 'x', phone: 'x', beinProvinceId: 'x');
    await tester.pumpWidget(ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(_FakeApi())],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: SingleChildScrollView(child: BeinSubscriberForm(onChanged: (v) => last = v))),
      ),
    ));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), ' Ali ');
    await tester.enterText(fields.at(1), 'Ahmed');
    await tester.enterText(fields.at(2), '0770 123 4567');
    expect(last, isNull, reason: 'no province chosen yet');

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Basra').last);
    await tester.pumpAndSettle();

    expect(last, isNotNull);
    expect(last!.firstName, 'Ali');
    expect(last!.phone, '+9647701234567');
    expect(last!.beinProvinceId, '13');

    await tester.enterText(fields.at(2), '0770');
    expect(last, isNull, reason: 'a broken phone takes the details back');
  });
}
