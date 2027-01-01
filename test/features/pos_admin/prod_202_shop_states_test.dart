import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/pos_admin/domain/pos_export.dart';
import 'package:inteshar/features/pos_admin/domain/pos_network.dart';
import 'package:inteshar/features/pos_admin/presentation/pos_admin_page.dart';

import '../suppliers/rabiaa_kit.dart';

/// PROD-202 (Ahmed, 31 Dec): «اضافة في صفحة الادمن النقاط الفعالة + غير الفعالة للكل ومخصصة»: HQ's points page counts
/// the shops that work, are stopped and are archived, and how many really opened the app this week, for everybody and
/// on each agent's line; the stopped ones can be listed.
Map<String, dynamic> _shop(String id, String name, {bool active = true, String agent = 'الانتشار'}) => {
      'id': id,
      'type': 'STORE',
      'parent': 'a1',
      'hostName': agent,
      'active': active,
      'meta': {'name': name},
      'profile': {'ownerName': 'مالك $name'},
      'users': [
        {'id': 'u-$id', 'phone': '0770000$id', 'role': 'USER', 'isPos': true},
      ],
    };

FakeServer _server({bool old = false, int stopped = 8}) {
  final shops = [
    _shop('0001', 'ركن الجوال'),
    _shop('0002', 'متجر النور', active: false),
    _shop('0003', 'موبايل الكرادة', active: false),
  ];
  return FakeServer(data: {
    '/api/pos-quota/network/summary': (_) => {
          'totalIssued': 10020, 'totalUsed': 9814, 'unused': 206, 'agents': 51, 'mainAgents': 2, 'subAgents': 49,
          if (!old) 'shops': {'working': 9814 - stopped, 'stopped': stopped, 'archived': 22, 'usedLately': 4412},
        },
    '/api/pos-quota/network': (_) => {
          'items': [
            {
              'entityId': 'a1', 'name': 'الانتشار', 'tier': 'AGENT1', 'total': 3522, 'used': 3510, 'available': 12,
              if (!old) 'shops': {'working': 3509, 'stopped': 1, 'archived': 0, 'usedLately': 1204},
            },
            {
              'entityId': 'a2', 'name': 'حازم', 'tier': 'AGENT2', 'parentName': 'الانتشار', 'total': 300, 'used': 297, 'available': 3,
              if (!old) 'shops': {'working': 290, 'stopped': 7, 'archived': 22, 'usedLately': 150},
            },
          ],
          'hasMore': false,
        },
    '/api/pos-quota': (_) => {'entityId': 'a1', 'tier': 'AGENT1', 'total': 3522, 'used': 3510, 'available': 12},
    '/api/pos-quota/children': (_) => [
          {'entityId': 'a1', 'available': 12, 'governorates': ['BAGHDAD']},
        ],
    '/api/pos-users/list/page': (p) => {
          'items': [
            for (final s in shops)
              if (p['stopped'] != true || s['active'] == false)
                if ('${(s['meta'] as Map)['name']}'.contains('${p['q'] ?? ''}') || '${(s['users'] as List).first['phone']}'.contains('${p['q'] ?? ''}')) s,
          ],
          'hasMore': false,
        },
  });
}

List<Map<String, dynamic>> _lists(FakeServer s) =>
    [for (final r in s.read) if (r.path == '/api/pos-users/list/page') r.params];

