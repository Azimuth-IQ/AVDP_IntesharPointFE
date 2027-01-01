import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inteshar/app/router.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/auth/hideable_options.dart';
import 'package:inteshar/core/auth/hq_sections.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:inteshar/shared/widgets/app_scaffold.dart';

import '../../../tool/gen_backend_routes.dart';
import '../../features/suppliers/rabiaa_kit.dart';

/// PROD-204 (the client, 31 Dec): «عند إضافة مستخدم جديد ادمن - اتاحة الأقسام وتفاصيلها للاضهار او الاخفاء»: the list of
/// sections and buttons, the menu and the addresses.
Entity _hq({List<String>? lines, bool rabiaa = true, bool asiacell = false}) => Entity.fromJson({
      'id': 'me', 'type': 'INTESHAR', 'meta': {'name': 'HQ'}, 'suppliersEnabled': rabiaa, 'topUpsEnabled': asiacell,
      'effectiveHqOptions': lines,
    });

List<String> _keys(Iterable<HqSection> s) => [for (final x in s) x.key];

void main() {
  setUpAll(loadAppFonts);

  group('the list', () {
    test('has the same lines as the server, in the same order', () {
      final source = locateBackendSource();
      if (source == null) return markTestSkipped('the server\'s source is not here (see tool/gen_backend_routes.dart)');
      final java = stripJavaComments(
          File('${source.path}/com/azimuthiraq/avdp_inteshar/Auth/Services/HqSections.java').readAsStringSync());
      final named = {for (final m in RegExp(r'String ([A-Z_]+) = "([\w.]+)"').allMatches(java)) m[1]!: m[2]!};
      String key(String written) => written.startsWith('"') ? written.substring(1, written.length - 1) : named[written]!;
      final server = [
        for (final m in RegExp(r'\b(section|button)\(("[\w.]+"|[A-Z_]+), ("[\w.]+")?').allMatches(java))
          (key(m[2]!), m[1] == 'button' ? key(m[3]!) : null),
      ];
      expect(server, hasLength(greaterThan(50)), reason: 'the source is read right');
      expect([for (final s in kHqSections) (s.key, s.page)], server);
    });

    test('a button follows its own section, and every section has its place', () {
      HqSection? page;
      for (final s in kHqSections) {
        expect(s.ar.isNotEmpty && s.en.isNotEmpty, isTrue, reason: s.key);
        if (s.page == null) {
          page = s;
          expect(kNavGroups.containsKey(s.group) && s.route.startsWith('/hq/'), isTrue, reason: s.key);
        } else {
          expect(s.page, page!.key, reason: s.key);
        }
      }
      expect(_keys(kHqSections).toSet(), hasLength(kHqSections.length));
    });

    test('an agent\'s shop buttons have the same names here', () {
      final here = {for (final s in kHqSections) s.key: s};
      for (final o in kHideableOptions.where((o) => !o.menu && o.key != 'pos.archive')) {
        expect((here[o.key]?.ar, here[o.key]?.en), (o.ar, o.en), reason: o.key);
      }
    });

    test('an address belongs to its section, also below it', () {
      expect(hqSectionAt('/hq/entities')?.key, 'hq.hierarchy');
      expect(hqSectionAt('/hq/entities/a1/inventory')?.key, 'hq.hierarchy');
      expect(hqSectionAt('/hq/company-accounts/preview')?.key, 'hq.companyAccounts');
      expect(hqSectionAt('/hq/pos-users')?.key, 'hq.pos');
      expect(hqSectionAt('/agent1/home'), isNull);
    });

    test('only a user of HQ with chosen sections is ever refused a page', () {
      for (final me in [null, _hq(), Entity.fromJson({'id': 'a', 'type': 'AGENT1', 'meta': {'name': 'A'}})]) {
        for (final s in kHqSections.where((s) => s.page == null)) {
          expect(hqPageOpen(me, s.route), isTrue);
        }
        expect(optionVisible(me, 'hq.pos.delete'), isTrue);
      }
      final me = _hq(lines: ['hq.pos', 'pos.edit']);
      expect(hqPageOpen(me, '/hq/pos-users') && optionVisible(me, 'pos.edit'), isTrue);
      expect(hqPageOpen(me, '/hq/home') || optionVisible(me, 'pos.archive'), isFalse);
    });

    test('such a user starts on its first page that can open', () {
      expect(hqStartPage(_hq()), isNull);
      expect(hqStartPage(_hq(lines: ['hq.app', 'hq.takeBack'])), '/hq/transfers', reason: 'the menu\'s order');
      expect(hqStartPage(_hq(lines: ['hq.masal', 'hq.users'])), '/hq/users', reason: 'Asiacell is switched off');
      expect(hqStartPage(_hq(lines: ['hq.masal', 'hq.users'], asiacell: true)), '/hq/asiacell');
      expect(hqStartPage(_hq(lines: ['hq.masal'])), isNull);
    });

    test('nobody gives more than it has; a page that is switched off is offered only to who has it', () {
      final asiacell = _keys(kHqSections.where((s) => s.key.startsWith('hq.masal')));
      expect(asiacell, hasLength(5));
      expect(_keys(hqOffered(_hq(asiacell: true), {})), _keys(kHqSections));
      expect(_keys(hqOffered(_hq(), {})), [for (final k in _keys(kHqSections)) if (!asiacell.contains(k)) k]);
      expect(_keys(hqOffered(_hq(), {'hq.masal', 'hq.masal.prices'})), containsAll(['hq.masal', 'hq.masal.prices']));
      expect(_keys(hqOffered(_hq(), {'hq.masal', 'hq.masal.prices'})), isNot(contains('hq.masal.cards')));
      expect(_keys(hqOffered(_hq(lines: ['hq.users', 'hq.chat']), {})), ['hq.chat', 'hq.users']);
    });

    test('what is missing of a section is said beside its name', () {
      HqSection s(String key) => kHqSections.firstWhere((x) => x.key == key);
      expect(hqSectionNote(s('hq.chat'), ['hq.chat'], ar: false), isNull, reason: 'it has no buttons');
      expect(hqSectionNote(s('hq.catalog'), ['hq.catalog', 'hq.catalog.edit', 'hq.catalog.delete'], ar: false), isNull);
      expect(hqSectionNote(s('hq.catalog'), ['hq.catalog', 'hq.catalog.edit'], ar: false), '1 of 2');
      expect(hqSectionNote(s('hq.catalog'), ['hq.catalog', 'hq.catalog.edit'], ar: true), '1 من 2');
      expect(hqSectionNote(s('hq.catalog'), ['hq.catalog'], ar: false), 'View only');
      expect(hqSectionNote(s('hq.catalog'), ['hq.catalog'], ar: true), 'للاطلاع فقط');
    });
  });

  group('the menu', () {
    Future<(FakeServer, GoRouter)> menu(WidgetTester tester, FakeSession Function() session,
        {double width = 1280, String lang = 'en'}) async {
      tester.view.physicalSize = Size(width, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final server = FakeServer();
      final router = GoRouter(initialLocation: '/hq/start', routes: [
        ShellRoute(
          builder: (_, _, child) => AppShell(child: child),
          routes: [GoRoute(path: '/hq/:section', builder: (_, _) => const SizedBox.shrink())],
        ),
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(server), authStateProvider.overrideWith(session)],
        // As in the app, the menu is there only once somebody is signed in.
        child: Consumer(
          builder: (_, ref, _) => ref.watch(authStateProvider).signedIn == null
              ? const SizedBox()
              : MaterialApp.router(
                  theme: buildBrandThemes().light,
                  locale: Locale(lang),
                  localizationsDelegates: AppLocalizations.localizationsDelegates,
                  supportedLocales: AppLocalizations.supportedLocales,
                  routerConfig: router,
                ),
        ),
      ));
      await tester.pumpAndSettle();
      return (server, router);
    }

    String at(GoRouter r) => r.routeInformationProvider.value.uri.path;

    for (final lang in ['ar', 'en']) {
      testWidgets('each section carries the name and the address it has in the menu ($lang)', (tester) async {
        final (_, router) = await menu(tester, () => FakeSession(topUps: true), lang: lang);
        for (final s in kHqSections.where((s) => s.page == null)) {
          // A heading may read the same («المخزون», «الكتالوج»): the entry is the one that can be pressed.
          final entry = find.ancestor(of: find.text(s.label(lang)), matching: find.byType(InkWell));
          expect(entry, findsWidgets, reason: '${s.key}: no entry «${s.label(lang)}»');
          await tester.tap(entry.first);
          await tester.pumpAndSettle();
          expect(at(router), s.route, reason: s.key);
        }
      });
    }

    testWidgets('shows the chosen sections and nothing else, and asks for nothing that is closed', (tester) async {
      final (server, _) = await menu(tester, () => FakeSession(lines: ['hq.pos', 'pos.edit', 'hq.slider']));
      expect(find.text('POS points'), findsOneWidget);
      expect(find.text('Home slider'), findsOneWidget);
      for (final s in kHqSections.where((s) => s.page == null && !['hq.pos', 'hq.slider'].contains(s.key))) {
        expect(find.text(s.en), findsNothing, reason: s.key);
      }
      expect(server.read, isEmpty, reason: 'neither notices nor chats are counted for somebody who may not open them');
    });

    testWidgets('the same permissions without a list still show their sections', (tester) async {
      await menu(tester, FakeSession.new);
      for (final s in kHqSections.where((s) => s.page == null && s.key != 'hq.masal')) {
        expect(find.text(s.en), findsWidgets, reason: s.key);
      }
    });

    for (final (width, place) in [(390.0, 'a phone'), (800.0, 'a tablet'), (1280.0, 'a computer')]) {
      testWidgets('one section alone works on $place', (tester) async {
        await menu(tester, () => FakeSession(lines: ['hq.slider']), width: width);
        expect(tester.takeException(), isNull);
        expect(find.byType(NavigationBar), findsNothing);
        expect(find.text('Home slider'), width == 390 ? findsNothing : findsOneWidget);
      });
    }

    testWidgets('a phone with two sections has its bar', (tester) async {
      await menu(tester, () => FakeSession(lines: ['hq.slider', 'hq.app']), width: 390);
      expect(tester.takeException(), isNull);
      expect(find.text('Home slider'), findsOneWidget);
      expect(find.text('Get the app'), findsOneWidget);
    });
  });

  testWidgets('an address that is not open leads to the first one that is', (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final app = ProviderContainer(overrides: [
      apiClientProvider.overrideWithValue(FakeServer()),
      authStateProvider.overrideWith(() => FakeSession(lines: ['hq.app', 'hq.companyAccounts'])),
    ]);
    addTearDown(app.dispose);
    await app.read(authStateProvider.future);
    final router = app.read(routerProvider);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: app,
      child: MaterialApp.router(
        theme: buildBrandThemes().light,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ));
    // Not pumpAndSettle: a page that waits for its data keeps its circle turning.
    Future<String> at([String? go]) async {
      if (go != null) router.go(go);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      return router.routerDelegate.currentConfiguration.uri.path;
    }

    expect(await at(), '/hq/app-download', reason: 'after the sign-in');
    for (final closed in ['/hq/home', '/hq/users', '/hq/entities/a1/inventory', '/hq/pos-users', '/hq/main-agents']) {
      expect(await at(closed), '/hq/app-download', reason: closed);
    }
    expect(await at('/hq/company-accounts'), '/hq/company-accounts');
  });
}
