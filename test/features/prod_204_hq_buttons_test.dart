import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/core/auth/hq_sections.dart';
import 'package:inteshar/features/companies/presentation/companies_page.dart';
import 'package:inteshar/features/entities/domain/entity_summary_row.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/entities/presentation/entity_directory_page.dart';
import 'package:inteshar/features/entities/presentation/entity_row_actions.dart';
import 'package:inteshar/features/inventory/presentation/batch_add_page.dart';
import 'package:inteshar/features/inventory/presentation/definitions_page.dart';
import 'package:inteshar/features/inventory/presentation/inventory_page.dart';
import 'package:inteshar/features/notifications/presentation/hq_notifications_page.dart';
import 'package:inteshar/features/pos_admin/presentation/pos_admin_page.dart';
import 'package:inteshar/features/pos_admin/presentation/pos_archive.dart';
import 'package:inteshar/features/pricing/presentation/pricing_page.dart';
import 'package:inteshar/features/reports/presentation/reports_page.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_page.dart';
import 'package:inteshar/features/system_activity/presentation/system_activity_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'suppliers/rabiaa_kit.dart';

/// PROD-204 (the client, 31 Dec): «اتاحة الأقسام وتفاصيلها للاضهار او الاخفاء»: on each of HQ's pages a button is there only for
/// a user it was opened to. The server refuses the rest (`Prod204HqSectionsIntegrationTest`); here nobody is shown a
/// button that would be refused.

/// The permissions the server sends along with the lines (`HqSections.permissionsOf`), written out here: what a page
/// asks is the permission AND the line.
Set<Capability> _given(List<String> lines) => {
      for (final k in lines)
        ...switch (k) {
          _ when k.startsWith('hq.home') || k.startsWith('hq.reports') || k == 'hq.prints' || k == 'hq.inventory' => {Capability.VIEW_REPORTS},
          _ when k.startsWith('hq.agents.') => {Capability.MANAGE_AGENTS},
          _ when k.startsWith('hq.pos') || k.startsWith('pos.') => {Capability.MANAGE_POS},
          _ when k.startsWith('hq.batch') || k.startsWith('hq.catalog') || k == 'hq.inventory.change' || k == 'hq.templates' => {Capability.MANAGE_CATALOG},
          _ when k.startsWith('hq.companies') => {Capability.MANAGE_COMPANIES},
          _ when k.startsWith('hq.prices') => {Capability.MANAGE_PRICING},
          'hq.nojoom.cards' || 'hq.masal.cards' => {Capability.MANAGE_CATALOG},
          'hq.nojoom.companies' || 'hq.masal.companies' => {Capability.MANAGE_COMPANIES},
          'hq.nojoom.prices' || 'hq.masal.prices' => {Capability.MANAGE_PRICING},
          'hq.nojoom.amounts' || 'hq.masal.amounts' || 'hq.takeBack' => {Capability.CREATE_TRANSACTIONS},
          _ => const <Capability>{},
        },
    };

FakeSession Function() _user(List<String> lines) => () => FakeSession(lines: lines, only: _given(lines), topUps: true);

/// A page of HQ with, for each key, what stands on it because of that key. [stays] is there for everybody who may open the
/// page (it proves the page was drawn); [first] uncovers a menu or a tab.
class _Page {
  final Widget Function() page;
  final Map<String, Object? Function(Map<String, dynamic>)> data;
  final Map<String, List<Finder>> shows;
  final Finder stays;
  final Future<void> Function(WidgetTester)? first;
  const _Page({required this.page, required this.data, required this.shows, required this.stays, this.first});
}

Map<String, dynamic> _list(List<Map<String, dynamic>> items) => {'items': items, 'page': 0, 'size': 50, 'hasMore': false};

const _shop = {
  'id': 's1', 'type': 'STORE', 'parent': 'a1', 'hostName': 'الانتشار', 'active': true, 'meta': {'name': 'ركن الجوال'},
  'profile': {'ownerName': 'مالك'}, 'users': [{'id': 'u1', 'phone': '07700000001', 'role': 'USER', 'isPos': true}],
};

/// Opens the menu of a row when this user has one.
Future<void> _menu(WidgetTester t) async {
  final menu = find.byWidgetPredicate((w) => w is PopupMenuButton<String>);
  if (menu.evaluate().isNotEmpty) await tap(t, menu.first);
}

