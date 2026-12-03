import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inteshar/features/pos_admin/presentation/pos_admin_page.dart';

/// PROD-060 (client, 3 Dec, video): a main agent pressed «إيقاف» on a shop, confirmed, and the website restarted —
/// the stop was never sent (no request in the production logs). The confirm dialog closed itself with the PAGE's
/// context, which under the app's ShellRoute pops the page instead of the dialog. These tests open the dialog
/// inside the same router shape and check that both buttons close only the dialog, with the right answer.
void main() {
  late bool? answer;
  late GoRouter router;

  Future<void> pumpShell(WidgetTester tester) async {
    answer = null;
    router = GoRouter(
      initialLocation: '/agent1/home',
      routes: [
        GoRoute(path: '/agent1/home', builder: (_, _) => const Scaffold(body: Text('home'))),
        ShellRoute(
          builder: (_, _, child) => Scaffold(body: child),
          routes: [
            GoRoute(
              path: '/agent1/pos-users',
              builder: (context, _) => Center(
                child: Builder(
                  builder: (page) => FilledButton(
                    onPressed: () async =>
                        answer = await confirmDeactivateShop(page, cancel: 'Cancel', deactivate: 'Deactivate'),
                    child: const Text('stop shop'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    router.go('/agent1/home');
    await tester.pumpAndSettle();
    router.push('/agent1/pos-users');
    await tester.pumpAndSettle();
    expect(find.text('stop shop'), findsOneWidget);
  }

  testWidgets('«Deactivate» closes only the dialog and answers yes', (tester) async {
    await pumpShell(tester);
    await tester.tap(find.text('stop shop'));
    await tester.pumpAndSettle();
    expect(find.textContaining('stops its operator from signing in'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Deactivate'));
    await tester.pumpAndSettle();
    expect(answer, isTrue);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('stop shop'), findsOneWidget, reason: 'the shops page is still there');
  });

  testWidgets('«Cancel» closes only the dialog and answers no', (tester) async {
    await pumpShell(tester);
    await tester.tap(find.text('stop shop'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(answer, isFalse);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('stop shop'), findsOneWidget);
  });
}
