import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:inteshar/app/return_to.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/suppliers/domain/supplier.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_mine_page.dart';
import 'package:inteshar/features/suppliers/presentation/nojoom_page.dart';
import 'package:inteshar/features/balance_transfer/presentation/transfers_page.dart';
import 'package:inteshar/features/chat/presentation/chat_threads_page.dart';
import 'package:inteshar/features/auth/presentation/login_page.dart';
import 'package:inteshar/features/auth/presentation/splash_page.dart';
import 'package:inteshar/features/dashboard/presentation/dashboard_page.dart';
import 'package:inteshar/features/diagnostics/presentation/health_page.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/entities/presentation/entity_directory_page.dart';
import 'package:inteshar/features/entities/presentation/hq_users_page.dart';
import 'package:inteshar/features/inventory/presentation/batch_add_page.dart';
import 'package:inteshar/features/inventory/presentation/definitions_page.dart';
import 'package:inteshar/features/inventory/presentation/print_operations_page.dart';
import 'package:inteshar/features/inventory/presentation/voucher_templates_page.dart';
import 'package:inteshar/features/inventory/presentation/inventory_page.dart';
import 'package:inteshar/features/inventory/presentation/child_inventory_page.dart';
import 'package:inteshar/features/notifications/presentation/hq_notifications_page.dart';
import 'package:inteshar/features/slider/presentation/slider_management_page.dart';
import 'package:inteshar/features/update/presentation/app_download_page.dart';
import 'package:inteshar/features/notifications/presentation/notifications_inbox_page.dart';
import 'package:inteshar/features/settings/presentation/working_hours_page.dart';
import 'package:inteshar/features/companies/presentation/companies_page.dart';
import 'package:inteshar/features/company_portal/presentation/company_accounts_page.dart';
import 'package:inteshar/features/price_log/presentation/price_log_page.dart';
import 'package:inteshar/features/company_portal/presentation/company_portal_page.dart';
import 'package:inteshar/features/pos/application/pos_pin_controller.dart';
import 'package:inteshar/features/pos/presentation/pos_home_page.dart';
import 'package:inteshar/features/pos/presentation/pos_pin_lock_page.dart';
import 'package:inteshar/features/pos/presentation/pos_pin_setup_page.dart';
import 'package:inteshar/features/pricing/presentation/pricing_page.dart';
import 'package:inteshar/features/pos_admin/presentation/pos_admin_page.dart';
import 'package:inteshar/features/reports/presentation/reports_page.dart';
import 'package:inteshar/features/inventory/presentation/agent_batches_page.dart';
import 'package:inteshar/features/system_activity/presentation/system_activity_page.dart';
import 'package:inteshar/core/auth/hq_sections.dart';
import 'package:inteshar/shared/widgets/app_scaffold.dart';

/// The app's root Navigator key. Shared so widgets that live in `MaterialApp.builder`
/// (above the router's Navigator) — e.g. the UpdateGate — can still push dialogs/sheets
/// against a real Navigator+Overlay instead of the builder context (which has neither).
final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