Future<void> _tab(WidgetTester t, String label) async {
  if (find.text(label).evaluate().isNotEmpty) await tap(t, find.text(label).first);
}

final _pages = <String, List<_Page>>{
  'hq.companies': [
    _Page(
      page: () => const CompaniesPage(),
      data: {Endpoints.companyReadAll: (_) => [{'id': 'c1', 'name': 'ZAIN', 'active': true}]},
      stays: find.text('ZAIN'),
      first: _menu,
      shows: {
        'hq.companies.edit': [find.text('New Company'), byKey('company-settings-c1'), find.text('Edit')],
        'hq.companies.delete': [find.text('Delete')],
      },
    ),
  ],
  'hq.catalog': [
    _Page(
      page: () => const DefinitionsPage(),
      data: {
        Endpoints.companyReadAll: (_) => [{'id': 'c1', 'name': 'ZAIN', 'active': true}],
        Endpoints.definitionReadAll: (_) => [{'id': 'z5', 'name': 'Zain 5', 'sku': 'ZAIN-5000', 'companyId': 'c1', 'defaultPrice': '5000'}],
      },
      stays: find.text('Zain 5'),
      first: _menu,
      shows: {
        'hq.catalog.edit': [find.byType(FloatingActionButton), find.byIcon(Icons.edit_outlined)],
        'hq.catalog.delete': [find.byIcon(Icons.delete_outline)],
      },
    ),
  ],
  'hq.prices': [
    _Page(
      page: () => const PricingPage(),
      data: {
        Endpoints.pricingCatalog: (_) => {
              'inventoryWorth': 0,
              'rows': [{'sku': 'ASIA-5000', 'name': 'اسيا 5,000', 'companyName': 'اسياسيل', 'officialPrice': 5000, 'effectivePrice': 5000}],
            },
        Endpoints.entityChildren: (_) => _list([{'id': 'a1', 'name': 'الانتشار', 'type': 'AGENT1', 'governorates': ['BAGHDAD']}]),
      },
      stays: find.text('Export'),
      shows: {
        'hq.prices.edit': [find.text('Upload'), find.byIcon(Icons.save_outlined), find.byWidgetPredicate((w) => w is TextField && w.enabled != false && w.decoration?.suffixText == 'IQD')],
      },
    ),
  ],
  'hq.batch': [
    _Page(
      page: () => const BatchAddPage(),
      data: {
        Endpoints.productBatches: (_) => [
              {'id': 'b1', 'sku': 'ZAIN-5000', 'productName': 'Zain 5', 'ownerId': 'a1', 'ownerName': 'الانتشار', 'totalCount': 5, 'availableCount': 5, 'createdAt': '2027-01-01 01:00:00'},
            ],
        Endpoints.companyReadAll: (_) => const [],
        Endpoints.definitionReadAll: (_) => const [],
      },
      stays: find.text('Zain 5'),
      first: (t) => _tab(t, 'Batches'),
      shows: {
        'hq.batch.upload': [find.text('Upload file')],
        'hq.batch.pause': [find.text('Pause')],
        'hq.batch.withdraw': [find.text('Withdraw'), find.text('Delete')],
        'hq.batch.export': [find.text('Export TXT'), find.text('Export Excel')],
      },
    ),
  ],
  'hq.inventory': [
    _Page(
      page: () => const InventoryPage(),
      data: {
        Endpoints.productSummaryByEntity: (_) => [{'sku': 'ZAIN-5000', 'name': 'Zain 5', 'defaultPrice': 5000, 'total': 4, 'available': 4}],
        Endpoints.entitySummary: (_) => const [],
      },
      stays: find.text('Zain 5'),
      shows: {
        'hq.inventory.change': [find.byTooltip('Transfer or retire')],
      },
    ),
  ],
  'hq.reports': [
    _Page(
      page: () => const ReportsPage(),
      data: const {},
      stays: find.text('Reports'),
      shows: {
        // One group alone needs no row of groups: then its own reports stand there.
        'hq.reports.money': [find.text('POS balances')],
        'hq.reports.stock': [find.text('Detailed')],
        'hq.reports.activity': [find.text('Total sold')],
      },
    ),
  ],
  'hq.notifications': [
    _Page(
      page: () => const HqNotificationsPage(),
      data: {Endpoints.notifications: (_) => _list(const [])},
      stays: find.text('Notifications'),
      shows: {'hq.notifications.send': [find.text('Send')]},
    ),
  ],
  'hq.pos': [
    _Page(
      page: () => const PosAdminPage(),
      data: {
        '/api/pos-quota/network/summary': (_) => {'totalIssued': 9, 'totalUsed': 3, 'unused': 6, 'agents': 1, 'mainAgents': 1, 'subAgents': 0},
        '/api/pos-quota/network': (_) => _list([{'entityId': 'a1', 'name': 'الانتشار', 'tier': 'AGENT1', 'total': 9, 'used': 3, 'available': 6}]),
      },
      stays: find.textContaining('Find a shop'),
      shows: {
        'hq.pos.points': [find.text('Grant POS points')],
        'hq.pos.export': [find.text('Export Excel — every shop'), find.byTooltip('Export this agent\'s shops to Excel')],
      },
    ),
    _Page(
      page: () => const PosAdminPage(targetEntityId: 'a1', targetName: 'الانتشار'),
      data: {
        '/api/pos-quota': (_) => {'entityId': 'a1', 'tier': 'AGENT1', 'total': 9, 'used': 3, 'available': 6},
        '/api/pos-quota/children': (_) => [{'entityId': 'a1', 'available': 6, 'governorates': ['BAGHDAD']}],
        '/api/pos-users/list/page': (_) => _list([_shop]),
      },
      stays: find.text('Copy details'),
      shows: {
        'hq.pos.add': [find.text('Onboard POS')],
        'hq.pos.points': [find.text('Grant slots')],
        'pos.edit': [find.text('Edit')],
        'pos.activity': [find.text('Activity log')],
        'pos.resetPin': [find.text('Reset PIN')],
        'pos.password': [find.text('Reset password')],
        'pos.resetTotp': [find.text('Reset 2FA')],
        'hq.pos.move': [find.text('Move to another agent')],
        'pos.stop': [find.text('Deactivate')],
        'pos.archive': [find.text('Archive')],
      },
    ),
    _Page(
      page: () => PosArchiveView(entityId: 'a1', onChanged: () {}),
      data: {
        Endpoints.posUsersArchived: (_) => [{'id': 's9', 'name': 'شكيب 1', 'hostName': 'الانتشار', 'operatorPhone': '07700000009', 'daysRemaining': 0, 'purgeable': true}],
      },
      stays: find.textContaining('شكيب 1'),
      shows: {
        'pos.archive': [find.text('Restore')],
        'hq.pos.delete': [find.byKey(const Key('purge-s9'))],
      },
    ),
  ],
  'hq.nojoom': [for (final tab in ['overview', 'companies', 'prices', 'agents']) _supplier(Supplier.rabiaa, tab)],
  'hq.masal': [for (final tab in ['overview', 'companies', 'prices', 'agents']) _supplier(Supplier.asiacell, tab)],
};

