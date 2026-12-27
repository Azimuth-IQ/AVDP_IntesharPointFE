import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/system_activity/presentation/system_activity_page.dart';

import 'rabiaa_kit.dart';

/// PROD-133: HQ's home page has the balance at Al-Rabiaa on a tile, as the client's old system does («رصيد الرابعة»),
/// and lists what is wrong there. Each line leads to the page where it is settled.
const _wallet = {
  'typed': false, 'typedLeft': 0.0,
  'walletType': 'limited', 'walletBalance': 88694750.0, 'walletReadAt': '2026-12-25T18:00:00Z', 'walletUnreadable': false,
  'worth': 88694750.0, 'withAgents': 0.0, 'canGive': 88694750.0,
};

/// HQ goes by the amount it types; the account at Al-Rabiaa has no wallet, as on production.
Map<String, dynamic> _typed(double left) =>
    {'typed': true, 'typedLeft': left, 'walletType': null, 'walletUnreadable': false, 'worth': left, 'withAgents': 0.0, 'canGive': left};

Map<String, dynamic> _status([Map<String, dynamic> more = const {}]) => {
      'enabled': true, 'mode': 'live', 'keySet': true, 'connected': true, 'amount': _wallet,
      'orders': const <String, int>{}, ...more,
    };

FakeServer _server(Object? Function() status) => FakeServer(data: {
      Endpoints.adminOverview: (_) => {
            'entities': {'total': 7}, 'users': {'total': 3}, 'transactions': {'total': 9},
            'activity': {'windowHours': 24, 'events': 10, 'errors': 0, 'warnings': 0},
          },
      Endpoints.pricingUnpricedAgents: (_) => const [],
      Endpoints.supplierStatus: (_) => status(),
    });

