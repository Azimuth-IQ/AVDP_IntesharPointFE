import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/app/theme.dart';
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

import '../suppliers/rabiaa_kit.dart' show loadAppFonts;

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

/// Opens «الحركة» → «الكروت المباعة» on a screen of [size].
Future<void> _openSoldCards(WidgetTester tester, Size size, {String lang = 'ar', double textScale = 1}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(_FakeApi()),
      authStateProvider.overrideWith(_StubAuth.new),
    ],
    child: MaterialApp(
      theme: buildBrandThemes().light,
      locale: Locale(lang),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Consumer(
        builder: (_, ref, _) =>
            ref.watch(authStateProvider).hasValue ? const Scaffold(body: ReportsPage()) : const SizedBox(),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text(lang == 'ar' ? 'الحركة' : 'Activity'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(lang == 'ar' ? 'الكروت المباعة' : 'Sold cards'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFonts);

  test('a shop is its account; its name only when a server sends no account', () {
    int shops(List<SalesRow> rows) => rows.map((r) => r.shopKey).toSet().length;
    expect(shops(const [SalesRow(storeId: 'p1', storeName: 'اسواق البركة'), SalesRow(storeId: 'p2', storeName: 'اسواق البركة')]), 2);
    expect(shops(const [SalesRow(storeId: 'p1', storeName: 'الاسم القديم'), SalesRow(storeId: 'p1', storeName: 'الاسم الجديد')]), 1);
    expect(shops(const [SalesRow(storeName: 'اسواق البركة'), SalesRow(storeName: 'ماركت السيد')]), 2);
  });

  testWidgets('two shops with the same name are two shops, and the figure says what it counts', (tester) async {
    await _openSoldCards(tester, const Size(1400, 1000));

    expect(find.text('140'), findsOneWidget, reason: 'the cards: 20 + 30 + 40 + 50');
    expect(find.text('متاجر باعت'), findsOneWidget);
    expect(find.text('3'), findsOneWidget, reason: 'three shops sold; by name it said 2');
    expect(find.text('2'), findsNothing);
  });

  // On a phone 360 wide the dates, × and «تصدير» were 57 px (Arabic) and 65 px (English) too wide for their line, and
  // “Stores that sold” was cut to “Stores tha…”.
  for (final (lang, width, scale) in [('ar', 360.0, 1.0), ('en', 360.0, 1.0), ('ar', 320.0, 1.0), ('en', 320.0, 1.0), ('ar', 360.0, 1.3), ('en', 360.0, 1.3)]) {
    testWidgets('a phone: $lang, $width wide, letters × $scale: the dates, × and Export stand beside each other', (tester) async {
      await _openSoldCards(tester, Size(width, 800), lang: lang, textScale: scale);
      // PROD-198: the page opens on today alone; two dates stand there after a longer period.
      final month = find.text(lang == 'ar' ? '30 يوم' : '30 days');
      await tester.ensureVisible(month);
      await tester.tap(month);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final dates = tester.getRect(find.ancestor(of: find.byIcon(Icons.date_range), matching: find.bySubtype<OutlinedButton>()).first);
      final clear = tester.getRect(find.ancestor(of: find.byIcon(Icons.clear), matching: find.byType(IconButton)).first);
      final export = tester.getRect(find.ancestor(of: find.byIcon(Icons.download_outlined), matching: find.bySubtype<OutlinedButton>()).first);
      for (final (a, b) in [(dates, clear), (clear, export), (dates, export)]) {
        expect(a.overlaps(b), isFalse, reason: '$a lies on $b');
      }
      for (final r in [dates, clear, export]) {
        expect(r.left >= 0 && r.right <= width, isTrue, reason: '$r is outside $width');
      }
      final d = tester.widget<Text>(find.descendant(of: find.ancestor(of: find.byIcon(Icons.date_range), matching: find.bySubtype<OutlinedButton>()).first, matching: find.byType(Text)));
      expect(d.data, matches(RegExp(r'^\d{4}-\d\d-\d\d →\n\d{4}-\d\d-\d\d$')), reason: 'one whole date on each line');
      if (width >= 360 && scale == 1) {
        for (final words in lang == 'ar' ? ['إجمالي الكروت المباعة', 'متاجر باعت'] : ['Total cards sold', 'Stores that sold']) {
          expect(tester.renderObject<RenderParagraph>(find.text(words)).didExceedMaxLines, isFalse, reason: '«$words» is cut');
        }
      }
    });
  }
}
