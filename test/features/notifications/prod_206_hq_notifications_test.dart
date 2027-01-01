import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/notifications/presentation/hq_notifications_page.dart';
import 'package:inteshar/features/notifications/presentation/notices_refresher.dart';
import 'package:inteshar/features/notifications/presentation/notifications_inbox_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:inteshar/shared/widgets/app_scaffold.dart';

import '../suppliers/rabiaa_kit.dart';

/// PROD-206 (the client, 31 Dec): «اضهار اشعار في صفحة الوكيل الرئيسي والادمن بالبضاعة التي يصل عددها 50 كارت»: the main
/// agent and HQ are told when a card runs low. HQ's page could not show it: it was called «البث», and what the system told
/// HQ stood under «الإشعارات المرسلة», where it could not be opened.
Map<String, dynamic> _low({bool read = false}) => {
      'id': 'low1', 'title': 'مخزون منخفض عند «الانتشار»: 2 فئة', 'audience': 'ENTITY', 'entityId': 'inteshar-root',
      'audienceEntityName': 'Inteshar Point', 'audienceEntityType': 'INTESHAR', 'type': 'NOTIFICATION', 'createdBy': 'system',
      'body': '• اسياسيل 5,000 — بقي 1,120 كرت، تكفي ساعة تقريباً\n• زين 12,000 — نفدت\n• كورك 10,000 — بقي 48 كرت',
      'createdAt': '2027-01-01T03:15:08Z', 'read': read,
    };
const _sent = {
  'id': 's1', 'title': 'عطلة رأس السنة', 'body': 'الدوام غداً', 'audience': 'ENTITY', 'entityIds': ['a1'],
  'audienceEntityName': 'الانتشار', 'audienceEntityType': 'AGENT1', 'createdBy': '07000000001', 'createdAt': '2026-12-31T10:00:00Z', 'read': true,
};

Map<String, dynamic> _page(List<Map<String, dynamic>> items) => {'items': items, 'page': 0, 'size': 30, 'hasMore': false};

