import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_exception.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/utils/formatters.dart';
import 'package:inteshar/features/notifications/presentation/shop_bell_page.dart';
import 'package:inteshar/features/pos/application/pos_pin_controller.dart';
import 'package:inteshar/features/pos/presentation/pos_app_bar_title.dart';
import 'package:inteshar/features/pos/presentation/pos_home_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../suppliers/rabiaa_kit.dart';

/// PROD-208 (the client, 31 Dec): «إضافة جرس اعلى التطبيق للاشعارات - ارسال اشعارات الإدارة واشعارات الرصيد المحول يحتوي
/// وقت وتاريخ»: a bell at the top of the shop's app with HQ's notices and the balance that came in, with date and time.
const _in = {
  'id': 'g2', 'kind': 'BALANCE', 'at': '2027-01-01T03:15:08Z', 'read': false, 'amount': 250000.0, 'from': 'وكيل الكرادة',
};
const _notice = {
  'id': 'n1', 'kind': 'NOTICE', 'at': '2026-12-31T21:30:00.500Z', 'read': false,
  'title': 'عطلة رأس السنة', 'body': 'السطر الأول\nالسطر الثاني\nالسطر الثالث\nالدوام يبدأ غداً الساعة العاشرة',
};
const _out = {'id': 'g1', 'kind': 'BALANCE', 'at': '2026-12-31T10:00:00Z', 'read': true, 'amount': -5000.0, 'from': 'Inteshar Point'};
const _alert = {'id': 'a1', 'kind': 'ALERT', 'at': '2026-12-30T10:00:00Z', 'read': true, 'title': 'صيانة', 'body': 'يتوقف النظام الليلة'};

Map<String, dynamic> _page(List<Map<String, dynamic>> items, {int page = 0, bool more = false}) =>
    {'items': items, 'page': page, 'size': 30, 'hasMore': more};