_Page _supplier(Supplier x, String tab) {
  final own = x == Supplier.rabiaa ? 'hq.nojoom' : 'hq.masal';
  final wallet = {'typed': true, 'typedLeft': 900, 'worth': 900, 'withAgents': 100, 'canGive': 800, 'walletUnreadable': false};
  return _Page(
    page: () => NojoomPage(supplier: x, tab: tab),
    data: {
      x.at(Endpoints.supplierStatus): (_) => {
            'enabled': true, 'mode': 'live', 'keySet': true, 'connected': true, 'amount': wallet, 'offers': 2, 'cardsOnSale': 1,
            'soldLastDay': 0, 'failedLastDay': 0, 'orders': const <String, int>{},
          },
      x.at(Endpoints.supplierOrders): (_) => const [],
      x.at(Endpoints.nojoomCards): (_) => {
            'cards': [
              {'sku': 'NJ-1M', 'name': '1 Month', 'companyKey': '2', 'published': true, 'onSale': true,
               'offers': [{'offerId': '1', 'governorate': 'BAGHDAD', 'vendorPrice': 20000, 'publicPrice': 25000, 'inStock': true}]},
            ],
            'unfiled': const [],
          },
      x.at(Endpoints.nojoomCompanies): (_) => [
            {'key': '2', 'name': 'نجوم', 'byHand': false, 'open': 'NONE', 'agentIds': const [], 'cards': 1, 'published': 1},
          ],
      x.at(Endpoints.nojoomMe): (_) => {'enabled': true, 'type': 'INTESHAR', 'hq': wallet},
      x.at(Endpoints.nojoomAgents): (_) => [
            {'entityId': 'm1', 'name': 'الانتشار', 'governorates': ['BAGHDAD'], 'amount': {'entityId': 'm1', 'given': 100, 'used': 0, 'left': 100, 'wholeWallet': false}, 'handDown': 0},
          ],
      x.at(Endpoints.nojoomPrices): (_) => {
            'entityId': 'hq', 'entityType': 'INTESHAR', 'follows': true,
            'rows': [
              {'sku': 'NJ-1M', 'name': '1 Month', 'company': 'نجوم', 'governorate': x == Supplier.rabiaa ? 'BAGHDAD' : null,
               'publicPrice': 25000, 'vendorPrice': 20000, 'price': {'own': null, 'ownAll': null, 'inherited': 25000, 'from': null, 'now': 25000},
               'belowCost': false, 'published': true, 'inStock': true},
            ],
          },
      Endpoints.masalGroups: (_) => const [],
      x.at(Endpoints.nojoomPriceAccounts): (_) => [{'entityId': 'm1', 'name': 'الانتشار', 'type': 'AGENT1', 'parentId': 'hq', 'own': const []}],
      x.at(Endpoints.nojoomPriceLosses): (_) => const [],
      x.at(Endpoints.nojoomMoves): (_) => const [],
      Endpoints.companyReadAll: (_) => const [],
      Endpoints.definitionReadAll: (_) => const [],
    },
    stays: byKey('nojoom-tab-$tab'),
    shows: switch (tab) {
      'overview' => {
          '$own.cards': [byKey('nojoom-test'), byKey('nojoom-connect')],
          '$own.amounts': [byKey('nojoom-set-low')],
        },
      'companies' => {
          '$own.companies': [byKey('nojoom-company-open-2')],
          '$own.cards': [byKey('nojoom-sync-now'), if (x == Supplier.rabiaa) byKey('nojoom-card-options-NJ-1M')],
        },
      // Without it the same button only opens the prices to read.
      'prices' => {'$own.prices': [find.descendant(of: byKey('nojoom-prices-hq'), matching: find.text('Edit'))]},
      _ => {
          '$own.amounts': [byKey('nojoom-give-m1'), byKey('nojoom-take-back-m1'), byKey('nojoom-whole-m1')],
        },
    },
  );
}