void main() {
  setUpAll(loadAppFonts);

  group("HQ's page", () {
    for (final (lang, working, stopped, archived, all, main, sub) in [
      ('en', 'Active', 'Stopped', 'Archived', '4,412 opened the app in the last 7 days',
          '3,509 Active · 1 Stopped · 1,204 opened the app in the last 7 days',
          '290 Active · 7 Stopped · 22 Archived · 150 opened the app in the last 7 days'),
      ('ar', 'فعّالة', 'موقوفة', 'مؤرشفة', '4,412 فتحت التطبيق خلال آخر 7 أيام',
          '3,509 فعّالة · 1 موقوفة · 1,204 فتحت التطبيق خلال آخر 7 أيام',
          '290 فعّالة · 7 موقوفة · 22 مؤرشفة · 150 فتحت التطبيق خلال آخر 7 أيام'),
    ]) {
      for (final width in [360.0, 1280.0]) {
        testWidgets('counts them for everybody and on each agent\'s line ($lang, ${width.round()} wide)', (tester) async {
          await open(tester, _server(), const PosAdminPage(), lang: lang, width: width);

          final card = byKey('shop-states');
          for (final text in [working, '9,806', stopped, '8', archived, '22', all]) {
            expect(find.descendant(of: card, matching: find.text(text)), findsOneWidget, reason: text);
          }
          expect(find.text(main), findsOneWidget);
          expect(find.text(sub), findsOneWidget);
          expect(tester.takeException(), isNull, reason: 'nothing runs over its edge');
        });
      }
    }

    testWidgets('without the counts from the server the page is as it was', (tester) async {
      await open(tester, _server(old: true), const PosAdminPage());
      expect(byKey('shop-states'), findsNothing);
      expect(find.textContaining('opened the app'), findsNothing);
      expect(find.textContaining('3,510 used'), findsOneWidget);
    });

    testWidgets('no stopped shop: nothing to show, so no button', (tester) async {
      await open(tester, _server(stopped: 0), const PosAdminPage());
      expect(byKey('shop-states'), findsOneWidget);
      expect(byKey('show-stopped'), findsNothing);
    });

    testWidgets('the stopped ones of every agent are listed in one tap, and one of them opens on its agent\'s page', (tester) async {
      final server = _server();
      await open(tester, server, const PosAdminPage());
      await tap(tester, byKey('show-stopped'));

      expect(_lists(server).single, {'entityId': 'me', 'page': 0, 'size': 30, 'tree': true, 'stopped': true});
      expect(find.text('متجر النور'), findsOneWidget);
      expect(find.text('موبايل الكرادة'), findsOneWidget);
      expect(find.text('ركن الجوال'), findsNothing, reason: 'that one works');

      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'النور');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(_lists(server).last, {'entityId': 'me', 'q': 'النور', 'page': 0, 'size': 30, 'tree': true, 'stopped': true});
      expect(find.text('موبايل الكرادة'), findsNothing);

      await tap(tester, find.text('متجر النور'));
      expect(_lists(server).last['q'], '07700000002', reason: "its agent's page, with this shop in front");
      expect(_lists(server).last.containsKey('stopped'), isFalse);
    });

    testWidgets('the finder itself: with the filter off an empty search shows nothing, on it shows the stopped ones', (tester) async {
      final server = _server();
      await open(tester, server, const PosAdminPage());
      await tap(tester, find.text('Find a shop (name, owner, phone)'));
      expect(_lists(server), isEmpty);

      await tap(tester, byKey('only-stopped'));
      expect(find.text('متجر النور'), findsOneWidget);
      await tap(tester, byKey('only-stopped'));
      expect(find.text('متجر النور'), findsNothing);
      expect(_lists(server), hasLength(1));
    });

    testWidgets('nobody is stopped: the finder says so', (tester) async {
      final server = FakeServer(data: {
        ..._server().data,
        '/api/pos-users/list/page': (_) => {'items': [], 'hasMore': false},
      });
      await open(tester, server, const PosAdminPage());
      await tap(tester, byKey('show-stopped'));
      expect(find.text('No stopped shops'), findsOneWidget);
    });
  });

  testWidgets("an agent's page shows only its stopped ones when asked, and all again", (tester) async {
    final server = _server();
    await open(tester, server, const PosAdminPage(targetEntityId: 'a1', targetName: 'الانتشار'));
    expect(find.text('ركن الجوال'), findsOneWidget);
    expect(_lists(server).last, {'entityId': 'a1', 'page': 0, 'size': 50});

    await tap(tester, byKey('only-stopped'));
    expect(_lists(server).last, {'entityId': 'a1', 'page': 0, 'size': 50, 'stopped': true});
    expect(find.text('ركن الجوال'), findsNothing);
    expect(find.text('متجر النور'), findsOneWidget);

    await tap(tester, byKey('only-stopped'));
    expect(_lists(server).last, {'entityId': 'a1', 'page': 0, 'size': 50});
    expect(find.text('ركن الجوال'), findsOneWidget);
  });

  group('the Excel', () {
    PosExportRow row(String status, [String used = '']) => PosExportRow.fromJson({'shopId': 's', 'status': status, 'lastUsedAt': used});

    test('says when a shop last used the app, in Baghdad\'s time, under its own heading', () {
      for (final ar in [true, false]) {
        final heads = posExportHeaders(ar: ar);
        final at = heads.indexOf(ar ? 'آخر استخدام للتطبيق' : 'Last use of the app');
        final cells = posExportCells(row('ACTIVE', '2026-12-31T20:30:00Z'), ar: ar);
        expect(cells, hasLength(heads.length));
        expect(cells[at], '2026-12-31 23:30');
        expect(posExportCells(row('ACTIVE'), ar: ar)[at], '');
        expect(cells.last, 's');
      }
    });

    test('says how many of its shops are in each state', () {
      final rows = [row('ACTIVE'), row('ACTIVE'), row('STOPPED'), row('ARCHIVED')];
      expect(posExportStates(rows, ar: false), 'Active: 2 · Stopped: 1 · Archived: 1');
      expect(posExportStates(rows, ar: true), 'فعّالة: 2 · موقوفة: 1 · مؤرشفة: 1');
    });
  });

  test('counts that are missing are not an error', () {
    expect(ShopCounts.of(null), isNull);
    expect(ShopCounts.of({'working': 3})!.stopped, 0);
  });
}