void main() {
  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  FakeServer bell(List<Map<String, dynamic>> items, {Object? Function(Map<String, dynamic>)? seen}) => FakeServer(
        data: {Endpoints.notificationsBell: (_) => _page(items)},
        answer: {Endpoints.notificationsSeen: seen ?? (_) => 0},
      );

  group('the page behind the bell', () {
    testWidgets('each line says what it is, how much, from whom, with date and time in Baghdad', (tester) async {
      await open(tester, bell([_in, _notice, _out, _alert]), const ShopBellPage(), height: 1200);
      expect(texts(tester, byKey('bell-g2')), ['Balance received', Formatters.iqd(250000, languageCode: 'en'), 'From وكيل الكرادة', '2027-01-01 06:15']);
      expect(texts(tester, byKey('bell-n1')), ['عطلة رأس السنة', _notice['body'], '2027-01-01 00:30']);
      expect(texts(tester, byKey('bell-g1')), ['Balance taken back', Formatters.iqd(5000, languageCode: 'en'), '2026-12-31 13:00']);
      expect(texts(tester, byKey('bell-a1')), ['صيانة', 'يتوقف النظام الليلة', '2026-12-30 13:00']);
    });

    testWidgets('in Arabic', (tester) async {
      await open(tester, bell([_in, _out]), const ShopBellPage(), lang: 'ar', height: 1200);
      expect(find.text('الإشعارات'), findsOneWidget);
      expect(texts(tester, byKey('bell-g2')), ['وصلك رصيد', Formatters.iqd(250000, languageCode: 'ar'), 'من وكيل الكرادة', '2027-01-01 06:15']);
      expect(texts(tester, byKey('bell-g1')).first, 'استُرجع رصيد منك');
    });

    testWidgets('only the new lines carry the mark, and it stays while the page is open', (tester) async {
      await open(tester, bell([_in, _notice, _out]), const ShopBellPage(), height: 1200);
      expect(byKey('bell-new-g2'), findsOneWidget);
      expect(byKey('bell-new-n1'), findsOneWidget);
      expect(byKey('bell-new-g1'), findsNothing);
    });

    testWidgets('opening it says "seen" up to the newest line on the screen, and hands the rest back', (tester) async {
      int? left;
      final server = bell([_in, _notice], seen: (_) => 1); // one more came in while the list was on its way
      await open(tester, server, ShopBellPage(onSeen: (n) => left = n), height: 1200);
      expect(server.posted.single.path, Endpoints.notificationsSeen);
      expect(server.queries.single, {'until': '2027-01-01T03:15:08.000Z'});
      expect(left, 1);
    });

    testWidgets('nothing new: nothing is sent, and the bell loses its number', (tester) async {
      int? left;
      final server = bell([_out]);
      await open(tester, server, ShopBellPage(onSeen: (n) => left = n), height: 1200);
      expect(server.posted, isEmpty);
      expect(left, 0);
    });

    testWidgets('"seen" did not reach the server: the list stands, the number stays for the next visit', (tester) async {
      int? left;
      final server = bell([_in], seen: (_) => throw const ApiException('No connection'));
      await open(tester, server, ShopBellPage(onSeen: (n) => left = n), height: 1200);
      expect(byKey('bell-g2'), findsOneWidget);
      expect(left, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a notice opens with its whole text; balance has nothing more to say', (tester) async {
      await open(tester, bell([_in, _notice]), const ShopBellPage(), height: 1200);
      await tap(tester, byKey('bell-g2'));
      expect(find.byType(BottomSheet), findsNothing);
      await tap(tester, byKey('bell-n1'));
      final sheet = find.byType(BottomSheet);
      expect(find.descendant(of: sheet, matching: find.textContaining('الدوام يبدأ غداً')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('2027-01-01 00:30')), findsOneWidget);
    });

    testWidgets('empty says what will stand here', (tester) async {
      await open(tester, bell([]), const ShopBellPage(), height: 800);
      expect(find.textContaining('No notifications yet'), findsOneWidget);
      expect(find.textContaining('the balance sent to you'), findsOneWidget);
    });

    testWidgets('a failure offers to try again', (tester) async {
      var ask = 0;
      final server = FakeServer(data: {
        Endpoints.notificationsBell: (_) => ++ask == 1 ? throw const ApiException('No connection') : _page([_out]),
      });
      await open(tester, server, const ShopBellPage(), height: 800);
      await tap(tester, find.text('Retry'));
      expect(byKey('bell-g1'), findsOneWidget);
    });

    testWidgets('older lines come with "Load more"', (tester) async {
      final server = FakeServer(data: {
        Endpoints.notificationsBell: (q) => q['page'] == 0 ? _page([_out], more: true) : _page([_alert], page: 1),
      });
      await open(tester, server, const ShopBellPage(), height: 800);
      await tap(tester, find.text('Load more'));
      expect(byKey('bell-g1'), findsOneWidget);
      expect(byKey('bell-a1'), findsOneWidget);
      expect(find.text('Load more'), findsNothing);
    });
  });

  group('the bell in the top bar', () {
    FakeServer shop(int? Function() news, {List<Map<String, dynamic>> lines = const []}) => FakeServer(data: {
          Endpoints.productSellable: (_) => [
                {'sku': 'Z5', 'name': 'Zain 5000', 'governorate': 'BAGHDAD', 'price': 5000.0, 'available': 90, 'affordable': 50, 'companyName': 'Zain'},
              ],
          Endpoints.balance: (_) => {'entityId': 'me', 'tier': 'WALLET', 'available': 320000, 'unreadNotices': ?news()},
          Endpoints.notificationsBell: (_) => _page(lines),
          Endpoints.notifications: (_) => _page(const []),
        }, answer: {Endpoints.notificationsSeen: (_) => 0});

    Future<void> home(WidgetTester tester, FakeServer server, {String lang = 'en', double width = 360}) =>
        open(tester, server, const PosHomePage(), lang: lang, width: width, height: 720,
            session: () => FakeSession(type: 'STORE'), overrides: [posUnlockedProvider.overrideWith((_) => true)]);

    String? number(WidgetTester tester) {
      final badge = tester.widget<Badge>(find.descendant(of: byKey('pos-bell'), matching: find.byType(Badge)));
      return badge.isLabelVisible ? (badge.label! as Text).data : null;
    }

    testWidgets('shows how many are new; they come with the balance, no call of its own', (tester) async {
      final server = shop(() => 3);
      await home(tester, server);
      expect(number(tester), '3');
      expect(find.byTooltip('Notifications, 3 new'), findsOneWidget);
      expect(server.read.where((r) => r.path == Endpoints.notificationsBell), isEmpty);
    });

    testWidgets('nothing new, or a server that does not say: a bell without a number', (tester) async {
      await home(tester, shop(() => 0));
      expect(number(tester), isNull);
      await home(tester, shop(() => null), lang: 'ar');
      expect(number(tester), isNull);
      expect(find.byTooltip('الإشعارات'), findsOneWidget);
    });

    testWidgets('more than 99', (tester) async {
      await home(tester, shop(() => 140));
      expect(number(tester), '99+');
    });

    testWidgets('a tap opens the list, and the number is gone on the way back', (tester) async {
      await home(tester, shop(() => 1, lines: [_in]));
      await tap(tester, byKey('pos-bell'));
      expect(find.text('Balance received'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Zain'), findsOneWidget, reason: 'back on the cards, not out of the app');
      expect(number(tester), isNull);
    });

    testWidgets('a number that grew reads the red strip again; the same number does not', (tester) async {
      var news = 1;
      final server = shop(() => news);
      int strips() => server.read.where((r) => r.path == Endpoints.notifications).length;
      await home(tester, server);
      expect(strips(), 1);
      await tester.pump(const Duration(seconds: 61)); // the minute's own look
      await tester.pumpAndSettle();
      expect(strips(), 1);
      news = 2;
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
      expect(number(tester), '2');
      expect(strips(), 2);
    });

    testWidgets('bell, printer and the whole name of the shop stand beside each other at 360', (tester) async {
      await home(tester, shop(() => 12), lang: 'ar');
      final bellBox = tester.getRect(byKey('pos-bell'));
      expect(bellBox.width, greaterThanOrEqualTo(48));
      expect(tester.getRect(find.byType(PosAppBarTitle)).overlaps(bellBox), isFalse);
      expect(tester.takeException(), isNull);
    });
  });

  group('the name of the shop beside the bell', () {
    // As many letters as the longest names on production (42); made up.
    const longest = 'مكتب النجمة الذهبية للهواتف والاتصالات 2027';
    const usual = 'موبايلات الكرادة';

    Future<Text> title(WidgetTester tester, String name, double width) async {
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              appBar: AppBar(
                title: SizedBox(width: width, child: PosAppBarTitle(shopName: name, leading: const SizedBox(width: 26, height: 26))),
              ),
            ),
          ),
        ),
      ));
      return tester.widget<Text>(find.text(name));
    }

    testWidgets('a usual name keeps its size', (tester) async {
      expect((await title(tester, usual, 224)).style!.fontSize, 17);
      expect(_isCut(tester, usual), isFalse);
    });

    testWidgets('the longest one is drawn smaller and stands whole on two lines', (tester) async {
      final text = await title(tester, longest, 224);
      expect(text.style!.fontSize, inInclusiveRange(12, 16));
      expect(text.maxLines, 2);
      expect(_isCut(tester, longest), isFalse);
    });
  });
}

/// Does the name end in «…»? Measured with the style and the width it was drawn with.
bool _isCut(WidgetTester tester, String name) {
  final text = tester.widget<Text>(find.text(name));
  final box = tester.getSize(find.text(name));
  final p = TextPainter(
    text: TextSpan(text: name, style: text.style),
    maxLines: 2,
    textDirection: TextDirection.rtl,
  )..layout(maxWidth: box.width + 0.5);
  final over = p.didExceedMaxLines;
  p.dispose();
  return over;
}