final routerProvider = Provider<GoRouter>((ref) {
  // Watch auth state so the router rebuilds on auth changes.
  final authAsync = ref.watch(authStateProvider);

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    // PROD-110: a router built after the sign-in check (auth changed) starts on the page asked for at start-up — Flutter
    // web no longer reports the opening address by then. Unremembered (the normal case): /splash.
    initialLocation: rememberedPage ?? '/splash',
    refreshListenable: _AuthStateListenable(ref),
    redirect: (context, state) {
      final loc = state.matchedLocation;
      // /diagnostics is intentionally omitted here: unauthenticated users are
      // already allowed through by the isLoginPage check below, and authenticated
      // users must be able to reach it too (POS long-press-to-diagnostics).
      final isPublic = loc == '/splash' || loc == '/login';

      // While loading, stay on splash — remembering the page asked for (PROD-110: a refresh returns to it).
      if (authAsync.isLoading) {
        return loc == '/splash' ? null : splashFor(state.uri.toString());
      }

      final authState = authAsync.valueOrNull;

      if (authState == null || authState is AuthUnauthenticated) {
        final isLoginPage = loc == '/login' || loc == '/diagnostics';
        return isLoginPage ? null : '/login';
      }

      if (authState is AuthAuthenticated) {
        if (isPublic) return returnToRemembered(authState.homeRoute, state.uri.queryParameters['from']); // PROD-110

        // Role guard: confine each session to its own route prefix. If the
        // matched location lives under a different role's prefix than the
        // signed-in session's home, bounce to the session home. homeRoute is
        // entity.type.homeRoute for HQ/agents/store and /pos/home for POS
        // users, so POS sessions are correctly kept inside /pos.
        final locPrefix = _rolePrefixOf(loc);
        final homePrefix = _rolePrefixOf(authState.homeRoute);
        if (locPrefix != null && homePrefix != null && locPrefix != homePrefix) {
          return authState.homeRoute;
        }
        // PROD-204: a page that isn't open to this user of HQ leads to its first one.
        if (!hqPageOpen(authState.entity, loc) && loc != authState.homeRoute) return authState.homeRoute;
      }

      return null;
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, s) => SplashPage(from: s.uri.queryParameters['from'])),
      GoRoute(path: '/login', builder: (_, _) => const LoginPage()),
      GoRoute(path: '/diagnostics', builder: (_, _) => const HealthPage()),

      // POS sits outside the shell — full screen on the device.
      // The PIN gate routes (/pos/pin-lock, /pos/pin-setup) live here too so
      // the existing role guard (/pos prefix) keeps them inside POS sessions.
      GoRoute(path: '/pos/home', builder: (_, _) => const PosHomePage()),
      // PROD-214: «back» in a browser, or an address kept from before, led to them again. Once the session is open they lead
      // to the shop's home (which stays as it is), and the page for a first PIN opens only when there is none.
      GoRoute(
        path: '/pos/pin-lock',
        redirect: (c, _) => _read(c, posUnlockedProvider) ? '/pos/home' : null,
        builder: (_, _) => const PosPinLockPage(),
      ),
      GoRoute(
        path: '/pos/pin-setup',
        redirect: (c, _) => _read(c, posUnlockedProvider)
            ? '/pos/home'
            : _read(c, firstPinProvider) == FirstPin.missing
                ? null
                : '/pos/pin-lock',
        builder: (_, _) => const PosPinSetupPage(),
      ),

      // PROD-037: a telecom company's account has ONE screen, outside the shell — the
      // shell's nav and its unread-count polls are for the agent network, and the server
      // refuses a company account every route but its own report.
      GoRoute(path: '/company/home', builder: (_, _) => const CompanyPortalPage()),
      // HQ sees exactly what a company sees (pushed, with a back button).
      GoRoute(
        path: '/hq/company-accounts/preview',
        builder: (_, s) => CompanyPortalPage(companyId: s.uri.queryParameters['companyId'] ?? ''),
      ),

      // Detail routes (pushed on top, outside the shell) — keep their own
      // back-aware AppBars.

      // Child-inventory drill-in (read-only). HQ + Distributor browse a
      // downstream entity's stock; pushed outside the shell with its own AppBar.
      GoRoute(
        path: '/hq/entities/:id/inventory',
        builder: (_, s) => ChildInventoryPage(
          entityId: s.pathParameters['id']!,
          entityName: s.uri.queryParameters['name'] ?? '',
        ),
      ),
      // UX-15: there is deliberately NO `/agent2/entities/:id/inventory`. The
      // drill-in is offered only when the row is `inventoryBacked`, which under
      // draw-on-print is HQ and Main Agents only (B-042) — and every account in
      // an AGENT2's subtree is an AGENT2 or a STORE. The route was therefore
      // unreachable by construction, and `inventoryRoutePrefix` no longer names
      // `/agent2` either, so the two cannot drift back apart.
      // Main Agent browses a descendant's stock (BRD: AGENT1 browses own+descendant inventory).
      GoRoute(
        path: '/agent1/entities/:id/inventory',
        builder: (_, s) => ChildInventoryPage(
          entityId: s.pathParameters['id']!,
          entityName: s.uri.queryParameters['name'] ?? '',
        ),
      ),

      // ── Retired surfaces (UX-15 / UX-93) ─────────────────────────────────
      //
      // HQ had three routes listing the same `Entity` objects with different
      // powers, and the richest one had the worst findability. `/hq/entities` is
      // now the single directory — list or tree, one search, one action set —
      // and the two tier pages are the same directory with a type preselected.
      //
      // They redirect rather than 404 because they are three months of admin
      // bookmarks, the links inside older notification copy, and the target of
      // "open the Main Agents page" in the client's own notes.
      GoRoute(
        path: '/hq/main-agents',
        redirect: (_, _) => '/hq/entities?type=${EntityType.AGENT1.name}',
      ),
      GoRoute(
        path: '/hq/sub-agents',
        redirect: (_, _) => '/hq/entities?type=${EntityType.AGENT2.name}',
      ),

      // All signed-in sections share the responsive [AppShell] (nav + URL).
      //
      // ── The refresh contract (UX-159) ────────────────────────────────────
      // This is a plain ShellRoute ON PURPOSE. Navigating to a screen BUILDS
      // it, so `initState` re-runs its load and the screen is fresh. Apart from
      // the unread-count providers, nothing in this app invalidates data across
      // screens — this rebuild IS the invalidation.
      //
      // Do not swap it for `StatefulShellRoute.indexedStack`. That is the
      // obvious move when someone asks to keep scroll position or make nav feel
      // faster, and it keeps every branch alive: loads stop re-running and the
      // whole app quietly serves stale reads. `test/app/refresh_contract_test`
      // fails if this changes, and that failure is the reminder that every
      // screen needs an explicit refresh FIRST.
      //
      // Within a screen the rule is: a sheet or dialog that MUTATES reports
      // whether it mutated — either by popping a bool (`showDeleteAgentSheet`,
      // `showVisibleProductsSheet`) or via an `onChanged` callback — and the
      // caller refreshes. A mutating surface that returns `Future<void>` is a
      // bug; it was how `showVisibleProductsSheet` behaved until UX-159, and it
      // was invisible only because nothing on screen showed what it wrote.
      ShellRoute(
        builder: (context, state, child) => AppShell(child: child),
        routes: [
          // HQ — the home/landing IS the System Activity oversight screen.
          GoRoute(path: '/hq/home', builder: (_, _) => const SystemActivityPage()),
          GoRoute(path: '/hq/companies', builder: (_, _) => const CompaniesPage()),
          // THE entity directory. `?type=` preselects a tier — that is all the
          // retired `/hq/main-agents` and `/hq/sub-agents` ever were.
          GoRoute(
            path: '/hq/entities',
            builder: (_, s) => EntityDirectoryPage(initialType: _typeParam(s)),
          ),
          // `?company=` lists one company's cards (PROD-199: a pressed company opens them).
          GoRoute(
            path: '/hq/definitions',
            builder: (_, s) => DefinitionsPage(companyId: s.uri.queryParameters['company']),
          ),
          // UX-01: PricingPage used to be mounted at /agent1/pricing ONLY, so HQ —
          // the tier that publishes the default price and the tier the landing
          // page nags about "N agents with unpriced cards" — had no screen to set
          // an agent's price on. Same page; it resolves the caller's tier itself.
          GoRoute(path: '/hq/pricing', builder: (_, _) => const PricingPage()),
          GoRoute(path: '/hq/templates', builder: (_, _) => const VoucherTemplatesPage()),
          GoRoute(path: '/hq/inventory', builder: (_, _) => const InventoryPage()),
          GoRoute(path: '/hq/batch', builder: (_, _) => const BatchAddPage()),
          GoRoute(path: '/hq/print-operations', builder: (_, _) => const PrintOperationsPage()),
          GoRoute(path: '/hq/users', builder: (_, _) => const HqUsersPage()),
          GoRoute(path: '/hq/working-hours', builder: (_, _) => const WorkingHoursPage()),
          GoRoute(path: '/hq/notifications', builder: (_, _) => const HqNotificationsPage()),
          GoRoute(path: '/hq/slider', builder: (_, _) => const SliderManagementPage()),
          GoRoute(path: '/hq/app-download', builder: (_, _) => const AppDownloadPage()),
          GoRoute(path: '/hq/reports', builder: (_, _) => const ReportsPage()),
          GoRoute(path: '/hq/chat', builder: (_, _) => const ChatThreadsPage()),
          GoRoute(path: '/hq/pos-users', builder: (_, _) => const PosAdminPage()),
          GoRoute(path: '/hq/transfers', builder: (_, _) => const TransfersPage()), // PROD-062: HQ takes balance back
          GoRoute(path: '/hq/company-accounts', builder: (_, _) => const CompanyAccountsPage()), // PROD-037
          GoRoute(path: '/hq/price-log', builder: (_, _) => const PriceLogPage()), // PROD-040
          // Al-Rabiaa's cards (PROD-133), Asiacell's top-ups and bundles (PROD-057): HQ's page for each, and a main
          // agent's own read-only one. Everyone below them pays from the normal balance, so the addresses of earlier
          // versions lead HQ to its page and the rest home.
          for (final supplier in Supplier.values)
            GoRoute(
              path: supplier.hqPage,
              builder: (_, state) {
                final tab = state.uri.queryParameters['tab'];
                return NojoomPage(key: ValueKey('${supplier.page}-$tab'), supplier: supplier, tab: tab);
              },
            ),
          GoRoute(path: '/hq/suppliers', redirect: (_, _) => '/hq/nojoom'),
          GoRoute(path: '/hq/credit', redirect: (_, _) => '/hq/nojoom'),

          // Agent1
          GoRoute(path: '/agent1/home', builder: (_, _) => const DashboardPage()),
          GoRoute(
            path: '/agent1/entities',
            builder: (_, s) => EntityDirectoryPage(initialType: _typeParam(s)),
          ),
          GoRoute(path: '/agent1/inventory', builder: (_, _) => const InventoryPage(readOnly: true)),
          GoRoute(path: '/agent1/batches', builder: (_, _) => const AgentBatchesPage()), // PROD-083
          GoRoute(path: '/agent1/pricing', builder: (_, _) => const PricingPage()),
          GoRoute(path: '/agent1/transfers', builder: (_, _) => const TransfersPage()),
          GoRoute(path: '/agent1/reports', builder: (_, _) => const ReportsPage()),
          GoRoute(path: '/agent1/chat', builder: (_, _) => const ChatThreadsPage()),
          GoRoute(path: '/agent1/pos-users', builder: (_, _) => const PosAdminPage()),
          for (final supplier in Supplier.values)
            GoRoute(
              path: supplier.agentPage,
              builder: (_, _) => NojoomMinePage(key: ValueKey(supplier.page), supplier: supplier),
            ),
          GoRoute(path: '/agent1/credit', redirect: (_, _) => '/agent1/nojoom'),
          GoRoute(path: '/agent1/notifications', builder: (_, _) => const NotificationsInboxPage()),

          // Agent2 — no own-inventory route: a sub-agent holds no cards and draws
          // from its parent's pool at print time (draw-on-print), B-042.
          GoRoute(path: '/agent2/home', builder: (_, _) => const DashboardPage()),
          GoRoute(
            path: '/agent2/entities',
            builder: (_, s) => EntityDirectoryPage(initialType: _typeParam(s)),
          ),
          GoRoute(path: '/agent2/reports', builder: (_, _) => const ReportsPage()),
          GoRoute(path: '/agent2/chat', builder: (_, _) => const ChatThreadsPage()),
          GoRoute(path: '/agent2/transfers', builder: (_, _) => const TransfersPage()),
          GoRoute(path: '/agent2/pos-users', builder: (_, _) => const PosAdminPage()),
          for (final supplier in Supplier.values)
            GoRoute(path: '/agent2/${supplier.page}', redirect: (_, _) => '/agent2/home'),
          GoRoute(path: '/agent2/credit', redirect: (_, _) => '/agent2/home'),
          GoRoute(path: '/agent2/notifications', builder: (_, _) => const NotificationsInboxPage()),

          // Store — admin console only. The legacy voucher-ownership pages
          // (/store/inventory, /store/transactions) are gone: since draw-on-print
          // a store holds no cards; selling lives in the POS session (/pos/home).
          GoRoute(path: '/store/home', builder: (_, _) => const DashboardPage()),
          GoRoute(path: '/store/reports', builder: (_, _) => const ReportsPage()),
          GoRoute(path: '/store/pos-users', builder: (_, _) => const PosAdminPage()),
          for (final supplier in Supplier.values)
            GoRoute(path: '/store/${supplier.page}', redirect: (_, _) => '/store/home'),
          GoRoute(path: '/store/credit', redirect: (_, _) => '/store/home'),
          // UX-107: a shop was the only tier with no Conversations route, so a
          // reply from its agent had nowhere to land — even though the shell was
          // already badging chat unread counts for every tier.
          GoRoute(path: '/store/chat', builder: (_, _) => const ChatThreadsPage()),
          GoRoute(path: '/store/notifications', builder: (_, _) => const NotificationsInboxPage()),
        ],
      ),
    ],
  );
});

