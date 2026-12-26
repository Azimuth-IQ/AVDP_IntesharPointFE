import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inteshar/app/router.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/inventory/presentation/inventory_page.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_inventory_card.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_mine_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:inteshar/shared/widgets/app_scaffold.dart';

import 'rabiaa_kit.dart';

/// PROD-133, what everyone below HQ sees of Al-Rabiaa. A main agent reads its own amount, prices and sales and
/// changes nothing (the owner, 25 Dec 2026: «even main agents can't manage sell prices for anyone»); a sub-agent and
/// a shop have no page for it, because «the rest is like normal vouchers».
FakeServer _agentServer({bool whole = false, bool on = true, double given = 100000, double used = 23000}) => FakeServer(data: {
      Endpoints.nojoomMe: (_) => {
            'enabled': on,
            'type': 'AGENT1',
            'agent': on ? {'entityId': 'm1', 'given': given, 'used': used, 'left': given - used, 'wholeWallet': whole} : null,
          },
      Endpoints.nojoomMyPrices: (_) => [
            {'sku': 'NJ-1M', 'name': 'شهر واحد', 'governorate': 'BAGHDAD', 'price': 23000, 'inStock': true},
            {'sku': 'NJ-1M', 'name': 'شهر واحد', 'governorate': 'NAJAF', 'price': 21000, 'inStock': false},
          ],
      Endpoints.nojoomMyMoves: (_) => [
            {'id': '1', 'type': 'GIVE', 'agentId': 'm1', 'amount': 100000, 'leftAfter': 100000, 'at': '2026-12-25T18:00:00Z'},
          ],
      Endpoints.nojoomMyReport: (_) => {
            'type': 'AGENT1', 'cards': 5, 'paid': 115000, 'charged': null, 'difference': null,
            'lines': [
              {'sku': 'NJ-1M', 'name': 'شهر واحد', 'governorate': 'BAGHDAD', 'cards': 5, 'price': 23000, 'cost': null, 'paid': 115000, 'difference': null},
            ],
            'accounts': [
              {'entityId': 's1', 'name': 'محل الكرادة', 'type': 'STORE', 'cards': 5, 'paid': 115000, 'charged': null, 'difference': null, 'lines': const []},
            ],
          },
    });

FakeSession _mainAgent() => FakeSession(type: 'AGENT1');

class _NoContext extends Fake implements BuildContext {}

class _NoState extends Fake implements GoRouterState {}

