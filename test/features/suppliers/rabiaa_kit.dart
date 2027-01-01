import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/l10n/app_localizations.dart';

/// What the tests of Al-Rabiaa's pages share (PROD-133): the app's own fonts (so text takes its real room and an
/// overflow shows), a small phone, a signed-in account, and a server that answers what each test gives it.

/// Call it from `setUpAll`.
Future<void> loadAppFonts() async {
  Future<void> load(String family, String dir) async {
    final loader = FontLoader(family);
    for (final f in Directory(dir).listSync().whereType<File>()) {
      if (RegExp(r'\.(ttf|otf)$').hasMatch(f.path)) {
        loader.addFont(Future.value(ByteData.view(f.readAsBytesSync().buffer)));
      }
    }
    await loader.load();
  }

  await load('CodecPro', 'assets/fonts');
  await load('JetBrainsMono', 'assets/fonts/mono');
}

/// Answers `{status, message, data}` with [data] for a read and [answer] for a write; both may throw an ApiException.
/// A path nobody gave an answer for reads as null.
class FakeServer extends ApiClient {
  FakeServer({this.data = const {}, this.answer = const {}}) : super(Dio());

  final Map<String, Object? Function(Map<String, dynamic> params)> data;
  final Map<String, Object? Function(Map<String, dynamic> body)> answer;
  final read = <({String path, Map<String, dynamic> params})>[];
  final posted = <({String path, Map<String, dynamic> body})>[];
  final queries = <Map<String, dynamic>>[]; // the query of each write, beside [posted]

  Response<dynamic> _ok(String path, Object? data) => Response(
      requestOptions: RequestOptions(path: path), statusCode: 200, data: {'status': 200, 'message': 'ok', 'data': data});

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    read.add((path: path, params: params ?? const {}));
    return _ok(path, data[path]?.call(params ?? const {}));
  }

  @override
  Future<Response<dynamic>> post(String path, {dynamic data, Map<String, dynamic>? params}) async {
    final body = ((data as Map?) ?? const {}).cast<String, dynamic>();
    posted.add((path: path, body: body));
    queries.add(params ?? const {});
    return _ok(path, answer[path]?.call(body));
  }
}

/// What was sent: a write to [path] with exactly [body].
Matcher sent(String path, Map<String, dynamic> body) => isA<({String path, Map<String, dynamic> body})>()
    .having((r) => r.path, 'path', path)
    .having((r) => r.body, 'body', body);

/// An account of [type] whose user holds [only] these permissions (null = a full admin). [lines]: a user of HQ with these
/// sections and buttons open and no others (PROD-204).
class FakeSession extends AuthController {
  FakeSession({this.type = 'INTESHAR', this.only, this.on = true, this.topUps = false, this.lines});
  final String type;
  final Set<Capability>? only;
  final bool on; // Al-Rabiaa's cards
  final bool topUps; // Asiacell's top-ups and bundles (PROD-057)
  final List<String>? lines;

  @override
  Future<AuthState> build() async => AuthAuthenticated(
        entity: Entity.fromJson({
          'id': 'me', 'type': type, 'meta': {'name': 'انتشار'}, 'suppliersEnabled': on, 'topUpsEnabled': topUps,
          'profile': {'locationConfirmedAt': '2026-12-01T08:00:00Z'}, // a shop sells only once this is set
          'effectiveHqOptions': lines,
        }),
        role: UserRole.ADMIN,
        effectiveCapabilities: only,
      );
}

/// Shows [page] on a phone 360 wide (or [width]). Any address it leads to is written on the screen as «at …».
/// [settle] = false for a page that always moves (HQ's home): the test steps the clock itself.
Future<void> open(
  WidgetTester tester,
  FakeServer server,
  Widget page, {
  String lang = 'en',
  double width = 360,
  double height = 2600,
  FakeSession Function()? session,
  List<Override> overrides = const [],
  bool settle = true,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        // As in the app, where the router holds the session: a page is built once somebody is signed in.
        builder: (_, _) => Scaffold(
          body: Consumer(builder: (_, ref, _) => ref.watch(authStateProvider).signedIn == null ? const SizedBox() : page),
        ),
      ),
    ],
    errorBuilder: (_, st) => Scaffold(body: Text('at ${st.uri}')),
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(const SizedBox()); // a second page in one test starts afresh, with its own account
  await tester.pumpWidget(ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(server),
      authStateProvider.overrideWith(session ?? FakeSession.new),
      ...overrides,
    ],
    child: MaterialApp.router(
      theme: buildBrandThemes().light,
      locale: Locale(lang),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    ),
  ));
  if (settle) await tester.pumpAndSettle();
}

Finder byKey(String key) => find.byKey(ValueKey(key));

Future<void> tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// «Yes» in the app's confirm box.
Future<void> confirm(WidgetTester tester) => tap(tester, byKey('confirm-dialog-confirm'));

/// The words inside [within], in reading order.
List<String> texts(WidgetTester tester, Finder within) => tester
    .widgetList<Text>(find.descendant(of: within, matching: find.byType(Text)))
    .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
    .toList();