void main() {
  setUpAll(loadAppFonts);

  FakeServer hq() {
    var read = false;
    return FakeServer(data: {
      Endpoints.notifications: (_) => _page([_low(read: read)]),
      Endpoints.notificationsSent: (_) => _page([_sent]),
    }, answer: {
      '${Endpoints.notifications}/low1/read': (_) {
        read = true;
        return null;
      },
      Endpoints.notificationsSend: (_) => {'notification': _sent, 'accounts': 3, 'recipients': 4},
    });
  }

  group("HQ's page", () {
    testWidgets('opens on what HQ received, with how many are unread', (tester) async {
      await open(tester, hq(), const HqNotificationsPage(), height: 900);
      expect(find.text('Received (1)'), findsOneWidget);
      expect(find.text('Send'), findsOneWidget);
      expect(find.textContaining('مخزون منخفض عند «الانتشار»'), findsOneWidget);
      expect(find.text('عطلة رأس السنة'), findsNothing, reason: 'what HQ sent stands on the other part');
    });

    testWidgets('a notice opens with every card in it, from "The system", and counts as read', (tester) async {
      final server = hq();
      await open(tester, server, const HqNotificationsPage(), height: 900);
      await tap(tester, find.textContaining('مخزون منخفض عند «الانتشار»'));
      final sheet = find.byType(BottomSheet);
      expect(find.descendant(of: sheet, matching: find.textContaining('كورك 10,000 — بقي 48 كرت')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('The system')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('2027-01-01 06:15')), findsOneWidget);
      expect(server.posted.single.path, '${Endpoints.notifications}/low1/read');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Received'), findsOneWidget, reason: 'the number is gone');
    });

    testWidgets('the part "Send" lists what HQ sent and to whom, not what it received', (tester) async {
      final server = hq();
      await open(tester, server, const HqNotificationsPage(), height: 1600);
      await tap(tester, find.text('Send'));
      expect(find.text('Sent notifications'), findsOneWidget);
      expect(find.text('عطلة رأس السنة'), findsOneWidget);
      expect(find.text('الانتشار'), findsOneWidget);
      expect(find.textContaining('مخزون منخفض'), findsNothing);
      expect(server.read.where((r) => r.path == Endpoints.notificationsSent), hasLength(1));
    });

    testWidgets('a half-written notice is still there after a look at the other part', (tester) async {
      await open(tester, hq(), const HqNotificationsPage(), height: 1600);
      await tap(tester, find.text('Send'));
      await tester.enterText(find.widgetWithText(TextField, 'Title'), 'عطلة');
      await tap(tester, find.textContaining('Received'));
      await tap(tester, find.text('Send'));
      expect(find.text('عطلة'), findsOneWidget);
    });

    testWidgets('sending still works, and the list is read again', (tester) async {
      final server = hq();
      await open(tester, server, const HqNotificationsPage(), height: 1600);
      await tap(tester, find.text('Send'));
      await tester.enterText(find.widgetWithText(TextField, 'Title'), 'عطلة');
      await tester.enterText(find.widgetWithText(TextField, 'Message'), 'الدوام غداً');
      await tap(tester, find.text('Send notification'));
      await tap(tester, find.widgetWithText(FilledButton, 'Send'));
      expect(server.posted.single.body, containsPair('title', 'عطلة'));
      expect(server.read.where((r) => r.path == Endpoints.notificationsSent), hasLength(2));
      await tester.pump(const Duration(seconds: 10)); // the toast goes
      await tester.pumpAndSettle();
    });

    for (final (lang, width) in [('ar', 360.0), ('ar', 1280.0), ('en', 360.0)]) {
      testWidgets('fits at $width in $lang', (tester) async {
        await open(tester, hq(), const HqNotificationsPage(), lang: lang, width: width, height: 900);
        expect(tester.takeException(), isNull);
        await tap(tester, find.text(lang == 'ar' ? 'إرسال' : 'Send'));
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets("an agent's page is the same list", (tester) async {
    await open(tester, hq(), const NotificationsInboxPage(), lang: 'ar', height: 900);
    expect(find.textContaining('من الإدارة ومن النظام'), findsOneWidget);
    expect(find.textContaining('مخزون منخفض'), findsOneWidget);
    expect(find.text('1 غير مقروء'), findsOneWidget);
  });

  group('the menu', () {
    Future<(FakeServer, GoRouter)> shell(WidgetTester tester, String type, String prefix) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final server = hq();
      final router = GoRouter(initialLocation: '/$prefix/home', routes: [
        ShellRoute(
          builder: (_, _, child) => AppShell(child: child),
          routes: [GoRoute(path: '/:prefix/:section', builder: (_, _) => const SizedBox.shrink())],
        ),
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(server),
          authStateProvider.overrideWith(() => FakeSession(type: type)),
        ],
        child: MaterialApp.router(
          theme: buildBrandThemes().light,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ));
      await tester.pumpAndSettle();
      return (server, router);
    }

    int looks(FakeServer s) => s.read.where((r) => r.path == Endpoints.notifications).length;

    testWidgets('HQ finds it under "Notifications", with the number', (tester) async {
      await shell(tester, 'INTESHAR', 'hq');
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.text('Broadcast'), findsNothing);
      expect(find.byType(Badge), findsWidgets);
    });

    testWidgets('the number follows while the website stays open: every 5 minutes, and with another page', (tester) async {
      final (server, router) = await shell(tester, 'AGENT1', 'agent1');
      expect(looks(server), 1);
      router.go('/agent1/reports');
      await tester.pumpAndSettle();
      expect(looks(server), 1, reason: 'just looked');
      await tester.pump(NoticesRefresher.every);
      await tester.pumpAndSettle();
      expect(looks(server), 2);
    });

    testWidgets('nobody is looking: nothing is asked', (tester) async {
      final (server, _) = await shell(tester, 'AGENT1', 'agent1');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump(NoticesRefresher.every);
      await tester.pumpAndSettle();
      expect(looks(server), 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(NoticesRefresher.every);
      await tester.pumpAndSettle();
      expect(looks(server), 2);
    });
  });
}
