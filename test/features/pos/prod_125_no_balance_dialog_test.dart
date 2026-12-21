import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/features/pos/presentation/pos_no_balance_dialog.dart';

/// PROD-125 (owner, 19 Dec): a card the shop's balance does not cover is no longer drawn grey with its sell buttons
/// off — shop owners read that as «out of stock». It looks like every other card and opens as usual; pressing «بيع»
/// is answered by a box that says the balance is not enough, with the two numbers, and that the card IS in stock.
void main() {
  Future<void> pump(WidgetTester tester, {required String lang, num? balance}) async {
    await tester.pumpWidget(MaterialApp(
      locale: Locale(lang),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () => showPosNoBalanceDialog(context, price: 5155, balance: balance),
              child: const Text('sell'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('sell'));
    await tester.pumpAndSettle();
  }

  group('the «رصيدك لا يكفي» box', () {
    testWidgets('Arabic: the title, the card price, the balance, and that the card is in stock', (tester) async {
      await pump(tester, lang: 'ar', balance: 1200);
      expect(find.byKey(const ValueKey('pos-no-balance-dialog')), findsOneWidget);
      expect(find.text('رصيدك لا يكفي'), findsOneWidget);
      expect(find.text('سعر البطاقة'), findsOneWidget);
      expect(find.textContaining('5,155'), findsOneWidget);
      expect(find.text('رصيدك'), findsOneWidget);
      expect(find.textContaining('1,200'), findsOneWidget);
      expect(find.textContaining('البطاقة متوفرة'), findsOneWidget);
      expect(find.textContaining('اطلب رصيداً من وكيلك'), findsOneWidget);
    });

    testWidgets('the balance could not be read: its line is left out, the rest stays', (tester) async {
      await pump(tester, lang: 'ar');
      expect(find.text('رصيدك لا يكفي'), findsOneWidget);
      expect(find.text('رصيدك'), findsNothing);
      expect(find.textContaining('5,155'), findsOneWidget);
    });

    testWidgets('«فهمت» closes it and nothing else happens', (tester) async {
      await pump(tester, lang: 'ar', balance: 0);
      await tester.tap(find.text('فهمت'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pos-no-balance-dialog')), findsNothing);
      expect(find.text('sell'), findsOneWidget);
    });

    testWidgets('English', (tester) async {
      await pump(tester, lang: 'en', balance: 1200);
      expect(find.text('Your balance is not enough'), findsOneWidget);
      expect(find.text('Card price'), findsOneWidget);
      expect(find.text('Your balance'), findsOneWidget);
      expect(find.textContaining('in stock'), findsOneWidget);
    });
  });

  // The sale sheet is a private widget fed by the API and the session; like one_tap_sale_test.dart, the wiring is
  // guarded at the source.
  group('the card and its sale sheet', () {
    final src = File('lib/features/pos/presentation/pos_home_page.dart').readAsStringSync();

    test('the card tile carries no warning and is never washed out for a low balance', () {
      final tile = src.substring(src.indexOf('class _SkuCard'), src.indexOf('Widget _artFallback'));
      expect(tile, isNot(contains('notice:')));
      expect(tile, contains('onTap: onTap,'));
    });

    test('the sell buttons stay on; the sheet shows no «no balance» line up front', () {
      expect(src, isNot(contains("key: const ValueKey('pos-no-balance')")));
      expect(src, isNot(contains('_revealing || _noBalance')));
      // Off only while a sale or the balance check runs — or, for a card bought for a named subscriber («الرابعة»),
      // until he is found. Never for «no balance».
      expect(src, contains('onPressed: (_revealing || _checkingBalance || _needsSubscriber)\n                      ? null\n                      : () => _startSale(copy: _saleError != null && _copyMode),'));
      expect(src, contains('onPressed: (_revealing || _checkingBalance || _needsSubscriber) ? null : () => _startSale(copy: true),'));
      expect(src, contains('bool get _needsSubscriber => widget.sku.subscriberRequired && _subscriber == null;'));
    });

    test('pressing «بيع» asks the server once more, then shows the box and sells nothing', () {
      final start = src.indexOf('Future<void> _startSale({required bool copy}) async {');
      final body = src.substring(start, src.indexOf('\n  Future<void> ', start + 10));
      final ask = body.indexOf('await _balanceNow()');
      final box = body.indexOf('await showPosNoBalanceDialog(context');
      final sale = body.indexOf('await _reveal()');
      expect(ask, isNonNegative);
      expect(box, greaterThan(ask), reason: 'the box comes after the fresh answer');
      expect(body.substring(box, sale), contains('return;'), reason: 'nothing is sold after the box');
      expect(sale, greaterThan(box));
      // Balance that arrived after the card list was loaded lets the sale through.
      expect(src, contains('bool get _noBalance => widget.sku.affordable <= 0 && !_covered;'));
      expect(src, contains('_covered = q.maxAllowed >= 1;'));
    });
  });
}