/// The app's own menu for an account of [type]. A 2-segment route takes every destination.
Future<void> _menu(WidgetTester tester, String type, {bool on = true, Set<Capability>? only}) async {
  tester.view.physicalSize = const Size(1400, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(initialLocation: '/x/home', routes: [
    GoRoute(path: '/:prefix/:section', builder: (_, _) => const AppShell(child: SizedBox.shrink())),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [authStateProvider.overrideWith(() => FakeSession(type: type, on: on, only: only))],
    child: MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFonts);

  group('a main agent\'s page', () {
    testWidgets('what is left for its shops, each card\'s price, and what they sold; never the difference', (tester) async {
      await open(tester, _agentServer(), const NojoomMinePage(), session: _mainAgent);
      expect(tester.widget<Text>(byKey('nojoom-mine-left')).data, '77,000 IQD');
      expect(texts(tester, byKey('nojoom-mine')), containsAllInOrder(['Given', '100,000 IQD', 'Used by sales', '23,000 IQD']));
      expect(texts(tester, byKey('nojoom-mine-NJ-1M')), [
        'شهر واحد',
        'Governorate', 'Price',
        'Baghdad', '23,000',
        'Najaf', 'Sold out', '21,000',
      ]);
      expect(texts(tester, byKey('nojoom-report')), ['Cards sold', '5', 'Paid by the shops', '115,000 IQD']);
      expect(find.text('5 cards × 23,000 = 115,000'), findsOneWidget);
      expect(find.text('5 cards · Paid by the shops 115,000'), findsOneWidget, reason: 'by account');
      expect(find.byType(TextField), findsNothing, reason: 'nothing here can be typed');
      for (final hqs in ['Difference', 'Our cost', 'Paid to Al-Rabiaa', 'outside the system']) {
        expect(find.textContaining(hqs), findsNothing, reason: 'HQ\'s to know: $hqs');
      }
    });

    testWidgets('one that sells from the whole wallet has no amount to run out of', (tester) async {
      await open(tester, _agentServer(whole: true), const NojoomMinePage(), session: _mainAgent);
      expect(find.text('Your shops sell from HQ\'s whole wallet'), findsOneWidget);
      expect(byKey('nojoom-mine-left'), findsNothing);
    });

    testWidgets('its moves are what HQ gave and took back', (tester) async {
      await open(tester, _agentServer(), const NojoomMinePage(), session: _mainAgent);
      await tap(tester, find.text('Moves'));
      expect(find.text('Given by HQ'), findsOneWidget);
      expect(find.text('+100,000'), findsOneWidget);
    });

    testWidgets('no report without the reports section; switched off, nothing but that is asked for', (tester) async {
      final server = _agentServer();
      await open(tester, server, const NojoomMinePage(), session: () => FakeSession(type: 'AGENT1', only: {Capability.MANAGE_POS}));
      expect(server.read.map((r) => r.path), isNot(contains(Endpoints.nojoomMyReport)));

      final off = _agentServer(on: false);
      await open(tester, off, const NojoomMinePage(key: ValueKey('off')), session: _mainAgent);
      expect(find.text('Al-Rabiaa\'s cards are switched off on this server.'), findsOneWidget);
      expect(off.read.map((r) => r.path), [Endpoints.nojoomMe]);
    });

    for (final (lang, width) in [('ar', 360.0), ('en', 360.0), ('ar', 1280.0)]) {
      testWidgets('fits in $lang at $width', (tester) async {
        await open(tester, _agentServer(given: 1234567890), const NojoomMinePage(), lang: lang, width: width, session: _mainAgent);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the line on the inventory page', () {
    final line = byKey('nojoom-inventory-card');

    testWidgets('a main agent\'s own, and it leads to its page', (tester) async {
      await open(tester, _agentServer(), const NojoomInventoryCard(), session: _mainAgent);
      expect(texts(tester, line), ['Al-Rabiaa inventory', '77,000 IQD', 'Given 100,000 IQD · Used by sales 23,000 IQD']);
      await tap(tester, line);
      expect(find.text('at /agent1/nojoom'), findsOneWidget);
    });

    testWidgets('HQ\'s is its wallet', (tester) async {
      final server = FakeServer(data: {
        Endpoints.nojoomMe: (_) => {
              'enabled': true, 'type': 'INTESHAR',
              'hq': {'typed': true, 'typedLeft': 483500, 'worth': 483500, 'withAgents': 77000, 'canGive': 406500},
            },
      });
      await open(tester, server, const NojoomInventoryCard(), lang: 'ar');
      expect(texts(tester, line), ['مخزون الرابعة', '483,500 د.ع', 'لدى الوكلاء الرئيسيين 77,000 د.ع · المتبقي للمنح 406,500 د.ع']);
      await tap(tester, line);
      expect(find.text('at /hq/nojoom'), findsOneWidget);
    });

    testWidgets('HQ\'s when Al-Rabiaa stopped saying what is in the wallet it goes by: not known, not 0', (tester) async {
      final server = FakeServer(data: {
        Endpoints.nojoomMe: (_) => {
              'enabled': true, 'type': 'INTESHAR',
              'hq': {'typed': false, 'typedLeft': 483500, 'walletUnreadable': true, 'worth': 0, 'withAgents': 77000, 'canGive': 0},
            },
      });
      await open(tester, server, const NojoomInventoryCard());
      expect(texts(tester, line).sublist(0, 2), ['Al-Rabiaa inventory', '—']);
      expect(texts(tester, line).last, startsWith('Al-Rabiaa no longer gives our wallet\'s amount'));
    });

    testWidgets('HQ looking at a main agent sees that agent\'s, and at anyone else nothing', (tester) async {
      final server = FakeServer(data: {
        Endpoints.nojoomAgents: (_) => [
              {'entityId': 'm1', 'name': 'الانتشار', 'amount': {'given': 100000, 'used': 23000, 'left': 77000}},
            ],
      });
      await open(tester, server, const NojoomInventoryCard(agentId: 'm1'));
      expect(texts(tester, line)[1], '77,000 IQD');
      await tap(tester, line);
      expect(find.text('at /hq/nojoom?tab=agents'), findsOneWidget);

      await open(tester, server, const NojoomInventoryCard(key: ValueKey('sub'), agentId: 's1'));
      expect(line, findsNothing);
    });

    testWidgets('is there for HQ and for a main agent\'s own stock; nobody else even asks for it', (tester) async {
      /// What the page asked Al-Rabiaa's side of the server, when it shows the line; [none] when it shows none.
      const none = 'no line';
      Future<List<String>> page(String type, {String? entityId}) async {
        final server = FakeServer(data: {
          ..._agentServer().data,
          Endpoints.productSummaryByEntity: (_) => const [],
          Endpoints.nojoomAgents: (_) => const [],
        });
        await open(tester, server, InventoryPage(key: UniqueKey(), entityId: entityId), width: 1000,
            session: () => FakeSession(type: type));
        return [
          if (find.byType(NojoomInventoryCard).evaluate().isEmpty) none,
          ...server.read.map((r) => r.path).where((p) => p.contains('/nojoom/')),
        ];
      }

      expect(await page('INTESHAR'), [Endpoints.nojoomMe]);
      expect(await page('INTESHAR', entityId: 'm1'), [Endpoints.nojoomAgents]);
      expect(await page('AGENT1'), [Endpoints.nojoomMe]);
      for (final (type, child) in [('AGENT1', 's1'), ('AGENT2', null), ('AGENT2', 'p1'), ('STORE', null)]) {
        expect(await page(type, entityId: child), [none], reason: '$type looking at ${child ?? 'its own stock'}');
      }
    });
  });

  group('the menu', () {
    testWidgets('HQ and main agents have the page; sub-agents and shops do not', (tester) async {
      for (final (type, shown) in [('INTESHAR', true), ('AGENT1', true), ('AGENT2', false), ('STORE', false)]) {
        await _menu(tester, type);
        expect(find.text('Al-Rabiaa'), shown ? findsOneWidget : findsNothing, reason: type);
      }
    });

    testWidgets('nobody has it while supplier cards are switched off (production today)', (tester) async {
      for (final type in ['INTESHAR', 'AGENT1']) {
        await _menu(tester, type, on: false);
        expect(find.text('Al-Rabiaa'), findsNothing, reason: type);
      }
    });

    testWidgets('an HQ user opens it with any of its sections, and not without one', (tester) async {
      for (final section in [Capability.MANAGE_CATALOG, Capability.CREATE_TRANSACTIONS, Capability.MANAGE_PRICING, Capability.MANAGE_COMPANIES]) {
        await _menu(tester, 'INTESHAR', only: {section});
        expect(find.text('Al-Rabiaa'), findsOneWidget, reason: section.name);
      }
      await _menu(tester, 'INTESHAR', only: {Capability.VIEW_REPORTS});
      expect(find.text('Al-Rabiaa'), findsNothing);
    });
  });

  test('old addresses lead somewhere: HQ and main agents to the page, everyone else home', () async {
    final c = ProviderContainer(overrides: [authStateProvider.overrideWith(FakeSession.new)]);
    addTearDown(c.dispose);
    final to = <String, String?>{};
    Future<void> walk(List<RouteBase> routes) async {
      for (final r in routes) {
        if (r is GoRoute && RegExp(r'/(nojoom|credit|suppliers)$').hasMatch(r.path)) {
          to[r.path] = await r.redirect?.call(_NoContext(), _NoState());
        }
        await walk(r.routes);
      }
    }

    await walk(c.read(routerProvider).configuration.routes);
    expect(to, {
      '/hq/nojoom': null, // the page itself
      '/hq/suppliers': '/hq/nojoom',
      '/hq/credit': '/hq/nojoom',
      '/agent1/nojoom': null,
      '/agent1/credit': '/agent1/nojoom',
      '/agent2/nojoom': '/agent2/home',
      '/agent2/credit': '/agent2/home',
      '/store/nojoom': '/store/home',
      '/store/credit': '/store/home',
    });
  });
}
