import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/slider/presentation/slider_management_page.dart';

/// PROD-189 (the client's list of 31 Dec): a banner meant for one agent showed to everybody. HQ stood in the list of
/// accounts (HQ is above every shop), and the banner's line said only how many accounts were chosen.
class _FakeApi extends ApiClient {
  _FakeApi() : super(Dio());
  final searches = <Map<String, dynamic>>[];
  final puts = <Map<String, dynamic>>[];

  Response<dynamic> _ok(String path, dynamic data) => Response(
      requestOptions: RequestOptions(path: path), statusCode: 200, data: {'status': 200, 'message': 'ok', 'data': data});

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    if (path == Endpoints.slider) {
      return _ok(path, [
        {
          'id': 's1', 'imageUrl': 'https://x/1.jpg', 'active': true, 'order': 0, 'audience': 'ENTITY',
          'entityIds': ['a1', 'a2', 'a3', 'a4', 'gone'], 'entityNames': ['بدر', 'حازم', 'نهاد', 'الشدن', ''],
        },
      ]);
    }
    searches.add({...?params});
    return _ok(path, {
      'items': [
        {'id': 'a1', 'name': 'بدر', 'type': 'AGENT2', 'active': true},
        {'id': 'b9', 'name': 'الفرات', 'type': 'AGENT1', 'active': true},
      ],
      'total': 2, 'page': 0, 'size': 30, 'hasMore': false,
    });
  }

  @override
  Future<Response<dynamic>> put(String path, {dynamic data, Map<String, dynamic>? params}) async {
    puts.add(data as Map<String, dynamic>);
    return _ok(path, {'id': 's1', ...data});
  }
}

void main() {
  testWidgets('the line names who gets the picture; the editor offers agents and shops, never HQ', (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _FakeApi();
    await tester.pumpWidget(ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(api)],
      child: const MaterialApp(home: Scaffold(body: SliderManagementPage())),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Shops of: بدر، حازم، نهاد +2'), findsOneWidget);

    await tester.tap(find.byTooltip('Edit'));
    await tester.pumpAndSettle();
    expect(api.searches.last['type'].toString(), allOf(contains('AGENT1'), contains('AGENT2'), contains('STORE'), isNot(contains('INTESHAR'))));
    // Each chosen account by name, also the one that is no longer there.
    expect(find.widgetWithText(InputChip, 'الشدن'), findsOneWidget);
    expect(find.widgetWithText(InputChip, 'Deleted account'), findsOneWidget);

    // Take the deleted one and «بدر» off, tick another one, save.
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('chosen-gone')), matching: find.byIcon(Icons.clear)));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'بدر'));
    await tester.tap(find.widgetWithText(CheckboxListTile, 'الفرات'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(InputChip, 'الفرات'), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(api.puts.single['audience'], 'ENTITY');
    expect(api.puts.single['entityIds'], ['a2', 'a3', 'a4', 'b9']);
    expect(api.puts.single.containsKey('entityNames'), isFalse);
  });
}