/// The `?type=` tier preselection on an entity-directory route, or null when it
/// is absent or not an [EntityType] name. An unknown value is dropped rather
/// than erroring: a stale bookmark should land on the unfiltered directory, not
/// on a crash.
EntityType? _typeParam(GoRouterState state) {
  final raw = state.uri.queryParameters['type'];
  if (raw == null || raw.isEmpty) return null;
  for (final t in EntityType.values) {
    if (t.name == raw) return t;
  }
  return null;
}

/// The role route prefix a [location] belongs to, or `null` if it is not a
/// role-scoped route (e.g. `/splash`, `/login`, `/diagnostics`). Used by the
/// router redirect to keep a signed-in session inside its own section.
String? _rolePrefixOf(String location) {
  const prefixes = ['/hq', '/agent1', '/agent2', '/store', '/pos', '/company'];
  for (final p in prefixes) {
    if (location == p || location.startsWith('$p/')) return p;
  }
  return null;
}

/// For a redirect: it may run while the router's own `ref` may not be used (the account has just changed).
T _read<T>(BuildContext context, ProviderListenable<T> provider) =>
    ProviderScope.containerOf(context, listen: false).read(provider);

/// Bridges Riverpod auth state changes into a [Listenable] that GoRouter
/// can use as [refreshListenable].
class _AuthStateListenable extends ChangeNotifier {
  _AuthStateListenable(Ref ref) {
    ref.listen(authStateProvider, (_, _) => notifyListeners());
  }
}