void main() {
  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final MapEntry(key: section, value: pages) in _pages.entries) {
    group(section, () {
      Future<void> show(WidgetTester t, _Page p, List<String> lines) async {
        await open(t, FakeServer(data: p.data), p.page(), width: 1200, height: 2400, session: _user(lines));
        await p.first?.call(t);
        expect(p.stays, findsWidgets, reason: 'the page was drawn');
        expect(t.takeException(), isNull);
      }

      for (final (i, p) in pages.indexed) {
        testWidgets('page ${i + 1}: only to read it, and each button for the one it was opened to', (t) async {
          // The reports are nothing without one of their three groups, so there is no «only to read».
          for (final only in [if (section != 'hq.reports') null, ...p.shows.keys]) {
            await show(t, p, [section, ?only]);
            for (final MapEntry(:key, value: buttons) in p.shows.entries) {
              for (final b in buttons) {
                expect(b, key == only ? findsWidgets : findsNothing, reason: 'with ${only ?? 'the section alone'}: $key');
              }
            }
          }
        });
      }

      test('every button of this section is looked at', () {
        final looked = {for (final p in pages) ...p.shows.keys};
        expect(looked.difference({for (final b in hqButtonsOf(section)) b.key}), isEmpty);
        expect({for (final b in hqButtonsOf(section)) b.key}.difference(looked), isEmpty);
      });
    });
  }

  group('hq.hierarchy', () {
    EntitySummaryRow row(EntityType type) => EntitySummaryRow(
        id: 'row-${type.name}', name: type.name, type: type, parentId: 'p', parentName: 'P', childrenCount: 0, productsCount: 0, userCount: 1, governorates: const ['BAGHDAD']);

    Future<Map<EntityType, List<EntityRowAction>>> actions(WidgetTester t, List<String> lines) async {
      late Map<EntityType, List<EntityRowAction>> seen;
      await open(t, FakeServer(), Consumer(builder: (_, ref, _) {
        seen = {for (final x in EntityType.values) x: availableActions(ref, row(x))};
        return const SizedBox();
      }), session: _user(lines));
      return seen;
    }

    testWidgets('a row offers what was opened', (t) async {
      // An agent's page and its stock to look at are the hierarchy itself.
      final read = [EntityRowAction.open, EntityRowAction.viewInventory];
      final bare = await actions(t, ['hq.hierarchy']);
      expect(bare[EntityType.AGENT1], read);
      expect(bare[EntityType.AGENT2], [EntityRowAction.open]);
      expect(bare[EntityType.STORE], isEmpty);
      for (final (key, action) in [
        ('hq.agents.add', EntityRowAction.addChild),
        ('hq.agents.edit', EntityRowAction.edit),
        ('hq.agents.users', EntityRowAction.manageUsers),
        ('hq.agents.cards', EntityRowAction.visibleProducts),
        ('hq.agents.delete', EntityRowAction.delete),
      ]) {
        final a = await actions(t, ['hq.hierarchy', key]);
        expect(a[EntityType.AGENT1], unorderedEquals([...read, action]), reason: key);
      }
      expect((await actions(t, ['hq.hierarchy', 'hq.pos']))[EntityType.STORE], [EntityRowAction.managePos]);
      // System Activity lists the same accounts: there, without the hierarchy, a row leads nowhere.
      expect((await actions(t, ['hq.home', 'hq.inventory']))[EntityType.AGENT1], isEmpty);
    });

    testWidgets('HQ\'s own users belong to «المستخدمون / المشرفون», not to the agents\' users', (t) async {
      expect((await actions(t, ['hq.hierarchy', 'hq.agents.users']))[EntityType.INTESHAR], isNot(contains(EntityRowAction.manageUsers)));
      expect((await actions(t, ['hq.hierarchy', 'hq.users']))[EntityType.INTESHAR], contains(EntityRowAction.manageUsers));
    });

    testWidgets('the directory: a new agent, and the three signs lead on only where that is open', (t) async {
      FakeServer server() => FakeServer(data: {
            Endpoints.entitySearch: (_) => _list([
                  {'id': 'a1', 'name': 'الانتشار', 'type': 'AGENT1', 'parentId': 'me', 'productsCount': 0, 'userCount': 1, 'governorates': ['BAGHDAD']},
                ]),
            '/api/pos-quota/network': (_) => _list([{'entityId': 'a1', 'name': 'الانتشار', 'tier': 'AGENT1', 'total': 9, 'used': 3, 'available': 6}]),
            Endpoints.pricingUnpricedAgents: (_) => const [],
          });
      Future<void> show(List<String> lines) async {
        await open(t, server(), const EntityDirectoryPage(), width: 1200, height: 900, session: _user(['hq.hierarchy', ...lines]));
        expect(find.text('الانتشار'), findsWidgets);
      }

      await show([]);
      expect(find.text('New Main Agent'), findsNothing);
      expect(byKey('readiness-a1'), findsNothing, reason: 'the signs are for whoever works on agents');
      await show(['hq.agents.add']);
      expect(find.text('New Main Agent'), findsOneWidget);
      final points = find.descendant(of: byKey('readiness-a1'), matching: find.text('6 free of 9'));
      await tap(t, points);
      expect(find.textContaining('at /hq/'), findsNothing, reason: 'the points page is closed');
      await show(['hq.agents.add', 'hq.pos']);
      await tap(t, points);
      expect(find.text('at /hq/pos-users'), findsOneWidget);
    });
  });

  testWidgets('System Activity leads to the reports and the hierarchy only where they are open', (t) async {
    FakeServer server() => FakeServer(data: {
          Endpoints.adminOverview: (_) => {
                'entities': {'total': 7}, 'users': {'total': 3}, 'transactions': {'total': 9},
                'activity': {'windowHours': 24, 'events': 10, 'errors': 0, 'warnings': 0},
              },
          Endpoints.pricingUnpricedAgents: (_) => const [],
        });
    Future<void> home(List<String> lines) async {
      await open(t, server(), const SystemActivityPage(), width: 1200, session: _user(lines), settle: false);
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Everything is running clean'), findsOneWidget);
    }

    final reports = find.textContaining('Totals over a period');
    await home(['hq.home']);
    expect(reports, findsNothing);
    await home(['hq.home', 'hq.reports', 'hq.reports.money']);
    expect(reports, findsOneWidget);
  });
}
