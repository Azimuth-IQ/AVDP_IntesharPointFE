import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:inteshar/shared/widgets/app_scaffold.dart';

/// PROD-044 (client, 30 Nov: «خليها من ضمن السلكتر لا تخليها ثابتة»): on the website's side menu, language, About and
/// Sign out are the last rows of the scrolling list, not a block pinned under it.
class _StubAuth extends AuthController {
  _StubAuth(this._state);
  final AuthState _state;
  @override
  Future<AuthState> build() async => _state;
}

Future<void> _pumpDesktop(WidgetTester tester, {required double height}) async {
  tester.view.physicalSize = Size(1400, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final state = AuthAuthenticated(
    entity: Entity(id: 'hq', meta: const EntityMeta(name: 'الانتشار'), type: EntityType.INTESHAR),
    role: UserRole.ADMIN,
  );
  final router = GoRouter(
    initialLocation: '/hq/home',
    routes: [GoRoute(path: '/hq/:section', builder: (_, _) => const AppShell(child: SizedBox.shrink()))],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [authStateProvider.overrideWith(() => _StubAuth(state))],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final sidebarList = find.byType(ListView).first;

  testWidgets('language, About and Sign out sit inside the scrolling menu, after the sections', (tester) async {
    await _pumpDesktop(tester, height: 1600);
    expect(tester.takeException(), isNull);

    final footer = find.byKey(const ValueKey('sidebar-footer'));
    expect(footer, findsOneWidget);
    expect(find.descendant(of: sidebarList, matching: footer), findsOneWidget, reason: 'part of the list, not pinned');
    for (final icon in [Icons.translate_outlined, Icons.info_outline, Icons.logout_outlined]) {
      expect(find.descendant(of: footer, matching: find.byIcon(icon)), findsOneWidget);
    }
  });

  testWidgets('on a short screen they are scrolled to, like any section', (tester) async {
    await _pumpDesktop(tester, height: 520);
    expect(tester.takeException(), isNull);

    final logout = find.byIcon(Icons.logout_outlined);
    expect(logout.hitTestable(), findsNothing, reason: 'below the fold until the menu scrolls');
    await tester.scrollUntilVisible(
      logout,
      120,
      scrollable: find.descendant(of: sidebarList, matching: find.byType(Scrollable)).first,
    );
    await tester.pumpAndSettle(); // ensureVisible jumps; the frame lands on the next pump
    expect(logout.hitTestable(), findsOneWidget);
  });
}
