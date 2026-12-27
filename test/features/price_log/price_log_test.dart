import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inteshar/app/router.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/price_log/data/price_log_repository.dart';
import 'package:inteshar/features/price_log/domain/price_change.dart';
import 'package:inteshar/features/price_log/presentation/price_log_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';

/// PROD-040: HQ's price-change log.
class _FakeRepo implements PriceLogRepository {
  _FakeRepo(this.pages, {this.refuse = false});

  /// Page index -> rows; the last page has no more after it.
  final List<List<PriceChange>> pages;
  final bool refuse;
  final calls = <Map<String, Object?>>[];

  @override
  Future<PriceChangePage> read({
    String? from,
    String? to,
    String? entityId,
    String? companyId,
    String? kind,
    int page = 0,
    int size = 50,
  }) async {
    calls.add({'from': from, 'to': to, 'entityId': entityId, 'companyId': companyId, 'kind': kind, 'page': page});
    if (refuse) {
      // Thrown the way the real app sees a refusal: a DioException wrapping the ApiException.
      final opts = RequestOptions(path: '/api/price-changes');
      throw DioException(
        requestOptions: opts,
        response: Response(requestOptions: opts, statusCode: 403),
        error: const ApiException('Only HQ users allowed to see the price-change log may open it', 403),
      );
    }
    final rows = page < pages.length ? pages[page] : const <PriceChange>[];
    return PriceChangePage(rows, page, page < pages.length - 1);
  }

  @override
  Future<(List<PriceChange>, bool)> readAll({
    String? from,
    String? to,
    String? entityId,
    String? companyId,
    String? kind,
    int maxRows = 20000,
  }) async =>
      ([for (final p in pages) ...p], false);
}

PriceChange _agent({num? oldPrice = 5100, num? newPrice = 5200}) => PriceChange(
      id: 'r1',
      at: DateTime(2026, 11, 28, 19, 30),
      kind: PriceChange.agentPrice,
      via: PriceChange.viaSheet,
      byEntityName: 'تجريبي',
      byPhone: '07700000001',
      forEntityId: 'a1',
      forEntityName: 'تجريبي',
      forEntityType: 'AGENT1',
      sku: 'ASIA5',
      categoryName: 'Asiacell 5000',
      companyName: 'Asiacell',
      oldPrice: oldPrice,
      newPrice: newPrice,
    );

const _floor = PriceChange(
  id: 'r2',
  kind: PriceChange.priceFloor,
  via: PriceChange.viaCompany,
  byEntityName: 'HQ',
  byPhone: '07700000009',
  companyName: 'Zain',
  floorBefore: false,
  floorAfter: true,
);

