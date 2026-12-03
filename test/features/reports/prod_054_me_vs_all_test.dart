import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inteshar/core/api/api_client.dart';
import 'package:inteshar/core/api/endpoints.dart';
import 'package:inteshar/core/auth/capabilities.dart';
import 'package:inteshar/features/auth/application/auth_controller.dart';
import 'package:inteshar/features/entities/domain/entity.dart';
import 'package:inteshar/features/entities/domain/entity_type.dart';
import 'package:inteshar/features/reports/presentation/reports_page.dart';
import 'package:inteshar/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// PROD-054 (client, 1 Dec): in Reports a Main Agent's «أنا · الانتشار» showed its whole network. Now the picker
/// starts on «الكل» (the whole network, as before), and «أنا» asks the server for its OWN shops only
/// (`direct=true`); a sub-agent picked from the list is its whole subtree, as before.
class _FakeApi extends ApiClient {
  _FakeApi() : super(Dio());

  final balanceCalls = <Map<String, dynamic>>[];

  Response<dynamic> _ok(String path, dynamic data) => Response(
        requestOptions: RequestOptions(path: path),
        statusCode: 200,
        data: {'status': 200, 'message': 'ok', 'data': data},
      );

  @override
  Future<Response<dynamic>> get(String path, {Map<String, dynamic>? params}) async {
    if (path == Endpoints.entityChildren) {
      return _ok(path, {
        'items': [
          {'id': 's1', 'name': 'البطاقة الخضراء', 'type': 'AGENT2'},
          {'id': 'p1', 'name': 'عمار فنجان', 'type': 'STORE'},
        ],
        'hasMore': false,
      });
    }
    if (path == Endpoints.reportsBalances) {
      balanceCalls.add(Map<String, dynamic>.from(params ?? const {}));
      return _ok(path, {'items': [], 'page': 0, 'size': 100, 'hasMore': false});
    }
    // Catalogue artwork and anything else the page reads at boot: empty is enough here.
    return _ok(path, []);
  }
}

class _StubAuth extends AuthController {
  @override
  Future<AuthState> build() async => AuthAuthenticated(
        entity: Entity(id: 'me', meta: const EntityMeta(name: 'الانتشار'), type: EntityType.AGENT1),
        role: UserRole.ADMIN,
        effectiveCapabilities: {Capability.VIEW_REPORTS},
      );
}

Future<_FakeApi> _open(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final api = _FakeApi();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(api),
      authStateProvider.overrideWith(_StubAuth.new),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Consumer(
        builder: (_, ref, _) =>
            ref.watch(authStateProvider).hasValue ? const Scaffold(body: ReportsPage()) : const SizedBox(),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return api;
}

Future<void> _pick(WidgetTester tester, String label) async {
  await tester.tap(find.byType(DropdownButtonFormField<String>));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a main agent starts on «All»: the whole network, as before', (tester) async {
    final api = await _open(tester);
    expect(find.text('All'), findsWidgets, reason: 'the picker shows «All»');
    expect(api.balanceCalls, isNotEmpty);
    expect(api.balanceCalls.last['direct'], isNull, reason: 'no flag = the whole network');
    expect(api.balanceCalls.last['rootId'], 'me');
  });

  testWidgets('«Me · الانتشار» asks for its own shops only', (tester) async {
    final api = await _open(tester);
    await _pick(tester, 'Me · الانتشار');
    expect(api.balanceCalls.last['rootId'], 'me');
    expect(api.balanceCalls.last['direct'], isTrue);
  });

  testWidgets('a sub-agent picked from the list is its whole subtree, and «All» goes back', (tester) async {
    final api = await _open(tester);
    await _pick(tester, 'البطاقة الخضراء');
    expect(api.balanceCalls.last['rootId'], 's1');
    expect(api.balanceCalls.last['direct'], isNull);

    await _pick(tester, 'All');
    expect(api.balanceCalls.last['rootId'], 'me');
    expect(api.balanceCalls.last['direct'], isNull);
  });
}
