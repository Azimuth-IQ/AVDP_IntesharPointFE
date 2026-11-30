import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/pricing/presentation/pricing_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-043 (the owner's call with the client, 29 Nov): the top of الأسعار is smaller and folds away, so the
/// client can browse the prices. Folded, one slim bar is left — whose prices, and the way back — and the choice is
/// remembered on the device. Nothing about pricing itself changes.
class _FakeApi extends ApiClient {
  _FakeApi() : super(Dio());

  Response<dynamic> _ok(String path, dynamic data) => Response(
        requestOptions: RequestOptions(path: path),
        statusCode: 200,
        data: {'status': 200, 'message': 'ok', 'data': data},
      );

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    if (path == Endpoints.pricingCatalog) {
      return _ok(path, {
        'inventoryWorth': 1250000,
        'rows': [
          {'sku': 'ASIA-5000', 'name': 'اسيا 5,000', 'companyName': 'اسياسيل', 'officialPrice': 5000,
           'effectivePrice': 5000},
          {'sku': 'ZAIN-5000', 'name': 'زين 5,000', 'companyName': 'زين', 'officialPrice': 5000, 'effectivePrice': 5000},
        ],
      });
    }
    if (path == Endpoints.entityChildren) {
      return _ok(path, {
        'items': [
          {'id': 'a1', 'name': 'الانتشار', 'type': 'AGENT1', 'governorates': ['BAGHDAD']},
        ],
        'hasMore': false,
      });
    }
    throw UnsupportedError('_FakeApi: unexpected GET $path');
  }
}

class _StubAuth extends AuthController {
  @override
  Future<AuthState> build() async => AuthAuthenticated(
        entity: Entity(id: 'hq', meta: const EntityMeta(name: 'HQ'), type: EntityType.INTESHAR),
        role: UserRole.ADMIN,
        effectiveCapabilities: {Capability.MANAGE_PRICING},
      );
}

Future<void> _open(WidgetTester tester, {double width = 1400}) async {
  tester.view.physicalSize = Size(width, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(_FakeApi()),
      authStateProvider.overrideWith(_StubAuth.new),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      // The page reads the signed-in tier in initState: build it once the session is there.
      home: Consumer(
        builder: (_, ref, _) =>
            ref.watch(authStateProvider).hasValue ? const Scaffold(body: PricingPage()) : const SizedBox(),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

final _search = find.byKey(const ValueKey('pricing-search'));
final _bar = find.byKey(const ValueKey('pricing-folded-bar'));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('smaller: on a wide screen picker, search and company share one row; Excel is one slim row',
      (tester) async {
    await _open(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('pricing-controls-row')), findsOneWidget);
    final picker = tester.getCenter(find.text('My own prices')).dy;
    final search = tester.getCenter(_search).dy;
    final company = tester.getCenter(find.byKey(const ValueKey('pricing-company'))).dy;
    expect((picker - search).abs(), lessThan(12), reason: 'picker beside the search');
    expect((company - search).abs(), lessThan(12), reason: 'company beside the search');

    final bulk = find.byKey(const ValueKey('pricing-bulk-row'));
    expect(tester.getSize(bulk).height, lessThan(64), reason: 'one slim row, not a card with a paragraph');
    expect(find.descendant(of: bulk, matching: find.text('Export')), findsOneWidget);
    expect(find.descendant(of: bulk, matching: find.text('Upload')), findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('pricing-worth'))).height, lessThan(80));
  });

  testWidgets('a narrow screen keeps them stacked', (tester) async {
    await _open(tester, width: 360);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('pricing-controls-row')), findsNothing);
    expect(_search, findsOneWidget);
  });

  testWidgets('folded: one slim bar, the list gets the screen; Show brings everything back', (tester) async {
    await _open(tester);
    final listTopBefore = tester.getTopLeft(find.text('اسيا 5,000')).dy;

    await tester.tap(find.byKey(const ValueKey('pricing-fold')));
    await tester.pumpAndSettle();
    expect(_bar, findsOneWidget);
    expect(find.descendant(of: _bar, matching: find.textContaining('My own prices')), findsOneWidget,
        reason: 'whose prices these are stays on screen');
    expect(_search, findsNothing);
    expect(find.text('Export'), findsNothing);
    expect(find.byKey(const ValueKey('pricing-worth')), findsNothing);
    expect(find.text('Set your selling price per category'), findsNothing, reason: 'the page header folds too');
    final listTopAfter = tester.getTopLeft(find.text('اسيا 5,000')).dy;
    expect(listTopAfter, lessThan(listTopBefore - 150), reason: 'the prices move up into the freed space');

    await tester.tap(find.byKey(const ValueKey('pricing-unfold')));
    await tester.pumpAndSettle();
    expect(_bar, findsNothing);
    expect(_search, findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
  });

  testWidgets('the search survives a fold and an unfold, and "Clear filters" empties the box', (tester) async {
    await _open(tester);
    await tester.enterText(_search, 'زين');
    await tester.pumpAndSettle();
    expect(find.text('اسيا 5,000'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('pricing-fold')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: _bar, matching: find.textContaining('زين')), findsOneWidget,
        reason: 'folded, the bar still says the list is filtered');
    await tester.tap(find.byKey(const ValueKey('pricing-unfold')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_search).controller!.text, 'زين', reason: 'no empty box over a filtered list');

    await tester.tap(find.byTooltip('Clear filters'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_search).controller!.text, isEmpty);
    expect(find.text('اسيا 5,000'), findsOneWidget);
  });

  testWidgets('the choice is remembered on the device', (tester) async {
    await _open(tester);
    await tester.tap(find.byKey(const ValueKey('pricing-fold')));
    await tester.pumpAndSettle();
    expect((await SharedPreferences.getInstance()).getBool('pricing_top_folded'), isTrue);

    await tester.pumpWidget(const SizedBox());
    await _open(tester);
    expect(_bar, findsOneWidget, reason: 'opens the way it was left');
    expect(_search, findsNothing);
  });
}