Future<void> _pump(WidgetTester tester, _FakeRepo repo, {AuthState? session}) async {
  tester.view.physicalSize = const Size(1200, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [if (session != null) authStateProvider.overrideWith(() => _StubAuth(session))],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: PriceLogPage(
        repository: repo,
        loadAgents: () async => const [('a1', 'تجريبي'), ('a2', 'جذور اسيا')],
        loadCompanies: () async => const [('asiacell', 'Asiacell'), ('zain', 'Zain')],
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

class _StubAuth extends AuthController {
  _StubAuth(this._state);
  final AuthState _state;
  @override
  Future<AuthState> build() async => _state;
}

void main() {
  group('wire model', () {
    test('reads the server\'s row, with the time as ISO text or epoch seconds', () {
      final iso = PriceChange.fromJson({
        'id': 'x',
        'at': '2026-11-28T16:30:00Z',
        'kind': 'AGENT_PRICE',
        'via': 'PAGE',
        'byEntityName': 'تجريبي',
        'forEntityId': 'a1',
        'sku': 'ASIA5',
        'categoryName': null,
        'oldPrice': null,
        'newPrice': 5100.0,
      });
      expect(iso.at!.toUtc(), DateTime.utc(2026, 11, 28, 16, 30));
      expect(iso.oldPrice, isNull, reason: 'no price before');
      expect(iso.newPrice, 5100);
      expect(iso.category, 'ASIA5', reason: 'the SKU when the name is unknown');
      expect(iso.direction, 0);

      final epoch = PriceChange.fromJson({'at': 1795012517.5, 'oldPrice': 5100, 'newPrice': 5000});
      expect(epoch.at!.toUtc().millisecondsSinceEpoch, 1795012517500);
      expect(epoch.direction, -1);

      final page = PriceChangePage.fromJson({
        'items': [
          {'id': 'a', 'kind': 'PRICE_FLOOR', 'floorBefore': false, 'floorAfter': true},
        ],
        'page': 2,
        'hasMore': true,
      });
      expect(page.items.single.floorAfter, isTrue);
      expect(page.page, 2);
      expect(page.hasMore, isTrue);
    });
  });

  group('permission', () {
    test('is an HQ permission with its own label, never in an agent\'s presets', () {
      expect(Capability.VIEW_PRICE_LOG.ar, 'سجل تغيير الأسعار');
      expect(hqOnlyCapabilities, contains(Capability.VIEW_PRICE_LOG));
      for (final p in AgentUserPreset.values) {
        expect(p.capabilities, isNot(contains(Capability.VIEW_PRICE_LOG)), reason: p.name);
      }
      // An agent admin saved before PROD-040 (every capability of the time) still reads as "admin".
      final before = Capability.values.where((c) => c != Capability.VIEW_PRICE_LOG).toSet();
      expect(presetForCapabilities(UserRole.ADMIN, before), AgentUserPreset.admin);
    });

    test('an HQ user ticked for the log alone may open it; one with reports only may not', () {
      AuthAuthenticated hq(Set<Capability> caps) => AuthAuthenticated(
            entity: Entity(id: 'hq', meta: const EntityMeta(name: 'HQ'), type: EntityType.INTESHAR),
            role: UserRole.ADMIN,
            capabilities: caps,
            effectiveCapabilities: caps,
          );
      expect(hq({Capability.VIEW_PRICE_LOG}).can({Capability.VIEW_PRICE_LOG}), isTrue);
      expect(hq({Capability.VIEW_REPORTS}).can({Capability.VIEW_PRICE_LOG}), isFalse);
      expect(hq({Capability.AGENT_ADMIN}).can({Capability.VIEW_PRICE_LOG}), isTrue, reason: 'full admin');
    });

    test('the page is mounted at /hq/price-log', () {
      final container = ProviderContainer(overrides: [
        authStateProvider.overrideWith(() => _StubAuth(AuthAuthenticated(
              entity: Entity(id: 'e', meta: const EntityMeta(name: 'HQ'), type: EntityType.INTESHAR),
              role: UserRole.ADMIN,
            ))),
      ]);
      addTearDown(container.dispose);
      Iterable<GoRoute> all(List<RouteBase> roots) sync* {
        for (final r in roots) {
          if (r is GoRoute) yield r;
          yield* all(r.routes);
        }
      }

      final paths = all(container.read(routerProvider).configuration.routes).map((r) => r.path);
      expect(paths, contains('/hq/price-log'));
    });
  });

  group('page', () {
    testWidgets('shows who changed whose price, from what to what, when and how', (tester) async {
      await _pump(tester, _FakeRepo([
        [_agent(), _floor, _agent(oldPrice: null, newPrice: 5000)],
      ]));

      expect(find.text('تجريبي — Asiacell 5000'), findsNWidgets(2));
      expect(find.text('5,100 → 5,200'), findsOneWidget);
      expect(find.text('— → 5,000'), findsOneWidget, reason: 'no price before');
      expect(find.textContaining('By: تجريبي · 07700000001'), findsNWidgets(2));
      expect(find.textContaining('Excel sheet'), findsNWidgets(2));
      expect(find.text('Off → On'), findsOneWidget);
      expect(find.textContaining('Zain — '), findsOneWidget);
      expect(find.textContaining('Nobody can edit or delete'), findsOneWidget);
      // Nothing on the page offers to change a row.
      expect(find.byIcon(Icons.delete_outline), findsNothing);
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
    });

    testWidgets('asks for the last 7 days first, and "Show more" reads the next page', (tester) async {
      final repo = _FakeRepo([
        [_agent()],
        [_agent(oldPrice: 5000, newPrice: 5100)],
      ]);
      await _pump(tester, repo);

      final first = repo.calls.single;
      expect(first['page'], 0);
      final from = DateTime.parse(first['from']! as String), to = DateTime.parse(first['to']! as String);
      expect(to.difference(from).inDays, 6);

      await tester.tap(find.text('Show more'));
      await tester.pumpAndSettle();
      expect(repo.calls.last['page'], 1);
      expect(find.text('5,000 → 5,100'), findsOneWidget);
      expect(find.text('Show more'), findsNothing);
    });

    testWidgets('a filter reads again from the first page with it', (tester) async {
      final repo = _FakeRepo([
        [_agent()],
      ]);
      await _pump(tester, repo);

      await tester.tap(find.text('All kinds'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Price floor (Asiacell / Zain)').last);
      await tester.pumpAndSettle();
      expect(repo.calls.last['kind'], PriceChange.priceFloor);
      expect(repo.calls.last['page'], 0);

      await tester.tap(find.text('All agents'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('جذور اسيا').last);
      await tester.pumpAndSettle();
      expect(repo.calls.last['entityId'], 'a2');
      expect(repo.calls.last['kind'], PriceChange.priceFloor, reason: 'filters add up');
    });

    // PROD-133: only HQ sets the prices of Al-Rabiaa's cards, per governorate, at every level.
    testWidgets('a price of Al-Rabiaa\'s card says whose, which card, where, and which of its two prices', (tester) async {
      PriceChange api(Map<String, dynamic> more) => PriceChange.fromJson({
            'kind': 'API_PRICE', 'via': 'API_CARDS', 'byEntityName': 'HQ', 'sku': 'NJ-1M', 'categoryName': '1 Month',
            'companyName': 'Al-Rabiaa', ...more,
          });
      final repo = _FakeRepo([
        [
          api({'forEntityId': 'a1', 'forEntityName': 'تجريبي', 'forEntityType': 'AGENT1', 'governorate': 'BAGHDAD', 'oldPrice': null, 'newPrice': 23000}),
          api({'forEntityId': 'a1', 'forEntityName': 'تجريبي', 'forEntityType': 'AGENT1', 'governorate': null, 'oldPrice': 25000, 'newPrice': null}),
          api({'governorate': 'BASRA', 'oldPrice': 20000, 'newPrice': 21000}),
        ],
      ]);
      await _pump(tester, repo,
          session: AuthAuthenticated(
            entity: Entity.fromJson({'id': 'hq', 'type': 'INTESHAR', 'meta': {'name': 'HQ'}, 'suppliersEnabled': true}),
            role: UserRole.ADMIN,
          ));

      expect(find.text('تجريبي — 1 Month · Baghdad'), findsOneWidget);
      expect(find.text('— → 23,000'), findsOneWidget, reason: 'it followed the level above before');
      expect(find.text('تجريبي — 1 Month'), findsOneWidget, reason: 'one number for every governorate');
      expect(find.text('25,000 → —'), findsOneWidget, reason: 'it follows the level above again');
      expect(find.text('Everyone — 1 Month · Basra'), findsOneWidget, reason: 'HQ\'s number for everyone');
      expect(find.textContaining('Al-Rabiaa page'), findsNWidgets(3));

      await tester.tap(find.text('All kinds'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Al-Rabiaa price').last);
      await tester.pumpAndSettle();
      expect(repo.calls.last['kind'], PriceChange.apiPrice);
    });

    // PROD-057: the same kind of change on Asiacell's page. Its rows were called Al-Rabiaa's.
    testWidgets('a price is named after the supplier it is of; the filter names all that are switched on', (tester) async {
      PriceChange of(String? supplier, String name) => PriceChange.fromJson({
            'kind': 'API_PRICE', 'via': 'API_CARDS', 'byEntityName': 'HQ', 'sku': name, 'categoryName': name,
            'supplierId': supplier, 'oldPrice': null, 'newPrice': 5200,
          });
      await _pump(tester, _FakeRepo([[of('MASAL', 'Top-up 5,000'), of(null, '1 Month')]]),
          session: AuthAuthenticated(
            entity: Entity.fromJson({'id': 'hq', 'type': 'INTESHAR', 'meta': {'name': 'HQ'}, 'suppliersEnabled': true, 'topUpsEnabled': true}),
            role: UserRole.ADMIN,
          ));
      expect(find.text('Asiacell top-up price'), findsOneWidget);
      expect(find.textContaining('Asiacell top-up page'), findsOneWidget);
      expect(find.text('Al-Rabiaa price'), findsOneWidget, reason: 'an older row names no supplier');
      await tester.tap(find.text('All kinds'));
      await tester.pumpAndSettle();
      expect(find.text('Al-Rabiaa or Asiacell top-up price'), findsOneWidget);
    });

    testWidgets('where Al-Rabiaa\'s cards are switched off, the log offers no filter for them', (tester) async {
      await _pump(tester, _FakeRepo([[_agent()]]),
          session: AuthAuthenticated(
            entity: Entity(id: 'hq', meta: const EntityMeta(name: 'HQ'), type: EntityType.INTESHAR),
            role: UserRole.ADMIN,
          ));
      await tester.tap(find.text('All kinds'));
      await tester.pumpAndSettle();
      expect(find.text('Official price'), findsWidgets);
      expect(find.text('Al-Rabiaa price'), findsNothing);
    });

    testWidgets('an HQ user without the permission sees a plain refusal, not a crash', (tester) async {
      await _pump(tester, _FakeRepo(const [], refuse: true));
      expect(find.textContaining('price-change log may open it'), findsNothing,
          reason: 'not the server\'s developer text');
      expect(find.textContaining('do not have the "Price-change log" permission'), findsOneWidget);
      expect(find.text('No price changes in these dates'), findsNothing);
    });

    testWidgets('an empty window says so', (tester) async {
      await _pump(tester, _FakeRepo(const [[]]));
      expect(find.text('No price changes in these dates'), findsOneWidget);
    });
  });
}
