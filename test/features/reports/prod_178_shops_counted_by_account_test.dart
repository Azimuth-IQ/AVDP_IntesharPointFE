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
import 'package:inteshar/features/reports/domain/report_rows.dart';
import 'package:inteshar/features/reports/presentation/reports_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-178 (Ammar, 29 Dec): «الكروت المباعة» showed 2,699 shops for 28 December, Excel gave another number. The page
/// counted the shops' NAMES, and many shops share one: 2,967 shops had sold.
Map<String, dynamic> _sale(String id, String name, String category, int count) => {
      'storeId': id,
      'storeName': name,
      'companyName': 'ASIACELL',
      'category': category,
      'sku': category,
      'governorate': 'BAGHDAD',
      'mainAgentName': 'الانتشار',
      'count': count,
    };

class _FakeApi extends ApiClient {
  _FakeApi() : super(Dio());

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async => Response(
        requestOptions: RequestOptions(path: path),
        statusCode: 200,
        data: {
          'status': 200,
          'message': 'ok',
          'data': switch (path) {
            Endpoints.reportsSales => [
                _sale('p1', 'اسواق البركة', 'Asiacell_5,000', 20),
                _sale('p1', 'اسواق البركة', 'Asiacell_10,000', 30),
                _sale('p2', 'اسواق البركة', 'Asiacell_5,000', 40),
                _sale('p3', 'ماركت السيد', 'Asiacell_5,000', 50),
              ],
            Endpoints.reportsBalances => {'items': [], 'page': 0, 'size': 100, 'hasMore': false},
            Endpoints.entityChildren => {'items': [], 'hasMore': false},
            _ => [],
          },
        },
      );
}

class _StubAuth extends AuthController {
  @override
  Future<AuthState> build() async => AuthAuthenticated(
        entity: Entity(id: 'me', meta: const EntityMeta(name: 'الانتشار'), type: EntityType.AGENT1),
        role: UserRole.ADMIN,
        effectiveCapabilities: {Capability.VIEW_REPORTS},
      );
}

void main() {
  test('a shop is its account; its name only when a server sends no account', () {
    int shops(List<SalesRow> rows) => rows.map((r) => r.shopKey).toSet().length;
    expect(shops(const [SalesRow(storeId: 'p1', storeName: 'اسواق البركة'), SalesRow(storeId: 'p2', storeName: 'اسواق البركة')]), 2);
    expect(shops(const [SalesRow(storeId: 'p1', storeName: 'الاسم القديم'), SalesRow(storeId: 'p1', storeName: 'الاسم الجديد')]), 1);
    expect(shops(const [SalesRow(storeName: 'اسواق البركة'), SalesRow(storeName: 'ماركت السيد')]), 2);
  });

  testWidgets('two shops with the same name are two shops, and the figure says what it counts', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(_FakeApi()),
        authStateProvider.overrideWith(_StubAuth.new),
      ],
      child: MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Consumer(
          builder: (_, ref, _) =>
              ref.watch(authStateProvider).hasValue ? const Scaffold(body: ReportsPage()) : const SizedBox(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الحركة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الكروت المباعة'));
    await tester.pumpAndSettle();

    expect(find.text('140'), findsOneWidget, reason: 'the cards: 20 + 30 + 40 + 50');
    expect(find.text('متاجر باعت'), findsOneWidget);
    expect(find.text('3'), findsOneWidget, reason: 'three shops sold; by name it said 2');
    expect(find.text('2'), findsNothing);
  });
}
