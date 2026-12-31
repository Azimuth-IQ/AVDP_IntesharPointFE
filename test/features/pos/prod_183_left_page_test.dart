import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/pos/application/pos_pin_controller.dart';
import 'package:inteshar/features/pos/presentation/pos_home_page.dart';

import '../suppliers/rabiaa_kit.dart';

/// PROD-183 (Sunmi V2, 30 Dec 11:32): pulled down to refresh, the PIN page came, the answer then wanted to draw on a page
/// that was gone: «Null check operator used on a null value».
class _SlowAccount extends FakeServer {
  _SlowAccount({super.data});
  Completer<void>? hold;

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    if (path == Endpoints.entityMe) await hold?.future;
    return super.get(path, params: params);
  }
}

void main() {
  testWidgets('the shop\'s page, left while it refreshes, does not crash', (tester) async {
    final server = _SlowAccount(data: {
      Endpoints.productSellable: (_) => [
            {'sku': 'Z5', 'name': 'Zain 5000', 'price': 5000.0, 'available': 9, 'affordable': 3, 'companyName': 'Zain'},
          ],
      Endpoints.balance: (_) => {'entityId': 'me', 'tier': 'WALLET', 'available': 32000},
    });
    await open(tester, server, const PosHomePage(), height: 1400, session: () => FakeSession(type: 'STORE'),
        overrides: [posUnlockedProvider.overrideWith((_) => true)]);
    expect(find.text('Zain'), findsOneWidget);

    server.hold = Completer<void>();
    unawaited(tester.state<RefreshIndicatorState>(find.byType(RefreshIndicator)).show());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    GoRouter.of(tester.element(find.byType(PosHomePage))).go('/pos/pin-lock');
    await tester.pumpAndSettle();
    expect(find.text('at /pos/pin-lock'), findsOneWidget);

    server.hold!.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  test('both reloads ask whether their page is still there', () {
    for (final (file, head) in [
      ('pos_home_page.dart', 'Future<void> _load() async {'),
      ('pos_sales_panel.dart', 'Future<void> _load({bool jumpToReceipt = false}) async {'),
    ]) {
      final src = File('lib/features/pos/presentation/$file').readAsStringSync();
      expect(src.substring(src.indexOf(head) + head.length).trimLeft(), startsWith('if (!mounted) return;'), reason: file);
    }
  });
}
