import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';

import 'reports_kit.dart';

/// PROD-127 (the client, 18 Dec): HQ holds no cards, so «المخزون» opened on «لا توجد بيانات»; and after an update of the
/// numbers the page went back to the start. It opens on the first main agent that holds cards, and «تحديث» stays in
/// view, reads the numbers again and moves nothing.
void main() {
  Map<String, dynamic> sku(String name, int available) =>
      {'sku': name, 'name': name, 'total': available, 'available': available, 'governorates': []};

  /// HQ holds nothing, «تجريبي» holds nothing, «الانتشار» holds 40 kinds of card.
  ReportsServer server({int Function()? count, List<String> holders = const ['a2']}) => ReportsServer((path, q) {
        if (path == Endpoints.productSummaryByEntity) {
          return [
            if (holders.contains(q['entityId'])) for (var i = 10; i < 50; i++) sku('Card_$i', i == 10 ? (count?.call() ?? 7) : 7),
          ];
        }
        if (path == Endpoints.reportsPrices) return {'inventoryWorth': 0, 'rows': []};
        if (path == Endpoints.reportsBalances || path == Endpoints.reportsTransfers) return pageOf([]);
        if (path == Endpoints.entitySummary) {
          return pageOf(q['type'] == 'AGENT1'
              ? [
                  {'id': 'a1', 'name': 'تجريبي', 'type': 'AGENT1'},
                  {'id': 'a2', 'name': 'الانتشار', 'type': 'AGENT1'},
                ]
              : []);
        }
        return [];
      });

  Future<ReportsServer> hq(WidgetTester tester, ReportsServer s, {Size size = const Size(1400, 1000)}) async {
    await openReports(tester, s, type: EntityType.INTESHAR, name: 'Inteshar Point', size: size);
    return s;
  }

  Iterable<Map<String, dynamic>> stockCalls(ReportsServer s) =>
      s.asked(Endpoints.productSummaryByEntity);

  testWidgets('HQ: the money reports open on HQ, the stock on the first main agent that holds cards', (tester) async {
    final s = await hq(tester, server());
    expect(accountShown(tester), 'me');
    expect(stockCalls(s), isEmpty, reason: 'nobody opened the stock yet');

    await openTab(tester, 'Stock', 'Stock');
    expect(accountShown(tester), 'a2', reason: '«الانتشار», and the list says so');
    expect(find.text('Card_10'), findsWidgets);
    expect(stockCalls(s).length, 3, reason: 'HQ, «تجريبي», «الانتشار»; its answer is the one shown');

    await openTab(tester, 'Stock', 'Detailed');
    expect(s.asked(Endpoints.reportsPrices).last['entityId'], 'a2');
    expect(stockCalls(s).length, 3, reason: 'looked for once');

    await openTab(tester, 'Stock', 'Prices');
    expect(accountShown(tester), 'me', reason: 'the prices stay with HQ');
  });

  testWidgets('HQ: an account that somebody picks counts for every report, HQ itself too', (tester) async {
    final s = await hq(tester, server());
    await openTab(tester, 'Stock', 'Stock');
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Me').last);
    await tester.pumpAndSettle();
    expect(accountShown(tester), 'me');
    expect(stockCalls(s).last['entityId'], 'me');
    expect(find.text('Card_10'), findsNothing);
  });

  testWidgets('nobody holds a card: HQ stays, and the report says that it is empty', (tester) async {
    await hq(tester, server(holders: const []));
    await openTab(tester, 'Stock', 'Stock');
    expect(accountShown(tester), 'me');
    expect(tester.takeException(), isNull);
  });

  testWidgets('«Refresh» reads the numbers again: the account, the place on the page and the old numbers stay', (tester) async {
    var n = 7;
    final s = await hq(tester, server(count: () => n), size: const Size(1400, 700));
    await openTab(tester, 'Stock', 'Stock');
    final list = find.byType(Scrollable).last;
    await tester.drag(list, const Offset(0, -400));
    await tester.pumpAndSettle();
    double place() => tester.state<ScrollableState>(list).position.pixels;
    final before = place();
    expect(before, greaterThan(100));
    final button = find.byKey(const Key('reports-refresh'));
    expect(tester.getRect(button).top, lessThan(200), reason: 'still in view after scrolling');

    n = 8;
    s.hold = Completer<void>();
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 50));
    expect(place(), before);
    expect(find.textContaining('Card_'), findsWidgets, reason: 'the old numbers stay while it reads');
    s.hold!.complete();
    s.hold = null;
    await tester.pumpAndSettle();
    expect(place(), before, reason: 'the page did not go back to its start');
    expect(accountShown(tester), 'a2');
    expect(stockCalls(s).last['entityId'], 'a2');

    await tester.drag(list, const Offset(0, 2000));
    await tester.pumpAndSettle();
    expect(find.textContaining('8'), findsWidgets, reason: 'the new count');
  });

  testWidgets('«Refresh» without a connection: the old numbers stay and it says so', (tester) async {
    final s = await hq(tester, server());
    await openTab(tester, 'Stock', 'Stock');
    final good = s.answer;
    s.answer = (path, q) => path == Endpoints.productSummaryByEntity
        ? const ApiException('down', 503)
        : good(path, q);
    await tester.tap(find.byKey(const Key('reports-refresh')));
    await tester.pumpAndSettle();
    expect(find.text('Card_10'), findsWidgets);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('a phone has the button as a picture, in view, in both languages', (tester) async {
    for (final lang in ['ar', 'en']) {
      await openReports(tester, server(), type: EntityType.INTESHAR, name: 'Inteshar Point', size: const Size(360, 780), lang: lang);
      final r = tester.getRect(find.byKey(const Key('reports-refresh')));
      expect(r.left >= 0 && r.right <= 360, isTrue, reason: '$r');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });
}
