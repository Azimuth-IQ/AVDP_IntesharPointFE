import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/reports/domain/report_rows.dart';

import 'reports_kit.dart';

/// PROD-198 (the client, 31 Dec): «التقارير التاريخ - ديفلت تاريخ اليوم», «التقارير الكروت المباعة - تحديد لفئة او شركة
/// معينة», «التقارير الأموال - إضافة الرصيد المستلم بالنسبة للوكيل الفرعي».
void main() {
  Map<String, dynamic> sale(String shop, String company, String card, int count) => {
        'storeId': shop, 'storeName': 'متجر $shop', 'companyName': company, 'category': card, 'sku': card,
        'governorate': 'BAGHDAD', 'mainAgentName': 'الانتشار', 'count': count,
      };

  ReportsServer server() => ReportsServer((path, q) {
        if (path == Endpoints.reportsSales) {
          return q['to'] == day(1) || q['from'] != day()
              ? [sale('p1', 'ASIACELL', 'Asiacell_5,000', 600), sale('p9', 'ZAIN', 'Zain_5,000', 77)]
              : [
                  sale('p1', 'ASIACELL', 'Asiacell_5,000', 20),
                  sale('p1', 'ASIACELL', 'Asiacell_10,000', 30),
                  sale('p2', 'ASIACELL', 'Asiacell_5,000', 40),
                  sale('p3', 'ZAIN', 'Zain_5,000', 500),
                ];
        }
        if (path == Endpoints.reportsTransfers) {
          return pageOf([
            {'id': 'g1', 'date': day(), 'time': '10:00', 'sourceId': 'main', 'sourceName': 'الانتشار', 'destId': 'me', 'destName': 'حازم', 'amount': 1000000, 'balanceAfter': 1000000},
            {'id': 'g2', 'date': day(), 'time': '11:00', 'sourceId': 'me', 'sourceName': 'حازم', 'destId': 'p1', 'destName': 'متجر 1', 'amount': 250000, 'balanceAfter': 250000},
            {'id': 'g3', 'date': day(), 'time': '12:00', 'sourceId': 'me', 'sourceName': 'حازم', 'destId': 'p2', 'destName': 'متجر 2', 'amount': 150000, 'balanceAfter': 150000},
          ]);
        }
        if (path == Endpoints.reportsBalances) {
          final agents = '${q['type']}'.contains('AGENT2');
          return pageOf(agents
              ? [
                  {'entityId': 'm', 'name': 'الانتشار', 'tier': 'AGENT1', 'available': 9000000, 'grantsOut': 5000000, 'ordersSpent': 0, 'storeCount': 5},
                  {'entityId': 's', 'name': 'حازم', 'tier': 'AGENT2', 'available': 600000, 'grantsOut': 400000, 'ordersSpent': 0, 'storeCount': 2},
                ]
              : [
                  {'entityId': 'p1', 'name': 'متجر 1', 'tier': 'STORE', 'available': 200000, 'grantsOut': 0, 'ordersSpent': 50000},
                ]);
        }
        if (path == Endpoints.entityChildren || path == Endpoints.entitySearch) return pageOf([]);
        return [];
      });

  Future<void> choose(WidgetTester tester, int list, String value) async {
    await tester.tap(find.byType(DropdownButtonFormField<String?>).at(list));
    await tester.pumpAndSettle();
    await tester.tap(find.text(value).last);
    await tester.pumpAndSettle();
  }

  testWidgets('the dated reports open on today; the other periods are one press away', (tester) async {
    final s = server();
    await openReports(tester, s);
    await openTab(tester, 'Activity', 'Sold cards');
    expect(s.asked(Endpoints.reportsSales).first, containsPair('from', day()));
    expect(s.asked(Endpoints.reportsSales).first, containsPair('to', day()));
    expect(find.text('590'), findsOneWidget, reason: "today's cards");
    // Today is still running: no «less than yesterday», the whole of yesterday instead.
    expect(find.text('Yesterday, the whole day: 677'), findsOneWidget);
    expect(find.textContaining('less'), findsNothing);

    for (final (chip, from, to) in [('Yesterday', day(1), day(1)), ('7 days', day(6), day()), ('30 days', day(29), day()), ('Today', day(), day())]) {
      s.calls.clear();
      await tester.tap(find.widgetWithText(ChoiceChip, chip));
      await tester.pumpAndSettle();
      expect(s.asked(Endpoints.reportsSales).first, containsPair('from', from), reason: chip);
      expect(s.asked(Endpoints.reportsSales).first, containsPair('to', to), reason: chip);
    }

    s.calls.clear();
    await openTab(tester, 'Money', 'Transfers');
    expect(s.asked(Endpoints.reportsTransfers).first, containsPair('from', day()));
    await openTab(tester, 'Activity', 'Uploaded');
    expect(s.asked(Endpoints.reportsUploadBatches).first, containsPair('from', day()));
  });

  testWidgets('the two lists are there with the first press, and stay when the period changes', (tester) async {
    await openReports(tester, server());
    await tester.tap(find.text('Activity').first); // «Sold cards» is what it opens on: no second press
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButtonFormField<String?>), findsNWidgets(2));
    await choose(tester, 0, 'ZAIN');
    expect(find.text('500'), findsWidgets);
    await tester.tap(find.widgetWithText(ChoiceChip, '30 days'));
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButtonFormField<String?>), findsNWidgets(2));
    expect(find.text('77'), findsWidgets, reason: 'the chosen company stays');
  });

  testWidgets('sold cards of one company, then of one card: shops and total follow, on both reports', (tester) async {
    final s = server();
    await openReports(tester, s);
    await openTab(tester, 'Activity', 'Sold cards');
    final asked = s.asked(Endpoints.reportsSales).length;

    await choose(tester, 0, 'ASIACELL');
    expect(find.text('90'), findsOneWidget, reason: '20 + 30 + 40');
    expect(find.text('2'), findsOneWidget, reason: 'two shops');
    expect(find.textContaining('Zain_5,000'), findsNothing);
    expect(find.text('Yesterday, the whole day: 600'), findsOneWidget, reason: 'yesterday of the same company');
    expect(find.textContaining('Export follows: ${day()} · ASIACELL'), findsOneWidget);

    await choose(tester, 1, 'Asiacell_5,000');
    expect(find.text('60'), findsOneWidget, reason: '20 + 40');
    await openTab(tester, 'Activity', 'Total sold');
    expect(find.text('60'), findsWidgets, reason: 'the choice goes along');
    expect(s.asked(Endpoints.reportsSales).length, asked, reason: 'narrowed on the page, nothing is asked again');

    // Another company forgets the card of the one before.
    await choose(tester, 0, 'ZAIN');
    expect(find.text('500'), findsWidgets);
    await tester.tap(find.byType(DropdownButtonFormField<String?>).at(1));
    await tester.pumpAndSettle();
    expect(find.text('Asiacell_5,000'), findsNothing, reason: "only the chosen company's cards");
  });

  testWidgets('a sub-agent reads what it received and what it gave on', (tester) async {
    await openReports(tester, server(), type: EntityType.AGENT2, name: 'حازم', lang: 'ar');
    await openTab(tester, 'الأموال', 'التحويلات');
    final line = find.textContaining('حازم: استلم');
    expect(line, findsOneWidget);
    final said = tester.widget<Text>(line).data!;
    expect(said, contains('1,000,000'));
    expect(said, contains('400,000'));
  });

  testWidgets('the balances name what was received; a main agent has no such figure', (tester) async {
    final s = server();
    await openReports(tester, s, type: EntityType.INTESHAR, name: 'Inteshar Point');
    expect(find.text('Received'), findsWidgets);
    expect(find.textContaining('250,000'), findsWidgets, reason: 'the shop: 200,000 left + 50,000 spent');

    await openTab(tester, 'Money', 'Agent balances');
    expect(s.asked(Endpoints.reportsBalances).last['type'], 'AGENT1,AGENT2', reason: 'the shops are not asked for');
    expect(find.textContaining('1,000,000'), findsWidgets, reason: 'the sub-agent: 600,000 left + 400,000 given on');
    expect(find.textContaining('14,000,000'), findsNothing, reason: "a main agent's balance is the value of its stock");
    expect(find.text('—'), findsWidgets);
  });

  testWidgets('PROD-191: a retired shop that still holds balance is marked', (tester) async {
    final s = ReportsServer((path, q) => path == Endpoints.reportsBalances
        ? pageOf([
            {'entityId': 'p1', 'name': 'شكيب1', 'tier': 'STORE', 'available': 75000, 'archived': true},
            {'entityId': 'p2', 'name': 'شكيب1', 'tier': 'STORE', 'available': 0},
          ])
        : null);
    await openReports(tester, s, type: EntityType.INTESHAR, name: 'Inteshar Point', lang: 'ar');
    expect(find.text('شكيب1 · مؤرشفة'), findsOneWidget);
    expect(find.text('شكيب1'), findsOneWidget);
  });

  test('received = left + spent + given on', () {
    num? got(String tier) =>
        BalanceRosterRow(tier: tier, available: 60, ordersSpent: 30, grantsOut: 10).received;
    expect(got('AGENT2'), 100);
    expect(got('STORE'), 100);
    expect(got('AGENT1'), isNull);
    expect(got('INTESHAR'), isNull);
  });

  testWidgets('a phone: the periods, the lists and the button fit, in both languages', (tester) async {
    for (final (lang, activity, sold) in [('ar', 'الحركة', 'الكروت المباعة'), ('en', 'Activity', 'Sold cards')]) {
      await openReports(tester, server(), lang: lang, size: const Size(360, 780));
      await openTab(tester, activity, sold);
      expect(tester.takeException(), isNull, reason: lang);
      expect(find.text('590'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });
}