/// The page keeps a live mark moving, so it never «settles»: the clock is stepped instead.
Future<void> _home(WidgetTester tester, FakeServer server,
    {String lang = 'en', double width = 1200, FakeSession Function()? session}) async {
  await open(tester, server, const SystemActivityPage(), lang: lang, width: width, session: session, settle: false);
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _press(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(loadAppFonts);

  testWidgets('the balance at Al-Rabiaa is a tile, and it opens Al-Rabiaa\'s page', (tester) async {
    await _home(tester, _server(_status));
    expect(find.text('Al-Rabiaa'), findsOneWidget);
    expect(find.text('88,694,750'), findsOneWidget);
    expect(find.text('Everything is running clean'), findsOneWidget);
    await _press(tester, 'Al-Rabiaa');
    expect(find.text('at /hq/nojoom'), findsOneWidget);
  });

  testWidgets('its name is not cut in either language', (tester) async {
    for (final (lang, words) in [('en', ['Al-Rabiaa', 'balance now']), ('ar', ['رصيد الرابعة', 'الآن'])]) {
      await _home(tester, _server(_status), lang: lang, width: 1280);
      for (final w in words) {
        final p = tester.renderObject<RenderParagraph>(find.descendant(of: find.text(w), matching: find.byType(RichText)));
        expect(p.didExceedMaxLines, isFalse, reason: '«$w» in $lang');
      }
    }
  });

  testWidgets('in Arabic it has the name the client knows, and a phone holds the whole figure', (tester) async {
    await _home(tester, _server(_status), lang: 'ar', width: 360);
    expect(find.text('رصيد الرابعة'), findsOneWidget);
    expect(find.text('88,694,750'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the tile says when the figure is not what it seems', (tester) async {
    Future<List<String>> tile(Map<String, dynamic> status) async {
      await _home(tester, _server(() => status));
      return texts(tester, find.ancestor(of: find.text('Al-Rabiaa'), matching: find.byType(InkWell)).first);
    }

    expect(await tile(_status()), containsAll(['88,694,750', 'balance now']));
    expect(await tile(_status({'connected': false})), containsAll(['88,694,750', 'Disconnected']));
    expect(await tile(_status({'amount': {..._wallet, 'walletUnreadable': true}})), containsAll(['—', 'Not answering']));
    expect(await tile(_status({'amount': {..._wallet, 'walletType': null, 'walletUnreadable': true, 'worth': 0.0}})),
        containsAll(['—', 'No amount given']));
  });

  testWidgets('with no wallet at Al-Rabiaa the tile is the amount HQ typed', (tester) async {
    await _home(tester, _server(() => _status({'amount': _typed(9979000)})));
    expect(find.text('9,979,000'), findsOneWidget);
    expect(find.text('Everything is running clean'), findsOneWidget);
  });

  group('what is wrong there', () {
    final cases = <String, (Map<String, dynamic>, String, String)>{
      'no answer': (
        {'downSince': '2026-12-25T18:00:00Z', 'amount': {..._wallet, 'walletUnreadable': true}},
        'Al-Rabiaa has not answered since', '/hq/nojoom'),
      'a charge without a code': ({'orders': {'NEEDS_REVIEW': 2}}, '2 Al-Rabiaa sales need you', '/hq/nojoom'),
      'an empty wallet': (
        {'walletLow': true, 'amount': {..._wallet, 'walletBalance': 0.0, 'worth': 0.0}},
        'The wallet for Al-Rabiaa\'s cards is empty', '/hq/nojoom'),
      'no amount typed yet': ({'amount': _typed(0)}, 'The wallet for Al-Rabiaa\'s cards is empty', '/hq/nojoom'),
      'a low wallet': ({'walletLow': true}, 'The wallet for Al-Rabiaa\'s cards is low: 88,694,750 IQD', '/hq/nojoom'),
      'a low amount of HQ\'s own': (
        {'walletLow': true, 'amount': {..._typed(23000), 'walletType': 'limited', 'walletBalance': 500000.0}},
        'The wallet for Al-Rabiaa\'s cards is low: 23,000 IQD', '/hq/nojoom'),
      'a wallet that no longer says how much is left': (
        {'amount': {..._wallet, 'walletType': null, 'walletUnreadable': true, 'worth': 0.0}},
        'Al-Rabiaa no longer gives our wallet\'s amount', '/hq/nojoom'),
      'a price that loses money': ({'losses': 1}, '1 Al-Rabiaa price loses money', '/hq/nojoom?tab=prices'),
    };
    cases.forEach((name, c) {
      testWidgets('$name is on the list and leads to where it is settled', (tester) async {
        await _home(tester, _server(() => _status(c.$1)));
        expect(find.text('Everything is running clean'), findsNothing);
        final line = find.textContaining(c.$2);
        expect(line, findsOneWidget);
        await _press(tester, tester.widget<Text>(line).data!);
        expect(find.text('at ${c.$3}'), findsOneWidget);
      });
    });

    testWidgets('no answer does not mean the shops lost the cards: their sales are refused', (tester) async {
      await _home(tester, _server(() => _status({'downSince': '2026-12-25T18:00:00Z'})));
      expect(find.text('Sales of these cards are refused, and nothing is charged.'), findsOneWidget);
      expect(find.textContaining('do not see these cards'), findsNothing);
    });

    testWidgets('an empty wallet is said once, not also as a low one', (tester) async {
      await _home(tester, _server(() => _status({'walletLow': true, 'amount': {..._wallet, 'walletBalance': 0.0, 'worth': 0.0}})));
      expect(find.textContaining('is low'), findsNothing);
    });

    testWidgets('HQ disconnected it itself: no alarm about an answer nobody asked for, or an empty wallet', (tester) async {
      await _home(tester, _server(() => _status({'connected': false, 'downSince': '2026-12-25T18:00:00Z', 'amount': _typed(0)})));
      expect(find.textContaining('has not answered'), findsNothing);
      expect(find.textContaining('is empty'), findsNothing);
    });
  });

  testWidgets('the page does not wait for Al-Rabiaa, and an error there changes nothing else', (tester) async {
    await _home(tester, _server(() => throw const ApiException('SUPPLIER_OFF — supplier cards are switched off', 503)));
    expect(find.text('Everything is running clean'), findsOneWidget);
    expect(find.text('Al-Rabiaa'), findsNothing);
  });

  testWidgets('Asiacell\'s top-ups have a tile and lines of their own beside Al-Rabiaa\'s, and one failing hides only itself', (tester) async {
    final masal = Supplier.asiacell.at(Endpoints.supplierStatus);
    FakeServer both({bool rabiaaFails = false}) {
      final server = _server(() => rabiaaFails ? throw const ApiException('SUPPLIER_OFF', 503) : _status({'orders': {'NEEDS_REVIEW': 2}}));
      return FakeServer(data: {
        ...server.data,
        masal: (_) => _status({'amount': {..._wallet, 'worth': 997500.0}, 'orders': {'LATE': 1}, 'losses': 2}),
      });
    }

    FakeSession session() => FakeSession(topUps: true);
    await _home(tester, both(), session: session);
    expect(find.text('Al-Rabiaa'), findsOneWidget);
    expect(find.text('88,694,750'), findsOneWidget);
    expect(find.text('Asiacell top-up'), findsOneWidget);
    expect(find.text('997,500'), findsOneWidget);
    expect(find.text('2 Al-Rabiaa sales need you'), findsOneWidget);
    expect(find.text('2 Asiacell top-up prices lose money'), findsOneWidget);
    await _press(tester, '1 Asiacell top-up needs you');
    expect(find.text('at /hq/asiacell'), findsOneWidget);

    await _home(tester, both(rabiaaFails: true), session: session, lang: 'ar');
    expect(find.text('رصيد الرابعة'), findsNothing);
    expect(find.text('تعبئة آسياسيل'), findsOneWidget);
    expect(find.text('عمليات تعبئة آسياسيل تحتاج قرارك: 1'), findsOneWidget);
    await _press(tester, 'أسعار خاسرة على تعبئة آسياسيل: 2');
    expect(find.text('at /hq/asiacell?tab=prices'), findsOneWidget);
  });

  testWidgets('where Al-Rabiaa\'s cards are switched off, nothing is asked and nothing is shown', (tester) async {
    final server = _server(_status);
    await _home(tester, server, session: () => FakeSession(on: false));
    expect(find.text('Al-Rabiaa'), findsNothing);
    expect(server.read.map((r) => r.path), isNot(contains(Endpoints.supplierStatus)));
  });
}
