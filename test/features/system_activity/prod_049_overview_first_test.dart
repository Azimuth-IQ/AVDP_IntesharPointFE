import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/system_activity/presentation/system_activity_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';

/// PROD-049: HQ's home page shows its figures the moment the overview answers. The «agents without prices»
/// warning used to be awaited first, so its slow answer held the whole page; now it fills in when it arrives.
class _FakeApi extends ApiClient {
  _FakeApi() : super(Dio());

  final unpriced = Completer<List<Map<String, dynamic>>>();

  Response<dynamic> _ok(String path, dynamic data) => Response(
        requestOptions: RequestOptions(path: path),
        statusCode: 200,
        data: {'status': 200, 'message': 'ok', 'data': data},
      );

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    if (path == Endpoints.adminOverview) {
      return _ok(path, {
        'entities': {'total': 7},
        'users': {'total': 3},
        'transactions': {'total': 9},
        'activity': {'windowHours': 24, 'events': 10, 'errors': 0, 'warnings': 0},
      });
    }
    if (path == Endpoints.pricingUnpricedAgents) return _ok(path, await unpriced.future);
    return _ok(path, {'items': [], 'hasMore': false});
  }
}

void main() {
  testWidgets('the figures show while the unpriced check is still running; its card fills in after', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _FakeApi();

    await tester.pumpWidget(ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(api)],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: SystemActivityPage()),
      ),
    ));
    await tester.pump();
    await tester.pump();

    expect(find.text('Everything is running clean'), findsOneWidget,
        reason: 'the overview is on screen although the unpriced check has not answered');
    expect(find.textContaining('unpriced cards'), findsNothing);

    api.unpriced.complete([
      {'entityId': 'a1', 'name': 'الانتشار', 'unpricedCount': 4},
    ]);
    // The page has a looping live indicator, so step the clock instead of waiting for it to settle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('main agent(s) with unpriced cards'), findsWidgets);
    expect(find.textContaining('الانتشار · 4'), findsOneWidget);
  });
}
